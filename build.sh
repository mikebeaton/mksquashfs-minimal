#!/usr/bin/env bash
# Build a static Linux executable, including on a non-Linux build host.
set -euo pipefail
cd "$(dirname "$0")"
repo=$PWD
export LC_ALL=C
squashfs=708c59ae80853b0845017c33b42e56061cc546cd # 4.7.5
xz=4ff438ec456af147cd881dc2e168c7d555ef5b51 # 5.8.5
zig=0.14.1
cmake=4.5.2
abi=musl
mcpu=baseline
case ${1:-$(uname -m)} in
    armv7|armv7l) arch=armv7; cpu=arm; abi=musleabi; mcpu=generic+v7a;;
    arm64|aarch64) arch=arm64; cpu=aarch64;;
    x86_64) arch=x86_64; cpu=x86_64;;
    *) echo 'Usage: ./build.sh [armv7|arm64|x86_64]' >&2; exit 1;;
esac
case $(uname -m):$(uname -s) in
    arm64:Darwin) host=aarch64-macos
        zig_sha=39f3dc5e79c22088ce878edc821dedb4ca5a1cd9f5ef915e9b3cc3053e8faefa;;
    x86_64:Darwin) host=x86_64-macos
        zig_sha=b0f8bdfb9035783db58dd6c19d7dea89892acc3814421853e5752fe4573e5f43;;
    aarch64:Linux) host=aarch64-linux
        zig_sha=f7a654acc967864f7a050ddacfaa778c7504a0eca8d2b678839c21eea47c992b;;
    x86_64:Linux) host=x86_64-linux
        zig_sha=24aeeec8af16c381934a6cd7d95c807a8cb2cf7df9fa40d359aa884195c4716c;;
    *) echo 'Build on an ARM64 or x86-64 Linux or macOS host.' >&2; exit 1;;
esac
case $host in
    *-macos) platform=macos-universal
        cmake_sha=55d0cc30ab949dfa074a84cce5b90b45554ed035e032cd6470bc8dae09e86778;;
    aarch64-linux) platform=linux-aarch64
        cmake_sha=293b43e1be5c99147cdbe5eac3b217991df9da70657f45f04bf017d809faf553;;
    x86_64-linux) platform=linux-x86_64
        cmake_sha=0a00a79ae6bf9f829d9b88a9b1a770db7a5d6fc188cc18cdec698916ec9c257a;;
esac
if command -v sha256sum >/dev/null; then sha=(sha256sum); else sha=(shasum -a 256); fi
work=$(mktemp -d /tmp/mksquashfs.XXXXXXXX)
trap 'rm -rf "$work"' EXIT
cd "$work"
fetch() {
    curl -qfsSL --proto '=https' --proto-redir '=https' --retry 2 --max-time 300 "$1" -o "$2"
    printf '%s  %s\n' "$3" "$2" | "${sha[@]}" -c -
}
fetch "https://github.com/plougher/squashfs-tools/archive/$squashfs.tar.gz" \
    "squashfs-tools-$squashfs.tar.gz" cf0541e42ab1d115bbdde1ea85e2b1f9ccede93133cbd2f64dfe5b8ed5d0666c
fetch "https://github.com/tukaani-project/xz/archive/$xz.tar.gz" \
    "xz-$xz.tar.gz" ba57fb50af42fa4f17aac0abd713aaa43f24d3bd0a175dc839352fe8a5a00730
fetch "https://ziglang.org/download/$zig/zig-$host-$zig.tar.xz" zig.tar.xz "$zig_sha"
fetch "https://github.com/Kitware/CMake/releases/download/v$cmake/cmake-$cmake-$platform.tar.gz" \
    cmake.tar.gz "$cmake_sha"
