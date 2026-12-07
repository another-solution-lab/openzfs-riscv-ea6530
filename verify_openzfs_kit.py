#!/usr/bin/env python3
"""Read-only preflight verifier for the Another Solution Lab OpenZFS kit on TopsFuture EA6530 (EM20-DK)."""

import argparse
import gzip
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def require_match(label: str, actual, expected):
    if actual != expected:
        raise ValueError(f"{label}: expected {expected!r}, got {actual!r}")
    return actual


def output(args, **kwargs) -> str:
    return subprocess.run(args, check=True, text=True, capture_output=True, **kwargs).stdout


def check_local_files(root: Path, modules_only: bool = False) -> dict:
    inventory = json.loads((root / "build-inventory.json").read_text(encoding="utf-8"))
    checksum_file = root / "SHA256SUMS"
    checksums_verified = False
    if checksum_file.exists():
        if os.name == "posix":
            tool = "sha256sum"
            if subprocess.run(["which", tool], capture_output=True).returncode == 0:
                subprocess.run([tool, "--check", "--quiet", "SHA256SUMS"], check=True, cwd=root)
            else:
                subprocess.run(["shasum", "-a", "256", "--check", "--quiet", "SHA256SUMS"], check=True, cwd=root)
            checksums_verified = True

    modules = {}
    for name, metadata in inventory["modules"].items():
        module = root / "modules" / f"{name}.ko"
        if not module.exists():
            raise ValueError(f"missing kernel module: {module}")
        module_hash = require_match(f"{name} SHA-256", sha256(module), metadata["sha256"])
        modules[name] = {
            "sha256": module_hash,
            "depends": metadata["depends"],
            "bytes": module.stat().st_size,
        }

    packages = {}
    if not modules_only:
        for package in inventory["packages"]:
            deb = root / package["path"]
            if not deb.exists():
                raise ValueError(
                    f"missing package {package['path']}; download the full Release kit or pass --modules-only"
                )
            packages[package["name"]] = require_match(deb.name, sha256(deb), package["sha256"])

    return {
        "status": "passed",
        "mode": "verify-local-files",
        "openzfs_version": inventory["openzfs_version"],
        "checksums_verified": checksums_verified,
        "modules": modules,
        "packages_verified": len(packages),
    }


