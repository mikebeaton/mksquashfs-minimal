# mksquashfs-minimal

Create compressed, read-only filesystems directly on ARMv7, ARM64 and x86-64 Linux devices with limited storage. Each build is a single, statically linked `mksquashfs` executable. You don’t need a package manager or shared libraries on the device.

Our `mksquashfs` 4.7.5 executables are **472 KiB on ARMv7**, **468 KiB on ARM64** and **467 KiB on x86-64**. The ARM64 and x86-64 builds are about 58% and 56% smaller, respectively, than the corresponding [VHSgunzo static builds](https://github.com/VHSgunzo/squashfs-tools-static/releases/tag/v4.7.5.r2). This lets you keep `mksquashfs` permanently installed on a router but still have about 600 KiB more flash free for applications and updates.

Release numbers follow the upstream SquashFS Tools version, followed by our packaging revision. For example, `4.7.5-1` is our first build of SquashFS Tools 4.7.5, not a prerelease.

## What’s different from a standard build?

We build [SquashFS Tools 4.7.5](https://github.com/plougher/squashfs-tools/blob/708c59ae80853b0845017c33b42e56061cc546cd/squashfs-tools/Makefile) from unmodified source. The main differences from the upstream defaults are:

- **XZ compression only.** Upstream defaults to gzip and also supports XZ, LZO, LZ4 and Zstandard. XZ gives good compression at the cost of slower image creation. Leaving out the other compressors keeps the executable small.
- **One reader by default.** This build uses one reader thread instead of eight to reduce the minimum buffer space needed. To restore upstream defaults add `-small-readers 4 -block-readers 4` to the `mksquashfs` command.
- **No extended attributes.** Like upstream, this build preserves file contents, ownership, Unix permissions and modification times. To keep the executable small, it omits the code that stores extended attributes. Use the standard build if you need to preserve file capabilities, SELinux labels or user-defined attributes.

## Run on Linux

Run `uname -m` on the device where you want to create images. Download the matching pair of files from the [latest release](https://github.com/mikebeaton/mksquashfs-minimal/releases/latest):

| `uname -m` | Executable | Checksum |
|---|---|---|
| `armv7l` | `mksquashfs-armv7` | `mksquashfs-armv7.sha256` |
| `aarch64` | `mksquashfs-arm64` | `mksquashfs-arm64.sha256` |
| `x86_64` | `mksquashfs-x86_64` | `mksquashfs-x86_64.sha256` |

In the download directory, check the file and make it executable. The examples use `arm64`; substitute `armv7` for 32-bit ARMv7 or `x86_64` for Intel and AMD machines.

```sh
sha256sum -c mksquashfs-arm64.sha256 && chmod +x mksquashfs-arm64
```

If your router has OpenSSL but not `sha256sum`, compare `openssl dgst -sha256 mksquashfs-arm64` with the checksum file before running `chmod +x mksquashfs-arm64`. The checksum detects a damaged download. For automated installs, pin the expected checksum independently.

Replace `myprogram` below with the name of an executable in the current directory. This creates `myprogram.sqfs` without changing the original. Choose a new output filename: `-noappend` overwrites an existing image.

```sh
./mksquashfs-arm64 myprogram myprogram.sqfs -comp xz -b 128K -processors 1 -mem 16M -noappend
```

To run the program directly from the image, you need root access, loop devices and a kernel with XZ-compressed SquashFS support. Only mount images you trust. As root, use an empty mount point:

```sh
mkdir /tmp/myprogram
mount -t squashfs -o loop,ro,nodev,nosuid myprogram.sqfs /tmp/myprogram
/tmp/myprogram/myprogram
umount /tmp/myprogram
rmdir /tmp/myprogram
```

Stop the program before unmounting. Linux decompresses blocks as needed and can reclaim cached data when memory is tight.

## Resource use

On an ASUS RT-AX86U running Asuswrt-Merlin, compressing the stock Tailscale 1.106.6 ARM64 daemon took 31 seconds and reduced 39.65 MiB to 18.17 MiB. We used the settings above plus `-no-fragments`. The compressor used about 18 MiB of RAM at peak. `-mem` sets the cache budget, not a process limit. Allow extra RAM for any input or output stored on a RAM filesystem.

## Build and test

The [build script](build.sh) pins the Git commits behind the SquashFS Tools and XZ Utils releases. This lets anyone inspect and rebuild from the exact source we used, even if an upstream release tag subsequently changes. Using XZ’s CMake files from Git also avoids running extra build scripts present only in the release archives, where [part of the 2024 XZ backdoor](https://www.openwall.com/lists/oss-security/2024/03/29/4) was introduced.

The script downloads pinned versions of CMake and the Zig compiler, so you don’t need either installed. It checks every download against a SHA-256 checksum stored in the script. This helps make builds reproducible and prevents new or altered upstream files from silently entering a build.

Run `./build.sh armv7`, `./build.sh arm64` or `./build.sh x86_64` on ARM64 or x86-64 Linux or macOS with Bash, curl, GNU Make, tar with gzip and XZ support, and `sha256sum` or `shasum`. The script writes the Linux executable, checksum and source archive to `dist/`. Nothing is installed system-wide.

To build for the current CPU, run `./build.sh` without an argument. Test that build with `./test.sh` on Linux with `readelf` and `unsquashfs` (Ubuntu packages `binutils` and `squashfs-tools`). CI builds each target twice, compares the executables from the two builds, then checks that all three architectures produce the same filesystem image from identical input. It runs `./test.sh armv7` with `qemu-arm` (Ubuntu package `qemu-user`) on x86-64.

## Source and licensing

The build scripts and executables are distributed under the [GNU GPL, version 2 or later](LICENSE). All builds use upstream SquashFS Tools, [liblzma](https://tukaani.org/xz/) (0BSD), [musl](https://musl.libc.org/) and the [Zig](https://ziglang.org/) compiler runtime (MIT). Each release includes `source.tar.gz` with the build scripts, upstream source archives, runtime sources and licence notices.
