# Third-Party Licenses & Attribution Notice

This repository contains original build scripts, preflight verification scripts, documentation, and visual assets authored by **Another Solution Lab (另一种解 Lab)** under the [MIT License](LICENSE), alongside upstream OpenZFS and Linux kernel porting materials governed by their respective licenses:

| Component | Version / Origin | License | Notes |
| :--- | :--- | :--- | :--- |
| **Lab scripts, docs, inventory & visual assets** (`verify_openzfs_kit.py`, `scripts/*`, `docs/*`, `README*.md`) | Another Solution Lab (`LAB-04`) | **MIT** | Original porting toolkit and documentation |
| **OpenZFS kernel module** (`modules/zfs.ko`) | OpenZFS `2.2.2-0ubuntu9` (built from Ubuntu Noble `zfs-dkms`) | **CDDL-1.0** | Upstream source: [openzfs/zfs](https://github.com/openzfs/zfs) / Ubuntu Noble `zfs-linux` |
| **Solaris Porting Layer module** (`modules/spl.ko`) | OpenZFS `2.2.2-0ubuntu9` (built from Ubuntu Noble `zfs-dkms`) | **GPL-2.0+** | Built alongside `zfs.ko` from the same `zfs-dkms` source |
| **Ubuntu Noble RISC-V userland & DKMS packages** (bundled in GitHub Release tarball) | `2.2.2-0ubuntu9` (`riscv64` / `all`) from Ubuntu Noble ports archive | **CDDL-1.0 / GPL-2.0+** | Unmodified upstream `.deb` packages (`zfsutils-linux`, `libzfs4linux`, `libzpool5linux`, `libnvpair3linux`, `libuutil3linux`, `zfs-dkms`) |
| **Linux kernel Kbuild out-of-tree patches & config** (`recipe/kernel-o-*.patch`, `recipe/board-running.config`) | Linux `6.6.0-tps` (TopsFuture EA6530 / EM20-DK) | **GPL-2.0** | Build-time `$(srctree)` fixes for `O=` builds; vendor kernel source is NOT redistributed here |

## Important Notes

1. **Kernel Taint**: Loading `zfs.ko` (CDDL-1.0) into Linux marks the running kernel as tainted (`CDDL` / out-of-tree module). This is standard upstream OpenZFS behavior on Linux.
2. **Strict Kernel ABI Binding**: The precompiled `spl.ko` and `zfs.ko` modules match Linux `6.6.0-tps` (`#2 SMP Fri Aug 14 11:40:44 UTC 2026`, `riscv64`) with verified `/proc/config.gz` and `/boot/firmware/kernel.itb` SHA-256 digests. Always run `verify_openzfs_kit.py` before loading. If your board runs a different kernel build or FIT image, rebuild the modules using `recipe/`.
3. **Vendor BSP Source**: The TopsFuture EA6530 vendor Linux kernel archive and RISC-V cross-compilation toolchain container are **not** included in this repository; obtain them from TopsFuture's official channels and verify their digests against `build-inventory.json`.
