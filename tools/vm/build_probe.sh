#!/bin/sh
# Builds a static PID 1 for the processor ARCH and packs it as an initramfs. Usage: build_probe.sh arm|arm64 SOURCE.c OUT.cpio.gz
set -eu
arch=$1
source=$2
out=$3
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
mkdir -p "$work/root/dev" "$work/root/proc" "$work/root/sys"
case $arch in
    arm) set -- arm-linux-gnueabihf-gcc -march=armv7-a -mfpu=neon ;;
    arm64) set -- aarch64-linux-gnu-gcc ;;
    *) echo "unknown processor $arch" >&2; exit 2 ;;
esac
"$@" -D_GNU_SOURCE -O2 -Wall -Wextra -Werror -static -o "$work/root/init" "$source"
cd "$work/root"
chmod 755 . dev init proc sys
TZ=UTC0 touch -t 197001010000 . dev init proc sys
printf '%s\n' . ./dev ./init ./proc ./sys | cpio -o -H newc --quiet --reproducible > "$work/cpio"
gzip -n < "$work/cpio" > "$out"
