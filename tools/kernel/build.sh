#!/bin/sh
# Patches, configures and builds the kernel of one board in $KBUILD_OUTPUT, failing when Kconfig drops a requested option.
# Usage: build.sh BOARD REPOSITORY GOAL..., from the kernel source directory
# KERNEL_BASE, KERNEL_BUILTIN, KERNEL_FRAGMENTS and KERNEL_PATCHES say what to build; tools/registry.xsh describes them.
set -eu
board=$1
repository=$2
shift 2
for directory in $KERNEL_PATCHES; do
    for change in "$repository/patches/kernel/$directory"/*.patch; do
        [ -e "$change" ] || continue
        # With the usual tolerance for changed context, a patch can seem applied where it is not.
        patch -p1 -F0 -R -s -f --dry-run < "$change" > /dev/null || patch -p1 -F0 -N < "$change"
    done
done
mkdir -p "$KBUILD_OUTPUT"
make -s "$KERNEL_BASE"
[ -z "$KERNEL_BUILTIN" ] || make -s mod2noconfig

if [ "$board" = jfltespr ]; then
    cp "$repository/kernel/qcom-apq8064-samsung-jfltespr.dts" arch/arm/boot/dts/qcom/
    mkdir -p /work/firmware/samsung
    printf '%s\n' '#include <stdio.h>' 'typedef unsigned char u8;' '#include "barcode_emul_ice4.h"' \
        'int main(void) { return fwrite(spiword_24m, 1, sizeof(spiword_24m), stdout) != sizeof(spiword_24m); }' |
        gcc -x c -I /work/samsung/drivers/barcode_emul -o "$KBUILD_OUTPUT/ice4" -
    "$KBUILD_OUTPUT/ice4" > /work/firmware/samsung/ice4.bin
fi

requested=$KBUILD_OUTPUT/requested.config
for fragment in $KERNEL_FRAGMENTS; do cat "$repository/kernel/$fragment.config"; done > "$requested"
./scripts/kconfig/merge_config.sh -m -O "$KBUILD_OUTPUT" "$KBUILD_OUTPUT/.config" "$requested" > /dev/null
make -s olddefconfig
sh "$repository/tools/kernel/check_config.sh" "$requested" "$KBUILD_OUTPUT/.config"
# pahole 1.25 writes the kernel's type information in a different order each time when it runs in parallel. Only its rule reads JOBS.
make -s -j20 JOBS=1 "$@"

boot=$KBUILD_OUTPUT/arch/$ARCH/boot
case $board in
    jfltespr)
        cat "$boot/zImage" "$boot/dts/qcom/qcom-apq8064-samsung-jfltespr.dtb" > "$boot/zImage-dtb"
        # The bootloader puts the ramdisk 32 MiB above the memory base. The decompressor moves itself, with a 64 KiB stack and heap,
        # to just past where the kernel will unpack, and must stay below that.
        end=$((0x8000 + $(stat -c %s "$boot/Image") + 65536 + $(stat -c %s "$boot/zImage-dtb")))
        printf 'the unpacking kernel ends %s bytes below the ramdisk\n' "$((0x2000000 - end))"
        [ "$end" -le "$((0x2000000))" ]
        ;;
    whyred)
        # Qualcomm's bootloader for this processor ignores the boot image's addresses. It unpacks the kernel 512 KiB above the
        # memory base and refuses one whose image_size, at byte 16 of the arm64 header, reaches the device tree at 50 MiB.
        end=$((0x80000 + $(od -An -t u8 -j 16 -N 8 "$boot/Image")))
        printf 'the unpacked kernel ends %s bytes below the device tree\n' "$((0x3200000 - end))"
        [ "$end" -lt "$((0x3200000))" ]
        # The phone was sold with two display panels, and the bootloader takes the one device tree that follows the kernel.
        for tree in "$boot"/dts/qcom/sdm636-xiaomi-whyred-*.dtb; do
            panel=${tree##*-}
            cat "$boot/Image.gz" "$tree" > "$boot/Image.gz-dtb-${panel%.dtb}"
        done
        ;;
    *) ;;
esac
make -s -C tools/bootconfig CC=gcc OUTPUT="$KBUILD_OUTPUT/" "$KBUILD_OUTPUT/bootconfig"
