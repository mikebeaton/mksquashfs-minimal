#!/usr/bin/env bash
# Extract the test image with the system's unsquashfs.
set -euo pipefail
cd "$(dirname "$0")"
export LC_ALL=C
runner=()
case ${1:-$(uname -m)} in
    armv7l|armv7) arch=armv7; machine=ARM
        if [[ $(uname -m) != armv7l ]]; then runner=(qemu-arm -cpu cortex-a7); fi;;
    aarch64|arm64) arch=arm64; machine=AArch64;;
    x86_64) arch=x86_64; machine=X86-64;;
    *) echo 'Test on ARMv7, ARM64 or x86-64 Linux.' >&2; exit 1;;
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
# Identical input on all architectures, including a partial final block.
for ((i=0; i<16; i++)); do cat "$repo/LICENSE"; done > example
chmod 751 example
"${runner[@]}" "$bin" example test.sqfs -comp xz -b 128K -processors 1 -mem 16M -noappend \
    -no-fragments -all-root -root-mode 700 -repro-time 1700000000 -no-progress
unsquashfs -s test.sqfs | grep 'Compression xz'
unsquashfs -no-progress -d out test.sqfs
cmp example out/example
test "$(stat -c %a out/example)" = 751
cp test.sqfs "$repo/dist/"
