#!/usr/bin/env bash
# Run the native Linux build. Extract its image with the system's unsquashfs.
set -euo pipefail
cd "$(dirname "$0")"
export LC_ALL=C
case $(uname -m) in
    aarch64) arch=arm64; machine=AArch64;;
    x86_64) arch=x86_64; machine=X86-64;;
    *) echo 'Test on ARM64 or x86-64 Linux.' >&2; exit 1;;
esac
repo=$PWD
cd dist
sha256sum -c "mksquashfs-$arch.sha256"
bin=$PWD/mksquashfs-$arch
readelf -h "$bin" | grep "Machine:.*$machine"
elf=$(readelf -l -d "$bin")
if grep -E 'INTERP|NEEDED' <<< "$elf"; then exit 1; fi

t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
cd "$t"
# Identical input on both architectures, including a partial final block.
for ((i=0; i<16; i++)); do cat "$repo/LICENSE"; done > example
chmod 751 example
"$bin" example test.sqfs -comp xz -b 128K -processors 1 -mem 16M -noappend \
    -no-fragments -all-root -root-mode 700 -repro-time 1700000000 -no-progress
unsquashfs -s test.sqfs | grep 'Compression xz'
unsquashfs -no-progress -d out test.sqfs
cmp example out/example
test "$(stat -c %a out/example)" = 751
cp test.sqfs "$repo/dist/"
