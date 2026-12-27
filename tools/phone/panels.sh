#!/bin/sh
# Packs two boot images for each display panel of a phone: boot-PANEL.img is the built one with the kernel that carries that
# panel's device tree, and report-PANEL.img starts that kernel with report_init.c instead of Android. Runs in the build
# container. Usage: panels.sh BOOT_IMAGE HOST_BIN KERNEL_BOOT_DIRECTORY DEST PANEL...
set -eu
image=$1
export PATH="$2:$PATH"
kernels=$3
dest=$4
shift 4
rm -rf "$dest"
mkdir -p "$dest/parts"
unpack_bootimg --boot_img "$image" --out "$dest/parts" --format mkbootimg -0 > "$dest/arguments"
here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
sh "$here/../vm/build_probe.sh" arm64 "$here/report_init.c" "$dest/parts/report"
for panel; do
    cp "$kernels/Image.gz-dtb-$panel" "$dest/parts/kernel"
    xargs -0 mkbootimg --output "$dest/boot-$panel.img" < "$dest/arguments"
    # The inner shell expands its own arguments.
    # shellcheck disable=SC2016
    xargs -0 sh -c 'out=$1 ramdisk=$2; shift 2; exec mkbootimg "$@" --cmdline "console=tty0 rdinit=/init" --ramdisk "$ramdisk" --output "$out"' \
        report "$dest/report-$panel.img" "$dest/parts/report" < "$dest/arguments"
done
rm -r "$dest/parts" "$dest/arguments"
