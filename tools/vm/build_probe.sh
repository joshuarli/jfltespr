#!/bin/sh
# Builds the static ARMv7 PID 1 probe and packs it as an initramfs. Usage: build_probe.sh SOURCE.c OUT.cpio.gz
set -eu
source=$1
out=$2
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
mkdir -p "$work/root/dev" "$work/root/proc" "$work/root/sys"
arm-linux-gnueabihf-gcc -march=armv7-a -mfpu=neon -O2 -Wall -Wextra -Werror -static -o "$work/root/init" "$source"
cd "$work/root"
printf '%s\n' . ./dev ./init ./proc ./sys | cpio -o -H newc --quiet --reproducible > "$work/cpio"
gzip -n < "$work/cpio" > "$out"
