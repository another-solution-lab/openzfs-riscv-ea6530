#!/bin/sh
set -eu
export PATH="/toolchain/bin:$PATH"
export ARCH=riscv CROSS_COMPILE=riscv64-unknown-linux-gnu- LOCALVERSION=-tps
export CC=riscv64-unknown-linux-gnu-gcc
cd /work/distro-zfs/usr/src/zfs-2.2.2
test -s /work/obj/Module.symvers
./configure --build=x86_64-linux-gnu --host=riscv64-unknown-linux-gnu \
    --with-config=kernel --with-linux=/work/source/linux --with-linux-obj=/work/obj
make -j4 ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" LOCALVERSION="$LOCALVERSION"

for module in spl zfs; do
    result="$PWD/module/$module.ko"
    grep -Fx "$PWD/module/$module.o" module/modules.order
    test -s "$result"
    readelf -h "$result" | grep -E 'Class:|Machine:'
    test "$(modinfo -F vermagic "$result")" = "6.6.0-tps SMP mod_unload riscv"
    sha256sum "$result"
done
