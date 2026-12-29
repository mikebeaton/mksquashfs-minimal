#!/usr/bin/env bash
# Build a static Linux executable, including on a non-Linux build host.
set -euo pipefail
cd "$(dirname "$0")"
repo=$PWD
export LC_ALL=C
squashfs=4.7.5
xz=5.8.5
zig=0.14.1
case ${1:-$(uname -m)} in
    arm64|aarch64) arch=arm64; target=aarch64-linux-musl;;
    x86_64) arch=x86_64; target=x86_64-linux-musl;;
    *) echo 'Usage: ./build.sh [arm64|x86_64]' >&2; exit 1;;
esac
case $(uname -m):$(uname -s) in
    arm64:Darwin) host=aarch64-macos; build=aarch64-apple-darwin
        zig_sha=39f3dc5e79c22088ce878edc821dedb4ca5a1cd9f5ef915e9b3cc3053e8faefa;;
    x86_64:Darwin) host=x86_64-macos; build=x86_64-apple-darwin
        zig_sha=b0f8bdfb9035783db58dd6c19d7dea89892acc3814421853e5752fe4573e5f43;;
    aarch64:Linux) host=aarch64-linux; build=aarch64-unknown-linux-gnu
        zig_sha=f7a654acc967864f7a050ddacfaa778c7504a0eca8d2b678839c21eea47c992b;;
    x86_64:Linux) host=x86_64-linux; build=x86_64-unknown-linux-gnu
        zig_sha=24aeeec8af16c381934a6cd7d95c807a8cb2cf7df9fa40d359aa884195c4716c;;
    *) echo 'Build on an ARM64 or x86-64 Linux or macOS host.' >&2; exit 1;;
esac
if command -v sha256sum >/dev/null; then sha=(sha256sum); else sha=(shasum -a 256); fi
work=$(mktemp -d /tmp/mksquashfs.XXXXXXXX)
trap 'rm -rf "$work"' EXIT
cd "$work"
fetch() {
    curl -qfsSL --proto '=https' --proto-redir '=https' --retry 2 --max-time 300 "$1" -o "$2"
    printf '%s  %s\n' "$3" "$2" | "${sha[@]}" -c -
}
fetch "https://github.com/plougher/squashfs-tools/archive/refs/tags/$squashfs.tar.gz" \
    "squashfs-tools-$squashfs.tar.gz" 547b7b7f4d2e44bf91b6fc554664850c69563701deab9fd9cd7e21f694c88ea6
fetch "https://github.com/tukaani-project/xz/releases/download/v$xz/xz-$xz.tar.gz" \
    "xz-$xz.tar.gz" 7393bd41ebac79c9817547f27b599a55db5574978f5902453f5a9e6665fec789
fetch "https://ziglang.org/download/$zig/zig-$host-$zig.tar.xz" zig.tar.xz "$zig_sha"
tar xf zig.tar.xz
mv "zig-$host-$zig" zig
export PATH="$work/zig:$PATH" ZIG_LOCAL_CACHE_DIR="$work/cache" ZIG_GLOBAL_CACHE_DIR="$work/global-cache"
export CC="zig cc -target $target -mcpu=baseline" AR='zig ar' RANLIB='zig ranlib'
export CFLAGS='-Os -ffunction-sections -fdata-sections'
tar xzf "xz-$xz.tar.gz"
mkdir xz-build
cd xz-build
NM=nm STRIP=false "../xz-$xz/configure" --build="$build" --host="$target" --prefix="$work/prefix" \
    --disable-shared --enable-static --disable-doc --disable-nls --disable-xz \
    --disable-xzdec --disable-lzmadec --disable-lzmainfo --disable-scripts \
    --disable-arm64-crc32 --enable-threads=no --disable-lzip-decoder
make -j4 -C src/liblzma install
cd "$work"
tar xzf "squashfs-tools-$squashfs.tar.gz"
# Pass the feature directly to Clang: Zig 0.14.1's -mno-outline-atomics
# still produces out-of-line calls in reader.c on an ARM64 Linux host.
if [[ $arch == arm64 ]]; then CFLAGS+=' -Xclang -target-feature -Xclang -outline-atomics'; fi
make -j4 -C "squashfs-tools-$squashfs/squashfs-tools" mksquashfs \
    CC="$CC" EXTRA_CFLAGS="-std=gnu99 -I$work/prefix/include" \
    EXTRA_LDFLAGS="-static -Wl,--gc-sections -s -L$work/prefix/lib" \
    GZIP_SUPPORT=0 LZO_SUPPORT=0 LZ4_SUPPORT=0 ZSTD_SUPPORT=0 XZ_SUPPORT=1 \
    COMP_DEFAULT=xz XATTR_SUPPORT=0 SINGLE_READER_THREAD=1

# Supply the upstream source archives, linked runtime sources and build scripts.
cp "$repo"/{build.sh,test.sh,LICENSE,README.md} .
COPYFILE_DISABLE=1 tar czf source.tar.gz build.sh test.sh LICENSE README.md "squashfs-tools-$squashfs.tar.gz" \
    "xz-$xz.tar.gz" zig/LICENSE zig/lib/{compiler_rt,compiler_rt.zig,std,include,libc/musl} \
    zig/lib/libc/include/{generic-musl,aarch64-linux-musl,aarch64-linux-any,x86_64-linux-musl,x86-linux-any,any-linux-any}
mkdir -p "$repo/dist"
cp "squashfs-tools-$squashfs/squashfs-tools/mksquashfs" "$repo/dist/mksquashfs-$arch"
cp source.tar.gz "$repo/dist/"
cd "$repo/dist"
"${sha[@]}" "mksquashfs-$arch" | tee "mksquashfs-$arch.sha256"
