#!/bin/sh
# Packs Android's own shell, linker and libraries for ARMv7 as an initramfs that runs SCRIPT with that shell.
# Usage: build_userspace.sh PRODUCT_OUT INIT.c SCRIPT OUT.cpio.gz
set -eu
product=$1
init=$2
script=$3
out=$4
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
root=$work/root
mkdir -p "$root/dev" "$root/proc" "$root/sys" "$root/tmp" "$root/system/bin" "$root/system/lib" "$root/linkerconfig"
cp "$product/system/bin/bootstrap/linker" "$product/system/bin/sh" "$product/system/bin/toybox" "$root/system/bin/"
for library in "$product"/system/lib/*.so "$product"/system/lib/bootstrap/*.so; do
    [ -L "$library" ] || cp "$library" "$root/system/lib/"
done
for applet in cat chmod cut dd grep id ls mkdir mount sha256sum sync touch uname; do ln -s toybox "$root/system/bin/$applet"; done
cp "$script" "$root/probe.sh"
arm-linux-gnueabihf-gcc -march=armv7-a -mfpu=neon -O2 -Wall -Wextra -Werror -static -o "$root/init" "$init"
cd "$root"
find . -print > "$work/files"
LC_ALL=C sort -o "$work/files" "$work/files"
cpio -o -H newc --quiet --reproducible < "$work/files" > "$work/cpio"
gzip -n < "$work/cpio" > "$out"
