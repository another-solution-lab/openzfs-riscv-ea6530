<p align="right">
  <strong>简体中文</strong> · <a href="README.en.md">English</a>
</p>

<p align="center">
  <img src="docs/images/lab-04-openzfs-ea6530.svg" alt="OpenZFS on EA6530 Logo" width="84" height="84" />
</p>

<p align="center">
  <code>ANOTHER SOLUTION LAB // LAB-04 · BY HECTOR</code>
</p>

<h1 align="center">OpenZFS on EA6530 · RISC-V OpenZFS 移植套件</h1>

<p align="center">
  <strong>面向 TopsFuture EA6530（EM20-DK / RISC-V）Linux 6.6.0-tps 的 OpenZFS 2.2.2 内核模块、ABI 预检工具与字节级可复现交叉编译配方。</strong><br />
  <sub>Precompiled <code>spl.ko</code> &amp; <code>zfs.ko</code>, read-only FIT/ABI preflight verifier, and byte-reproducible cross-build recipes for OpenZFS 2.2.2 on TopsFuture EA6530 (RISC-V).</sub>
</p>

<p align="center">
  <a href="#快速开始quick-start">快速开始</a> ·
  <a href="#已验证硬件与内核基线">已验证基线</a> ·
  <a href="#核心机制与实测指标">实测指标</a> ·
  <a href="#从源码字节级复现构建">复现构建</a> ·
  <a href="#仓库结构与产物清单">仓库结构</a> ·
  <a href="docs/verification-report.md">验证报告</a>
</p>

---

> **不做概念玩具 · 把人还给灵感。**
>
> 在 RISC-V 边缘开发板 TopsFuture EA6530（EM20-DK）上直接安装 Ubuntu Noble 的 `zfs-dkms` 会因为缺少匹配 `Module.symvers` 与厂商内核 `O=` 外置构建路径缺陷而失败。本项目提供经过板端实测的 `spl.ko` / `zfs.ko`、零侵入只读 ABI 预检护栏与完整的交叉编译修复补丁，让 OpenZFS 的 Copy-on-Write 快照、端到端校验与配额管理可以在 EA6530 上安全落地并可复现重建。

![OpenZFS on EA6530 Social Preview](docs/images/social-preview.png)

---

## 快速开始（Quick Start）

### 方式 A：下载完整离线套件并在板端执行只读预检（推荐）

包含预编译 `spl.ko` / `zfs.ko`、Ubuntu Noble `riscv64` 用户态 `.deb`（`zfsutils-linux` 及 4 个依赖库）、`zfs-dkms` 源码包、重建配方与全量 `SHA256SUMS`：

```bash
# 在 TopsFuture EA6530 (EM20-DK) 上下载、校验并解压完整 Release 套件
curl -fLsS https://raw.githubusercontent.com/another-solution-lab/openzfs-riscv-ea6530/main/scripts/download-release-kit.sh | bash

# 执行零侵入只读预检（不安装软件包、不加载内核模块、不触碰磁盘）
cd openzfs-ea6530-kit
python3 verify_openzfs_kit.py
```

预检通过后，可直接运行自带的安全冒烟脚本（在私有临时目录创建 `512 MiB` 文件后端池，限制 ARC 为 `256 MiB`，自动完成加载、写入校验、快照回滚、导出重导入并卸载清理，**不触碰任何物理磁盘**）：

```bash
sudo bash scripts/smoke-test-file-pool.sh .
```

### 方式 B：仅克隆仓库并核对 `.ko` 内核模块

```bash
git clone https://github.com/another-solution-lab/openzfs-riscv-ea6530.git
cd openzfs-riscv-ea6530

# 板端校验内核 ABI / FIT 摘要与 modules/spl.ko、modules/zfs.ko
python3 verify_openzfs_kit.py --modules-only
```

---

## 工作原理与预检护栏

```mermaid
flowchart LR
  A[板端运行态<br/>/proc/version · /proc/config.gz<br/>/boot/firmware/kernel.itb] --> B[verify_openzfs_kit.py<br/>只读 ABI & 摘要核对]
  C[预编译模块 & 用户态<br/>spl.ko · zfs.ko · Ubuntu debs] --> B
  B -- 摘要或 FIT 不一致 --> D[直接阻断退出<br/>提示按 recipe/ 重新编译]
  B -- 全部 100% 匹配 --> E[insmod spl.ko + zfs.ko<br/>zfs_arc_max=256 MiB]
  E --> F[zpool / zfs<br/>CoW 快照 · 配额 · 校验 · 重导入]
```

