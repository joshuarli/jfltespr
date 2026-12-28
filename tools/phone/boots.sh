#!/bin/sh
# Packs the boot images of a phone: boot.img is the built one, and report.img starts the same kernel with report_init.c instead
# of Android. A phone sold with several display panels gets both for each PANEL, as boot-PANEL.img and report-PANEL.img, with the
# kernel that carries that panel's device tree. Runs in the build container.
# Usage: boots.sh ARCH BOOT_IMAGE HOST_BIN KERNEL_BOOT_DIRECTORY DEST [PANEL...]
set -eu
arch=$1
image=$2
export PATH="$3:$PATH"
kernels=$4
finished=$5
dest=$finished.partial
shift 5
rm -rf "$dest"
mkdir -p "$dest/parts"
unpack_bootimg --boot_img "$image" --out "$dest/parts" --format mkbootimg -0 > "$dest/arguments"
here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
sh "$here/../vm/build_probe.sh" "$arch" "$here/report_init.c" "$dest/parts/report"
# mkbootimg takes the last value of an option it is given twice.
{ cat "$dest/arguments"; printf '%s\0' --cmdline 'console=tty0 rdinit=/init' --ramdisk "$dest/parts/report"; } > "$dest/report-arguments"
if [ $# -eq 0 ]; then
    cp "$image" "$dest/boot.img"
    xargs -0 mkbootimg --output "$dest/report.img" < "$dest/report-arguments"
fi
for panel; do
    cp "$kernels/Image.gz-dtb-$panel" "$dest/parts/kernel"
    xargs -0 mkbootimg --output "$dest/boot-$panel.img" < "$dest/arguments"
    xargs -0 mkbootimg --output "$dest/report-$panel.img" < "$dest/report-arguments"
done
rm -r "$dest/parts" "$dest/arguments" "$dest/report-arguments"
rm -rf "$finished"
mv "$dest" "$finished"
