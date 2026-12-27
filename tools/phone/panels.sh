#!/bin/sh
# Packs two boot images for each display panel of a phone: boot-PANEL.img is the built one with the kernel that carries that
# panel's device tree, and report-PANEL.img starts that kernel with report_init.c instead of Android. Runs in the build
# container. Usage: panels.sh BOOT_IMAGE HOST_BIN KERNEL_BOOT_DIRECTORY DEST PANEL...
set -eu
image=$1
export PATH="$2:$PATH"
kernels=$3
finished=$4
dest=$finished.partial
shift 4
rm -rf "$dest"
mkdir -p "$dest/parts"
unpack_bootimg --boot_img "$image" --out "$dest/parts" --format mkbootimg -0 > "$dest/arguments"
here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
sh "$here/../vm/build_probe.sh" arm64 "$here/report_init.c" "$dest/parts/report"
# mkbootimg takes the last value of an option it is given twice.
{ cat "$dest/arguments"; printf '%s\0' --cmdline 'console=tty0 rdinit=/init' --ramdisk "$dest/parts/report"; } > "$dest/report-arguments"
for panel; do
    cp "$kernels/Image.gz-dtb-$panel" "$dest/parts/kernel"
    xargs -0 mkbootimg --output "$dest/boot-$panel.img" < "$dest/arguments"
    xargs -0 mkbootimg --output "$dest/report-$panel.img" < "$dest/report-arguments"
done
rm -r "$dest/parts" "$dest/arguments" "$dest/report-arguments"
rm -rf "$finished"
mv "$dest" "$finished"