---

## 已验证硬件与内核基线

在加载预编译 `.ko` 前，请确认目标 TopsFuture EA6530（EM20-DK）满足以下基线（`verify_openzfs_kit.py` 会自动核对全部字段）：

| 核对项 | 已验证基线值 | 板端查询命令 |
| :--- | :--- | :--- |
| **硬件平台** | TopsFuture EA6530（EM20-DK），`riscv64` | `uname -m` |
| **操作系统** | Ubuntu 24.04 LTS（Noble），`riscv64` | `cat /etc/os-release` |
| **内核版本与标识** | `6.6.0-tps` · `#2 SMP Fri Aug 14 11:40:44 UTC 2026` | `cat /proc/version` |
| **模块 `vermagic`** | `6.6.0-tps SMP mod_unload riscv` | `modinfo -F vermagic modules/zfs.ko` |
| **运行内核配置 SHA-256** | `5bd4a544ed2c0c58c5259bc29bf302dd187cb595513227a7a3fab961b4045f17` | `zcat /proc/config.gz \| sha256sum` |
| **启动 FIT 镜像 SHA-256** | `11e8b5016340c0f04faf0d521a30de1779921bf04d99a5bc3159d06bcc3f0376` | `sha256sum /boot/firmware/kernel.itb` |
| **OpenZFS 版本** | `2.2.2-0ubuntu9`（Pool v5000 / Filesystem v5） | `zfs --version` |

> **关键提示**：即使同为 `6.6.0-tps`，只要运行配置或 `/boot/firmware/kernel.itb` 摘要不一致，预检脚本都会主动拒绝加载。请勿绕过预检强行 `insmod`，而应按下方「从源码字节级复现构建」针对你的内核重新编译。

---

## 核心机制与实测指标

以下数据全部来自 TopsFuture EA6530（EM20-DK）实机与独立 `linux/amd64` 交叉编译容器的客观测试记录，详见 [完整验证报告](docs/verification-report.md)：

| 环节 / 指标 | 默认直接安装做法 | 本移植套件解法 | 实测验证结果 |
| :--- | :--- | :--- | :--- |
| **内核 `O=` 外置编译** | 厂商驱动 `ap6275s` / `ms9132` 相对头文件路径报错 | 最小化 `$(srctree)` 补丁修复，不改驱动逻辑 | `build-kernel.sh` 零错误编通，`0` 项配置差异 |
| **FIT 内核导出符号对齐** | 仅靠版本号猜兼容，存在运行时符号漂移风险 | 逐项比对实机 FIT 导出表与重建 `Module.symvers` | `EXPORT_SYMBOL` `5,004 / 5,004`、`EXPORT_SYMBOL_GPL` `6,070 / 6,070`（`0` 缺失） |
| **模块导入符号审计** | 运行时才暴露未解析符号 | 编译期审计 `spl.ko` 与 `zfs.ko` 全部导入表 | `spl.ko` `159` 导入 / `zfs.ko` `368` 导入，均 `0` 未解析 |
| **跨环境可复现性** | 难以验证二进制是否来自声明源码 | 提供锁定版本与容器构建配方 | 干净环境重建 `spl.ko`（`196,264 B`）与 `zfs.ko`（`6,826,880 B`）**字节级完全一致** |
| **板端功能闭环** | 缺少嵌入式内存约束与安全验证流 | 约束 `zfs_arc_max=256 MiB`，有界 `512 MiB` 文件池验证 | 加载/卸载、配额 `EDQUOT`、CoW 快照空间锁定与销毁回收、导出重导入 `ONLINE` 全通过 |
| **不匹配镜像防误加载** | 同版本号误加载易导致内核异常 | 校验 `/proc/config.gz` + FIT SHA-256 + `SHA256SUMS` | 篡改模块、错误 FIT、不同配置 stock 镜像均在预检阶段拦截（exit `1`） |

---

## 从源码字节级复现构建

