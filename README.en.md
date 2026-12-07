<p align="right">
  <a href="README.md">简体中文</a> · <strong>English</strong>
</p>

<p align="center">
  <img src="docs/images/lab-04-openzfs-ea6530.svg" alt="OpenZFS on EA6530 Logo" width="84" height="84" />
</p>

<p align="center">
  <code>ANOTHER SOLUTION LAB // LAB-04 · BY HECTOR</code>
</p>

<h1 align="center">OpenZFS on EA6530 · RISC-V Porting Kit</h1>

<p align="center">
  <strong>OpenZFS 2.2.2 kernel modules, read-only FIT/ABI preflight verifier, and byte-reproducible cross-build recipes for TopsFuture EA6530 (EM20-DK / RISC-V) running Linux 6.6.0-tps.</strong><br />
  <sub>Ship verified storage primitives to RISC-V edge boards — without blind <code>insmod</code> guesswork.</sub>
</p>

<p align="center">
  <a href="#quick-start">Quick start</a> ·
  <a href="#verified-hardware--kernel-baseline">Verified baseline</a> ·
  <a href="#how-it-works--verified-results">Verified results</a> ·
  <a href="#byte-reproducible-rebuild-from-source">Rebuild from source</a> ·
  <a href="#repository-layout">Layout</a> ·
  <a href="docs/verification-report.md">Verification report (ZH)</a>
</p>

---

> **Ship real closure, not toys · Give focus back to human Spark.**
>
> Installing Ubuntu Noble `zfs-dkms` directly on a TopsFuture EA6530 (EM20-DK) RISC-V board fails due to missing matching `Module.symvers` and out-of-tree (`O=`) include-path issues in vendor kernel drivers. This lab repository delivers board-verified `spl.ko` and `zfs.ko`, a non-destructive read-only ABI preflight checker, and clean cross-compilation recipes that reproduce byte-identical modules.

![OpenZFS on EA6530 Social Preview](docs/images/social-preview.png)

---

## Quick Start

### Option A: Download the full offline Release kit and run read-only preflight (Recommended)

Includes precompiled `spl.ko` / `zfs.ko`, unmodified Ubuntu Noble `riscv64` userland `.deb` packages (`zfsutils-linux` + 4 shared library packages), `zfs-dkms` source `.deb`, build recipes, and full `SHA256SUMS`:

```bash
# Download, verify SHA-256, and extract the complete Release kit on TopsFuture EA6530 (EM20-DK)
curl -fLsS https://raw.githubusercontent.com/another-solution-lab/openzfs-riscv-ea6530/main/scripts/download-release-kit.sh | bash

# Run zero-mutation read-only preflight (no package install, no insmod, no disk writes)
cd openzfs-ea6530-kit
python3 verify_openzfs_kit.py
```

Once preflight passes, run the self-cleaning bounded smoke test (`512 MiB` temporary file-backed vdev, `256 MiB` capped ARC, testing load, checksum write, CoW snapshot rollback, export/re-import, and full module unload — **zero physical disk writes**):

```bash
sudo bash scripts/smoke-test-file-pool.sh .
```

### Option B: Clone the repository and verify `.ko` modules directly

```bash
git clone https://github.com/another-solution-lab/openzfs-riscv-ea6530.git
cd openzfs-riscv-ea6530

# Verify board kernel ABI / FIT digest and modules/spl.ko + modules/zfs.ko
python3 verify_openzfs_kit.py --modules-only
```

---

## Verified Hardware & Kernel Baseline

Before loading precompiled modules, verify your TopsFuture EA6530 (EM20-DK) matches this exact baseline (`verify_openzfs_kit.py` checks every item automatically):

| Check | Verified Value | Board Command |
| :--- | :--- | :--- |
| **Platform** | TopsFuture EA6530 (EM20-DK), `riscv64` | `uname -m` |
| **OS** | Ubuntu 24.04 LTS (Noble), `riscv64` | `cat /etc/os-release` |
| **Kernel release & marker** | `6.6.0-tps` · `#2 SMP Fri Aug 14 11:40:44 UTC 2026` | `cat /proc/version` |
| **Module `vermagic`** | `6.6.0-tps SMP mod_unload riscv` | `modinfo -F vermagic modules/zfs.ko` |
| **Running config SHA-256** | `5bd4a544ed2c0c58c5259bc29bf302dd187cb595513227a7a3fab961b4045f17` | `zcat /proc/config.gz \| sha256sum` |
| **Boot FIT SHA-256** | `11e8b5016340c0f04faf0d521a30de1779921bf04d99a5bc3159d06bcc3f0376` | `sha256sum /boot/firmware/kernel.itb` |
| **OpenZFS version** | `2.2.2-0ubuntu9` (Pool v5000 / Filesystem v5) | `zfs --version` |

> **Important**: Even if another image also reports `6.6.0-tps`, any difference in `/proc/config.gz` or `/boot/firmware/kernel.itb` is intentionally rejected by `verify_openzfs_kit.py`. Rebuild from `recipe/` for any different kernel build.

---

## How It Works & Verified Results

