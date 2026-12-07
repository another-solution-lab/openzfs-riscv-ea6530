# TopsFuture EA6530（RISC-V）OpenZFS 2.2.2 移植与实测验证报告

> `ANOTHER SOLUTION LAB // LAB-04 · TECHNICAL VERIFICATION REPORT`  
> 目标硬件：**TopsFuture EA6530 / EM20-DK（RISC-V 64-bit）** · 目标内核：**Linux `6.6.0-tps`** · OpenZFS：**`2.2.2-0ubuntu9`**

---

## 1. 移植背景与核心难点

在标准 Ubuntu 24.04（Noble）`riscv64` 系统中，OpenZFS 通常通过 `zfs-dkms` 在本机直接编译。但在 **TopsFuture EA6530 / EM20-DK** 边缘开发板上，直接安装 `zfs-dkms` 会遇到三个典型阻塞点：

1. **厂商定制内核缺少匹配的构建产物**：板端运行厂商编译的 `6.6.0-tps` FIT 启动镜像（`/boot/firmware/kernel.itb`），但系统未提供与运行中内核严格匹配的 `Module.symvers` 与内核头文件树。
2. **外部目录构建（`O=`）驱动路径缺陷**：使用厂商 BSP 内核源码执行标准分离目录构建（`O=/work/obj`）时，板级无线与显示驱动 `drivers/net/wireless/broadcom/ap6275s/Makefile` 与 `drivers/video/fbdev/ms9132/Makefile` 存在相对 include 路径问题，导致 `vmlinux` 与 `modules` 无法完整编通。本仓库在 [`recipe/kernel-o-ap6275s-include.patch`](../recipe/kernel-o-ap6275s-include.patch) 与 [`recipe/kernel-o-ms9132-include.patch`](../recipe/kernel-o-ms9132-include.patch) 中以 `$(srctree)` 最小侵入方式修复该问题。
3. **同版本号不同 FIT / 配置的隐性 ABI 风险**：即使内核版本号同样显示为 `6.6.0-tps`，原厂其他构建或不同内核配置也会产生符号表偏差。因此本套件将 `/proc/config.gz` 与 `/boot/firmware/kernel.itb` 的 SHA-256 纳入强制预检，杜绝盲目 `insmod` 引发内核崩溃。

---

## 2. 内核符号表与 ABI 核对结果

为确保外部交叉编译出的 `spl.ko` 与 `zfs.ko` 与板端实跑 FIT 内核完全对齐，我们对重建内核的 `Module.symvers` 与实机 FIT 内核的导出符号表进行了逐项比对：

| 核对维度 | 实机 FIT 导出数 | 候选重建内核导出数 | 缺失符号 | 命名空间差异 |
| :--- | :---: | :---: | :---: | :---: |
| `EXPORT_SYMBOL` | `5,004` | `5,004` | `0` | `0` |
| `EXPORT_SYMBOL_GPL` | `6,070` | `6,070` | `0` | `0` |
| **合计导出符号** | **`11,074`** | **`11,074`** | **`0`** | **`0`** |

模块导入符号审计结果：

| 内核模块 | 体积 | `vermagic` | 模块依赖 | 导入符号总数 | 未解析符号 | FIT 导出表缺失 |
| :--- | :---: | :--- | :---: | :---: | :---: | :---: |
| `modules/spl.ko` | `196,264 B` | `6.6.0-tps SMP mod_unload riscv` | 无 | `159` | `0` | `0` |
| `modules/zfs.ko` | `6,826,880 B` | `6.6.0-tps SMP mod_unload riscv` | `spl` | `368` | `0` | `0` |

> 注：板端内核未开启 `CONFIG_KALLSYMS_ALL`，因此部分数据符号（如 `jiffies`、`kmalloc_caches`、`kernel_map` 等）不会出现在纯代码段 `/proc/kallsyms` 列表中，已通过实机 FIT 导出表逐一确认存在。

---

## 3. 干净环境字节级可复现构建验证

在独立 WSL `linux/amd64` 宿主机 + 厂商 Workshop 交叉编译容器（`sha256:7409fcfecd7476f6fcb90e1bc17575948400f3478ed7a7a14f608b2ad7802ffd`）中，按照 [`recipe/build-kernel.sh`](../recipe/build-kernel.sh) 与 [`recipe/build-zfs.sh`](../recipe/build-zfs.sh) 从原始厂商源码与 Ubuntu Noble `zfs-dkms_2.2.2-0ubuntu9_all.deb` 执行了完整干净重建：