本仓库不重新分发厂商闭源/专有内核归档或工具链容器；请从 TopsFuture 官方渠道获取对应 BSP 内核包与 `linux/amd64` Workshop 交叉编译镜像，并按 [`build-inventory.json`](build-inventory.json) 核对输入摘要：

1. 将独立工作目录挂载为容器内的 `/work`，确保工具链位于 `/toolchain/bin`。
2. 将厂商内核压缩包（顶层目录为 `linux/`）放置为 `/work/kernel.tar.gz`。
3. 将本仓库 `recipe/` 下的全部文件与 Ubuntu Noble `zfs-dkms_2.2.2-0ubuntu9_all.deb` 放入 `/work` 根目录。
4. 在容器内执行：

```sh
cd /work
sh build-kernel.sh
dpkg-deb -x zfs-dkms_2.2.2-0ubuntu9_all.deb /work/distro-zfs
sh build-zfs.sh
```

构建完成后，脚本会自动校验 `modules.order`、RISC-V ELF 头、`vermagic`（`6.6.0-tps SMP mod_unload riscv`）并打印 `spl.ko` 与 `zfs.ko` 的 SHA-256。生成的内核构建产物仅用于提取匹配的 `Module.symvers` 与头文件，**无需重新烧录板端内核**。

---

## 仓库结构与产物清单

| 路径 | 用途 |
| :--- | :--- |
| [`modules/spl.ko`](modules/spl.ko)、[`modules/zfs.ko`](modules/zfs.ko) | 已板测且字节级可复现的 RISC-V OpenZFS `2.2.2-0ubuntu9` 内核模块 |
| [`verify_openzfs_kit.py`](verify_openzfs_kit.py) | 板端只读预检工具（支持完整包模式、`--modules-only` 与 `--verify-local-files`） |
| [`build-inventory.json`](build-inventory.json) | 内核指纹、模块 SHA-256、Ubuntu Noble `riscv64` 用户态包清单与重建输入摘要 |
| [`recipe/`](recipe/) | `board-running.config`、`build-kernel.sh`、`build-zfs.sh` 与 2 个 `O=` 驱动头文件补丁 |
| [`scripts/download-release-kit.sh`](scripts/download-release-kit.sh) | 从 GitHub Releases 一键下载并校验完整离线套件（含 Ubuntu `riscv64` 用户态 `.deb`） |
| [`scripts/smoke-test-file-pool.sh`](scripts/smoke-test-file-pool.sh) | 板端有界 `512 MiB` 文件池安全冒烟脚本（不碰物理盘，退出自动清理卸载） |
| [`docs/verification-report.md`](docs/verification-report.md) | 完整移植难点、11,074 项符号核对、WSL 复现与板端实测验证报告 |
| [`NOTICE.md`](NOTICE.md) | CDDL-1.0 / GPL-2.0+ / MIT 多协议声明与内核 Taint 说明 |

---

## 已知边界与注意事项

- **物理外置磁盘压测待补充**：当前实测覆盖有界文件后端池（`512 MiB`）；外接 USB / SATA 物理块设备的长时间并发写入、USB 热插拔复连及掉电恢复仍建议在具体业务介质上独立验证后再上线。
- **按需加载与 ARC 预算**：建议加载时显式传入 `zfs_arc_max`（如 `268435456` 即 `256 MiB`），避免默认 ARC 占用过多边缘设备内存。
- **内核 Taint**：加载 `zfs.ko`（CDDL-1.0）会触发 Linux 内核 `CDDL` taint 标记，属 OpenZFS on Linux 正常行为。

---

## 许可证与实验室声明（License & Attribution）

- 本仓库原创脚本、预检工具、文档与视觉资产采用 [MIT License](LICENSE) © 2026 [Hector Zhang](https://github.com/hectorzqh)。
- 预编译与打包的上游组件遵循其各自开源协议：`zfs.ko` 与 OpenZFS 用户态工具为 **CDDL-1.0**，`spl.ko` 为 **GPL-2.0+**，内核 Kbuild 补丁与配置为 **GPL-2.0**；详见 [NOTICE.md](NOTICE.md)。

---

<p align="center">
  <sub><strong>世界不只有一种解法 · Beyond Default. Turn Sparks into Runnable Solutions.</strong></sub><br />
  <sub>An open engineering lab backed by <strong>另一种解 (Another Solution)</strong> · Code IP belongs to respective creators.</sub>
</p>