| Area | Default Behavior | This Porting Kit | Measured Outcome |
| :--- | :--- | :--- | :--- |
| **Out-of-tree kernel build (`O=`)** | Vendor `ap6275s` / `ms9132` Makefiles fail on relative includes | Minimal `$(srctree)` patches in `recipe/` | Clean build, `0` normalized config diffs |
| **Live FIT symbol export parity** | Unverified ABI assumptions across builds | Full diff of live FIT exports vs rebuilt `Module.symvers` | `EXPORT_SYMBOL` `5,004 / 5,004`, `EXPORT_SYMBOL_GPL` `6,070 / 6,070` (`0` missing) |
| **Module import audit** | Runtime symbol errors on load | Static import check against live FIT export table | `spl.ko` (`159` imports), `zfs.ko` (`368` imports), `0` unresolved |
| **Clean-room reproducibility** | Opaque binary distribution | Containerized cross-build recipe + digest manifest | Clean rebuild produces byte-identical `spl.ko` (`196,264 B`) & `zfs.ko` (`6,826,880 B`) |
| **On-board ZFS lifecycle** | Unbounded ARC / manual setup | Bounded `zfs_arc_max=256 MiB`, `512 MiB` file vdev validation | Load/unload, quota `EDQUOT`, CoW snapshot pinning & reclaim, export/re-import `ONLINE` |
| **Mismatch guardrails** | Risk of loading incompatible `.ko` | Strict FIT, `/proc/config.gz`, and `SHA256SUMS` checks | Tampered `.ko`, wrong FIT, and stock-image mismatches all rejected (`exit 1`) |

---

## Byte-Reproducible Rebuild from Source

This repository does not redistribute vendor BSP kernel archives or cross-compiler container images. Obtain them from TopsFuture's official distribution and verify their digests against [`build-inventory.json`](build-inventory.json):

1. Mount an empty working directory as `/work` inside the `linux/amd64` Workshop container (`/toolchain/bin` on `PATH`).
2. Save the vendor kernel tarball (with top-level `linux/`) as `/work/kernel.tar.gz`.
3. Copy all files from `recipe/` plus Ubuntu Noble `zfs-dkms_2.2.2-0ubuntu9_all.deb` into `/work`.
4. Run:

```sh
cd /work
sh build-kernel.sh
dpkg-deb -x zfs-dkms_2.2.2-0ubuntu9_all.deb /work/distro-zfs
sh build-zfs.sh
```

The kernel build is used solely to produce the matching `Module.symvers` and build tree; **flashing a new kernel onto the board is not required**.

---

## Repository Layout

| Path | Purpose |
| :--- | :--- |
| [`modules/spl.ko`](modules/spl.ko), [`modules/zfs.ko`](modules/zfs.ko) | Board-verified, byte-reproducible RISC-V OpenZFS `2.2.2-0ubuntu9` kernel modules |
| [`verify_openzfs_kit.py`](verify_openzfs_kit.py) | Read-only preflight verifier (`--modules-only` and `--verify-local-files` supported) |
| [`build-inventory.json`](build-inventory.json) | Kernel fingerprints, module digests, Ubuntu Noble `riscv64` package digests, and build inputs |
| [`recipe/`](recipe/) | `board-running.config`, `build-kernel.sh`, `build-zfs.sh`, and two `O=` Makefile include patches |
| [`scripts/download-release-kit.sh`](scripts/download-release-kit.sh) | One-command verified downloader for the complete offline Release kit |
| [`scripts/smoke-test-file-pool.sh`](scripts/smoke-test-file-pool.sh) | Self-cleaning bounded `512 MiB` file-backed pool smoke test (zero physical disk writes) |
| [`docs/verification-report.md`](docs/verification-report.md) | Detailed Chinese technical porting & verification report |
| [`NOTICE.md`](NOTICE.md) | Multi-license notice (MIT / CDDL-1.0 / GPL-2.0+) and kernel taint note |

---

## Known Boundaries

- **Physical block-device soak pending**: On-board testing so far covers bounded file-backed vdevs (`512 MiB`). Sustained writes on external USB/SATA block devices, USB disconnect recovery, and sudden power-loss resilience should be validated on your target storage hardware before production deployment.
- **ARC memory budgeting**: Passing `zfs_arc_max=268435456` (`256 MiB`) or an explicit cap suited to your workload is recommended on edge boards.
- **Kernel taint**: Loading `zfs.ko` (`CDDL-1.0`) sets the Linux kernel `CDDL` taint flag, which is standard upstream OpenZFS on Linux behavior.

---

## License & Attribution

- Original lab scripts, verifier, documentation, and visual assets: [MIT License](LICENSE) © 2026 [Hector Zhang](https://github.com/hectorzqh).
- Upstream OpenZFS and Linux porting components retain their original licenses (`zfs.ko` & userland tools: **CDDL-1.0**; `spl.ko`: **GPL-2.0+**; Linux Kbuild patches/config: **GPL-2.0**). See [NOTICE.md](NOTICE.md).

---

<p align="center">
  <sub><strong>世界不只有一种解法 · Beyond Default. Turn Sparks into Runnable Solutions.</strong></sub><br />
  <sub>An open engineering lab backed by <strong>另一种解 (Another Solution)</strong> · Code IP belongs to respective creators.</sub>
</p>