| 验证产物 | 重建结果 / 指标 | SHA-256 |
| :--- | :--- | :--- |
| 内核配置归一化差异 | **`0` 项差异**（与板端 `/proc/config.gz` 完全一致） | `5bd4a544ed2c0c58c5259bc29bf302dd187cb595513227a7a3fab961b4045f17` |
| 内核 `Module.symvers` | 与历史构建完全一致 | `dbf8fa6e55493571baa55145bb93b811ce85690145796f25d123726687ee3720` |
| `modules/spl.ko` | `196,264 B`，**字节级完全一致** | `89620d1bc8433f7d720fda72419661cc4a4cb52292195180a1885c51481f817a` |
| `modules/zfs.ko` | `6,826,880 B`，**字节级完全一致** | `6e50e77664aaadd0b4ee1b227b71972e1c675f2060f294f6fe616cd269238267` |

---

## 4. TopsFuture EA6530（EM20-DK）板端实测验证

所有板端实测均在受控临时目录与有界 `512 MiB` 文件后端池（file-backed vdev）上进行，未修改板端持久系统包，未触碰外接物理块设备，验证结束后均完成池导出与模块卸载清理。

### 4.1 预检护栏与负向拦截测试

- **正向预检**：在目标板上解压套件后执行 `python3 verify_openzfs_kit.py`，全部 16 项文件摘要、`6.6.0-tps` 内核构建标识、`/proc/config.gz`、`/boot/firmware/kernel.itb`、`spl.ko` / `zfs.ko` 与用户态动态库（`zfs`、`zpool`、`zdb` 共 20/20/18 个共享库依赖）均通过。
- **负向拦截（全部按预期拒绝并退出码 `1`）**：
  - 篡改启动 FIT 预期摘要 → 拒绝并输出明确摘要不匹配错误；
  - 篡改 `modules/spl.ko` 字节 → `SHA256SUMS` 校验立即拦截（`modules/spl.ko: FAILED`）；
  - 传入同版本号 `6.6.0-tps` 但配置或 FIT 摘要不同的原厂 stock 镜像指纹 → 分别在 `running kernel config SHA-256` 与 `boot FIT SHA-256` 阶段拒绝。

### 4.2 模块加载、内核日志与 ARC 内存上限

在板端加载 `spl.ko` 与 `zfs.ko`（通过 `zfs_arc_max=268435456` 将 ARC 上限约束在 `256 MiB`，适配边缘设备内存预算）：

```text
zfs: module license 'CDDL' taints kernel.
ZFS: Loaded module v2.2.2-0ubuntu9, ZFS pool version 5000, ZFS filesystem version 5
ZFS: Unloaded module v2.2.2-0ubuntu9
```

- 模块版本与用户态完全一致：`zfs-2.2.2-0ubuntu9` / `zfs-kmod-2.2.2-0ubuntu9`。
- 卸载后 `/sys/module/zfs`、`/sys/module/spl`、`/dev/zfs` 均正常清理退出，无残留句柄或崩溃。

### 4.3 文件系统核心特性实测

| 测试场景 | 测试配置 | 实测结果 |
| :--- | :--- | :--- |
| **池创建与数据完整性** | `512 MiB` 文件 vdev，写入并导出重导入 | 重导入后池状态 `ONLINE`，所有校验文件 SHA-256 逐一匹配 |
| **Dataset 配额（`quota`）** | `128 MiB` 与逼近满容配额边界 | 超限时内核准确返回 `errno 122 (EDQUOT)`；删除文件释放空间后恢复正常写入，配额约束保持不变 |
| **CoW 快照与空间回收** | 创建快照后删除活跃文件，再销毁快照 | 快照存在时被引用块准确计入 `usedbysnapshots`（`0 B` 提前释放）；销毁快照后立即回收 `15,597,568 B` 可用空间 |
| **多池隔离与 `fsid` 标识** | 同设备重导入与外部伪造卷对比 | 同一存储池导出重导入后 `fsid` 保持稳定，不同池拥有独立 `fsid`，状态 `ONLINE` |

---

## 5. 已知边界与待验证项

坚持 **实事求是、不夸大边界** 的实验室原则，当前版本明确声明以下边界：

1. **物理外置磁盘长稳与断电场景待测**：当前验证均基于有界文件 vdev（`512 MiB`）；外接 USB / SATA 物理硬盘的长时间并发写入、USB 热插拔复连以及异常掉电恢复尚未完成完整压测，部署至生产存储前请先在目标存储介质上执行完整验收。
2. **内核升级需重新编译**：若板端升级固件或更换 `/boot/firmware/kernel.itb`、`6.6.0-tps` 构建版本，预检脚本将自动阻断加载，需使用本仓库 `recipe/` 针对新内核重新生成 `Module.symvers` 与 `.ko` 模块。
3. **内核 Taint 标记**：加载 CDDL 协议的 `zfs.ko` 会使 Linux 内核设置 `CDDL` / out-of-tree taint 标记，属 OpenZFS on Linux 标准行为。
