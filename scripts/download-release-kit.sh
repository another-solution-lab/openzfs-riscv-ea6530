#!/usr/bin/env bash
set -euo pipefail

REPO="${OPENZFS_LAB_REPO:-another-solution-lab/openzfs-riscv-ea6530}"
TAG="${OPENZFS_LAB_TAG:-v2.2.2-ea6530.1}"
ARCHIVE="openzfs-2.2.2-0ubuntu9-ea6530-riscv64-6.6.0-tps.tar.gz"
DEST_DIR="${1:-./openzfs-ea6530-kit}"

BASE_URL="https://github.com/${REPO}/releases/download/${TAG}"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

echo "[1/4] Downloading ${ARCHIVE} and SHA-256 manifest from ${REPO} (${TAG})..."
curl -fLsS --retry 3 -o "${TMP_DIR}/${ARCHIVE}" "${BASE_URL}/${ARCHIVE}"
curl -fLsS --retry 3 -o "${TMP_DIR}/${ARCHIVE}.sha256" "${BASE_URL}/${ARCHIVE}.sha256"

echo "[2/4] Verifying archive SHA-256..."
(
  cd "$TMP_DIR"
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum --check "${ARCHIVE}.sha256"
  else
    shasum -a 256 --check "${ARCHIVE}.sha256"
  fi
)

echo "[3/4] Extracting kit to ${DEST_DIR}..."
mkdir -p "$DEST_DIR"
tar -xzf "${TMP_DIR}/${ARCHIVE}" -C "$DEST_DIR"

echo "[4/4] Done. Next step on TopsFuture EA6530 (EM20-DK):"
echo "  cd ${DEST_DIR} && python3 verify_openzfs_kit.py"
