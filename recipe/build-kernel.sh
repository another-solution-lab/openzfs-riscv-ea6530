#!/bin/sh
set -eu
cd /work
export PATH="/toolchain/bin:$PATH"
cross=riscv64-unknown-linux-gnu-
"${cross}gcc" --version | head -1
"${cross}ld" --version | head -1
for tool in gcc make bison flex; do command -v "$tool"; done
test ! -e /work/source
mkdir /work/source /work/obj
tar -xzf kernel.tar.gz -C /work/source --no-same-owner --no-same-permissions
for driver in ms9132 ap6275s; do
    patch -d /work/source/linux -p1 < "/work/kernel-o-$driver-include.patch"
done
make -C /work/source/linux ARCH=riscv CROSS_COMPILE="$cross" mrproper
cp /work/board-running.config /work/obj/.config
make -C /work/source/linux O=/work/obj ARCH=riscv CROSS_COMPILE="$cross" LOCALVERSION=-tps olddefconfig
python3 - <<'PY'
from pathlib import Path
import json,re
def symbols(path):
    rows={}
    for line in Path(path).read_text().splitlines():
        match=re.fullmatch(r'(CONFIG_\w+)=(.*)',line)
        if match:
            rows[match[1]]=match[2]
        match=re.fullmatch(r'# (CONFIG_\w+) is not set',line)
        if match:
            rows[match[1]]='n'
    return rows
recorded=symbols('/work/board-running.config')
rebuilt=symbols('/work/obj/.config')
diff={key:[recorded.get(key),rebuilt.get(key)] for key in sorted(recorded.keys()|rebuilt.keys())
      if recorded.get(key)!=rebuilt.get(key)}
Path('/work/config-diff.json').write_text(json.dumps(diff,indent=2)+'\n')
print('Normalized configuration difference count:',len(diff))
PY
release=$(make -s -C /work/source/linux O=/work/obj ARCH=riscv CROSS_COMPILE="$cross" LOCALVERSION=-tps kernelrelease)
printf 'Candidate kernel release: %s\n' "$release"
test "$release" = 6.6.0-tps
make -j4 -C /work/source/linux O=/work/obj ARCH=riscv CROSS_COMPILE="$cross" LOCALVERSION=-tps vmlinux modules
test -s /work/obj/Module.symvers
sha256sum /work/obj/Module.symvers
