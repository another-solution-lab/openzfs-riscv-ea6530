#!/usr/bin/env bash
# Safe, self-cleaning OpenZFS smoke test on TopsFuture EA6530 (EM20-DK).
# Uses a bounded 512 MiB file-backed vdev inside a private temporary directory.
# Does NOT touch any physical disks or install persistent system packages.
set -euo pipefail

KIT_DIR="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
ARC_MAX_BYTES="${ZFS_ARC_MAX_BYTES:-268435456}" # 256 MiB bounded ARC
POOL_NAME="asl_zfs_smoke_$$"
WORK_DIR=""
LOADED_ZFS=0
LOADED_SPL=0
POOL_CREATED=0

if [ "$(id -u)" -ne 0 ]; then
  echo "Error: run this smoke test as root (required for insmod/rmmod and zpool)." >&2
  exit 1
fi

cleanup() {
  set +e
  if [ "$POOL_CREATED" -eq 1 ] && [ -n "$WORK_DIR" ] && [ -x "$WORK_DIR/stage/sbin/zpool" ]; then
    LD_LIBRARY_PATH="$WORK_DIR/stage/lib/riscv64-linux-gnu:$WORK_DIR/stage/usr/lib/riscv64-linux-gnu" \
      "$WORK_DIR/stage/sbin/zpool" destroy -f "$POOL_NAME" >/dev/null 2>&1 || true
  fi
  if [ "$LOADED_ZFS" -eq 1 ]; then
    rmmod zfs >/dev/null 2>&1 || true
  fi
  if [ "$LOADED_SPL" -eq 1 ]; then
    rmmod spl >/dev/null 2>&1 || true
  fi
  if [ -n "$WORK_DIR" ] && [ -d "$WORK_DIR" ]; then
    rm -rf "$WORK_DIR"
  fi
}
trap cleanup EXIT

echo "[1/7] Running read-only preflight check..."
python3 "${KIT_DIR}/verify_openzfs_kit.py"

WORK_DIR="$(mktemp -d /tmp/ea6530-openzfs-smoke.XXXXXX)"
STAGE="${WORK_DIR}/stage"
MOUNT_DIR="${WORK_DIR}/mnt"
VDEV_FILE="${WORK_DIR}/pool.img"
mkdir -p "$STAGE" "$MOUNT_DIR"

echo "[2/7] Staging userland tools in private temporary directory..."
for deb in "${KIT_DIR}"/userland/*_riscv64.deb; do
  dpkg-deb -x "$deb" "$STAGE"
done

export LD_LIBRARY_PATH="${STAGE}/lib/riscv64-linux-gnu:${STAGE}/usr/lib/riscv64-linux-gnu"
ZPOOL="${STAGE}/sbin/zpool"
ZFS="${STAGE}/sbin/zfs"

echo "[3/7] Loading spl.ko and zfs.ko (zfs_arc_max=${ARC_MAX_BYTES} bytes)..."
if [ ! -d /sys/module/spl ]; then
  insmod "${KIT_DIR}/modules/spl.ko"
  LOADED_SPL=1
fi
if [ ! -d /sys/module/zfs ]; then
  insmod "${KIT_DIR}/modules/zfs.ko" "zfs_arc_max=${ARC_MAX_BYTES}"
  LOADED_ZFS=1
fi
"$ZFS" --version

echo "[4/7] Creating bounded 512 MiB file-backed pool (${POOL_NAME})..."
truncate -s 512M "$VDEV_FILE"
"$ZPOOL" create -f -o ashift=12 -o cachefile=none -m "$MOUNT_DIR" "$POOL_NAME" "$VDEV_FILE"
POOL_CREATED=1
"$ZFS" create -o quota=128M "${POOL_NAME}/data"

echo "[5/7] Testing write, SHA-256 integrity, and CoW snapshot lifecycle..."
dd if=/dev/urandom of="${MOUNT_DIR}/data/sample.bin" bs=1M count=8 status=none
HASH_BEFORE="$(sha256sum "${MOUNT_DIR}/data/sample.bin" | awk '{print $1}')"
"$ZFS" snapshot "${POOL_NAME}/data@snap1"
rm -f "${MOUNT_DIR}/data/sample.bin"
USED_BY_SNAP="$("$ZFS" get -H -p -o value usedbysnapshots "${POOL_NAME}/data")"
echo "  usedbysnapshots after deleting live file: ${USED_BY_SNAP} bytes"
test "$USED_BY_SNAP" -gt 0
"$ZFS" rollback "${POOL_NAME}/data@snap1"
"$ZFS" destroy "${POOL_NAME}/data@snap1"

echo "[6/7] Testing zpool export & re-import integrity..."
"$ZPOOL" export "$POOL_NAME"
"$ZPOOL" import -d "$WORK_DIR" -o cachefile=none "$POOL_NAME"
HEALTH="$("$ZPOOL" list -H -o health "$POOL_NAME")"
HASH_AFTER="$(sha256sum "${MOUNT_DIR}/data/sample.bin" | awk '{print $1}')"
echo "  pool health: ${HEALTH}"
test "$HEALTH" = "ONLINE"
test "$HASH_BEFORE" = "$HASH_AFTER"

echo "[7/7] Smoke test PASSED. Cleaning up temporary pool and unloading modules..."
