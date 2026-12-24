#!/bin/sh
# Builds the static ARMv7 PID 1 probe and packs it as an initramfs. Usage: build_probe.sh SOURCE.c OUT.cpio.gz
set -eu
source=$1
out=$2
root=$(mktemp -d)
trap 'rm -rf -- "$root"' EXIT
mkdir -p "$root/dev" "$root/proc" "$root/sys"
arm-linux-gnueabihf-gcc -march=armv7-a -mfpu=neon -O2 -Wall -Wextra -Werror -static -o "$root/init" "$source"
cd "$root"
printf '%s\n' . ./dev ./init ./proc ./sys | cpio -o -H newc --quiet --reproducible > "$root.cpio"
gzip -n < "$root.cpio" > "$out"
rm -f -- "$root.cpio"