def check_kit(root: Path, modules_only: bool = False) -> dict:
    inventory = json.loads((root / "build-inventory.json").read_text(encoding="utf-8"))
    kernel = inventory["kernel"]
    architecture = require_match("architecture", os.uname().machine, kernel["architecture"])
    release = require_match("kernel release", os.uname().release, kernel["release"])
    if kernel["build_marker"] not in Path("/proc/version").read_text(encoding="utf-8"):
        raise ValueError(f"kernel build marker does not match {kernel['build_marker']!r}")
    config = gzip.decompress(Path("/proc/config.gz").read_bytes())
    config_hash = require_match(
        "running kernel config SHA-256", hashlib.sha256(config).hexdigest(), kernel["config_sha256"]
    )
    fit_hash = require_match(
        "boot FIT SHA-256", sha256(Path("/boot/firmware/kernel.itb")), kernel["fit_sha256"]
    )
    if (root / "SHA256SUMS").exists():
        subprocess.run(["sha256sum", "--check", "--quiet", "SHA256SUMS"], check=True, cwd=root)

    modules = {}
    for name, metadata in inventory["modules"].items():
        module = root / "modules" / f"{name}.ko"
        if not module.exists():
            raise ValueError(f"missing kernel module: {module}")
        module_hash = require_match(f"{name} SHA-256", sha256(module), metadata["sha256"])
        vermagic = output(["modinfo", "-F", "vermagic", str(module)]).strip()
        dependencies = output(["modinfo", "-F", "depends", str(module)]).strip()
        modules[name] = {
            "sha256": module_hash,
            "vermagic": require_match(f"{name} vermagic", vermagic, kernel["vermagic"]),
            "depends": require_match(f"{name} dependencies", dependencies, metadata["depends"]),
            "loaded": Path(f"/sys/module/{name}").exists(),
        }

    result = {
        "status": "passed",
        "architecture": architecture,
        "kernel_release": release,
        "kernel_build_marker": kernel["build_marker"],
        "running_config_sha256": config_hash,
        "fit_sha256": fit_hash,
        "modules": modules,
    }

    if modules_only:
        result["userland"] = {"skipped": True, "reason": "--modules-only specified"}
        return result

    with tempfile.TemporaryDirectory(prefix="ea6530-openzfs-preflight-") as scratch:
        stage = Path(scratch)
        for package in inventory["packages"]:
            deb = root / package["path"]
            if not deb.exists():
                raise ValueError(
                    f"missing package {package['path']}; use the full Release kit or pass --modules-only"
                )
            require_match(deb.name, sha256(deb), package["sha256"])
            if package["architecture"] == architecture:
                output(["dpkg-deb", "-x", str(deb), str(stage)])

        env = {key: value for key, value in os.environ.items() if not key.startswith("LD_")}
        env["LD_LIBRARY_PATH"] = os.pathsep.join(
            str(stage / lib) for lib in ("lib/riscv64-linux-gnu", "usr/lib/riscv64-linux-gnu")
        )
        env["LC_ALL"] = "C"
        tools = {}
        for tool in ("zfs", "zpool", "zdb"):
            executable = stage / "sbin" / tool
            libraries = output(["ldd", str(executable)], env=env)
            if "not found" in libraries:
                raise ValueError(f"{tool} has missing runtime dependencies:\n{libraries}")
            for line in libraries.splitlines():
                library, separator, resolved = line.strip().partition(" => ")
                if library.startswith(("libzfs", "libzpool", "libnvpair", "libuutil")):
                    if not separator or not resolved.startswith(f"{stage}/"):
                        raise ValueError(f"{tool} resolves {library} outside the kit")
            tools[tool] = "dependencies resolved"

        version = subprocess.run(
            [str(stage / "sbin/zfs"), "--version"], check=False, capture_output=True, text=True, env=env
        )
        first_line = version.stdout.splitlines()[:1]
        require_match("ZFS userland version", first_line, [f"zfs-{inventory['openzfs_version']}"])
        if version.returncode != 0:
            if modules["zfs"]["loaded"] or version.returncode != 1:
                raise ValueError(f"zfs --version exited {version.returncode}: {version.stderr.strip()}")

        result["userland"] = {
            "version": first_line[0],
            "version_exit_code": version.returncode,
            "tools": tools,
        }

    return result


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Read-only preflight verifier for OpenZFS 2.2.2 on TopsFuture EA6530 (EM20-DK)."
    )
    parser.add_argument(
        "--modules-only",
        action="store_true",
        help="Verify kernel ABI/FIT and spl.ko/zfs.ko without checking bundled Ubuntu userland .deb packages.",
    )
    parser.add_argument(
        "--verify-local-files",
        action="store_true",
        help="Verify local SHA-256 digests only (can run on any host without reading /proc/config.gz or FIT).",
    )
    parser.add_argument(
        "--kit-dir",
        type=Path,
        default=Path(__file__).resolve().parent,
        help="Path to the kit directory (defaults to the directory containing this script).",
    )
    return parser.parse_args()


if __name__ == "__main__":
    args = parse_args()
    try:
        if args.verify_local_files:
            result = check_local_files(args.kit_dir.resolve(), modules_only=args.modules_only)
        else:
            result = check_kit(args.kit_dir.resolve(), modules_only=args.modules_only)
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        print(f"OpenZFS preflight: {error}", file=sys.stderr)
        if isinstance(error, subprocess.CalledProcessError) and error.stderr:
            print(error.stderr.strip(), file=sys.stderr)
        sys.exit(1)
    print(json.dumps(result, indent=2))