tar xzf cmake.tar.gz
cmake_dir="$work/cmake-$cmake-$platform"
if [[ $platform == macos-universal ]]; then cmake_dir+=/CMake.app/Contents; fi
cmake_bin=$cmake_dir/bin/cmake
tar xf zig.tar.xz
mv "zig-$host-$zig" zig
export PATH="$work/zig:$PATH" ZIG_LOCAL_CACHE_DIR="$work/cache" ZIG_GLOBAL_CACHE_DIR="$work/global-cache"
# Restrict Clang's GCC search to Zig's tree. Detecting host GCC >= 9.3.1
# enables outlined ARM64 atomics, making the binary host-dependent.
export CC="zig cc -target $cpu-linux-$abi -mcpu=$mcpu --gcc-toolchain=$work/zig"
export CFLAGS='-Os -ffunction-sections -fdata-sections'

# CMake expects executable paths for ar and ranlib, not Zig subcommands.
for tool in ar ranlib; do
    printf '#!/bin/sh\nexec zig %s "$@"\n' "$tool" > "zig-$tool"
    chmod +x "zig-$tool"
done
tar xzf "xz-$xz.tar.gz"
"$cmake_bin" -S "xz-$xz" -B xz-build -G 'Unix Makefiles' \
    -DCMAKE_SYSTEM_NAME=Linux -DCMAKE_SYSTEM_PROCESSOR="$cpu" \
    -DCMAKE_AR="$work/zig-ar" -DCMAKE_RANLIB="$work/zig-ranlib" \
    -DCMAKE_INSTALL_PREFIX="$work/prefix" -DCMAKE_INSTALL_LIBDIR=lib \
    -DCMAKE_C_FLAGS="$CFLAGS -fvisibility=hidden" \
    -DBUILD_SHARED_LIBS=OFF -DXZ_NLS=OFF -DXZ_THREADS=no -DXZ_ARM64_CRC32=OFF \
    -DXZ_LZIP_DECODER=OFF -DXZ_DOC=OFF -DXZ_TOOL_XZ=OFF -DXZ_TOOL_XZDEC=OFF \
    -DXZ_TOOL_LZMADEC=OFF -DXZ_TOOL_LZMAINFO=OFF -DXZ_TOOL_SCRIPTS=OFF
"$cmake_bin" --build xz-build --target liblzma --parallel 4
"$cmake_bin" --install xz-build --component liblzma_Development

tar xzf "squashfs-tools-$squashfs.tar.gz"
make -j4 -C "squashfs-tools-$squashfs/squashfs-tools" mksquashfs \
    CC="$CC" EXTRA_CFLAGS="-std=gnu99 -I$work/prefix/include" \
    EXTRA_LDFLAGS="-static -Wl,--gc-sections -s -L$work/prefix/lib" \
    GZIP_SUPPORT=0 LZO_SUPPORT=0 LZ4_SUPPORT=0 ZSTD_SUPPORT=0 XZ_SUPPORT=1 \
    COMP_DEFAULT=xz XATTR_SUPPORT=0 SINGLE_READER_THREAD=1

# Supply the upstream source archives, linked runtime sources and build scripts.
cp "$repo"/{build.sh,test.sh,LICENSE,README.md} .
COPYFILE_DISABLE=1 tar czf source.tar.gz build.sh test.sh LICENSE README.md "squashfs-tools-$squashfs.tar.gz" \
    "xz-$xz.tar.gz" zig/LICENSE zig/lib/{compiler_rt,compiler_rt.zig,std,include,libc/musl} \
    zig/lib/libc/include/{generic-musl,arm-linux-musl,arm-linux-any,aarch64-linux-musl,aarch64-linux-any,x86_64-linux-musl,x86-linux-any,any-linux-any}
mkdir -p "$repo/dist"
cp "squashfs-tools-$squashfs/squashfs-tools/mksquashfs" "$repo/dist/mksquashfs-$arch"
cp source.tar.gz "$repo/dist/"
cd "$repo/dist"
"${sha[@]}" "mksquashfs-$arch" | tee "mksquashfs-$arch.sha256"
