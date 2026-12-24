#!/bin/sh
# Compiles Android's network BPF programs as Soong does, links tests/armv7/bpf_load.c against the tree's
# libbpf, libelf and zlib for ARMv7, and packs both as an initramfs.
# Usage: build_bpf_probe.sh TREE CLANG_BIN SOURCE.c OUT.cpio.gz
set -eu
tree=$1
clang=$2/clang
source=$3
out=$4
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
mkdir -p "$work/root/bpf" "$work/root/dev" "$work/root/proc" "$work/root/sys" "$work/objects" "$work/include"
progs=$tree/packages/modules/Connectivity/bpf/progs
cd "$tree"
for name in clatd dscpPolicy netd offload test; do
    for variant in "" "@funcs"; do
        set --
        [ -z "$variant" ] || set -- -DBPF_USE_FUNCS
        "$clang" --target=bpf -nostdlibinc -no-canonical-prefixes -O2 -Wall -Werror -Wextra \
            -isystem bionic/libc/include -isystem bionic/libc/kernel/uapi \
            -isystem bionic/libc/kernel/uapi/asm-arm64 -isystem bionic/libc/kernel/android/uapi \
            -I system/core/libcutils/include -I "$progs" -I "$progs/include" \
            -I external/libbpf/src "$@" -g -c -o "$work/root/bpf/$name$variant.o" "$progs/$name$variant.c"
    done
done
ln -s "$tree/external/libbpf/src" "$work/include/bpf"
compile() {
    prefix=$1
    shift
    for file in "$@"; do
        case $file in -*) continue ;; esac
        base=${file##*/}
        # shellcheck disable=SC2086 # the flags are a fixed word list
        arm-linux-gnueabihf-gcc -march=armv7-a -mfpu=neon -O2 -w -D_GNU_SOURCE -D_LARGEFILE64_SOURCE \
            -D_FILE_OFFSET_BITS=64 $flags -c -o "$work/objects/$prefix-${base%.c}.o" "$file"
    done
}
flags="-I external/zlib"
compile z external/zlib/adler32.c external/zlib/crc32.c external/zlib/deflate.c external/zlib/inffast.c \
    external/zlib/inflate.c external/zlib/inftrees.c external/zlib/trees.c external/zlib/zutil.c \
    external/zlib/compress.c external/zlib/uncompr.c external/zlib/gz*.c external/zlib/cpu_features.c
grep -v 'ZSTD' external/elfutils/config.h > "$work/include/config.h"
flags="-std=gnu99 -DHAVE_CONFIG_H -I $work/include -I external/elfutils/lib -I external/elfutils/libelf -I external/zlib"
compile elf external/elfutils/libelf/*.c external/elfutils/lib/eu-search.c
flags="-I external/libbpf/include -I external/libbpf/include/uapi -I external/elfutils/libelf -I external/zlib"
compile bpf external/libbpf/src/*.c
arm-linux-gnueabihf-gcc -march=armv7-a -mfpu=neon -O2 -Wall -Wextra -Werror -static -o "$work/root/init" \
    -isystem external/libbpf/include/uapi -isystem external/libbpf/include -isystem "$work/include" \
    -isystem external/elfutils/libelf -isystem "$progs/include" \
    -isystem system/core/libcutils/include "$source" "$work"/objects/*.o
cd "$work/root"
find . -print | LC_ALL=C sort | cpio -o -H newc --quiet --reproducible > "$work/cpio"
gzip -n < "$work/cpio" > "$out"
