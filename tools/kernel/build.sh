#!/bin/sh
# Patches, configures and builds the ARM kernel of one board in $KBUILD_OUTPUT, failing when Kconfig drops a requested option.
# Usage: build.sh virt|jfltespr REPOSITORY SAMSUNG_KERNEL, from the kernel source directory
set -eu
board=$1
repository=$2
samsung=$3
for change in "$repository"/patches/kernel/*.patch; do
    patch -p1 -R -s -f --dry-run < "$change" > /dev/null || patch -p1 -N < "$change"
done
mkdir -p "$KBUILD_OUTPUT"

case $board in
    virt)
        make -s multi_v7_defconfig
        set -- zImage
        ;;
    jfltespr)
        make -s qcom-apq8064_defconfig
        make -s mod2noconfig
        cp "$repository/kernel/qcom-apq8064-samsung-jfltespr.dts" arch/arm/boot/dts/qcom/
        mkdir -p /work/firmware/samsung
        printf '%s\n' '#include <stdio.h>' 'typedef unsigned char u8;' '#include "barcode_emul_ice4.h"' \
            'int main(void) { return fwrite(spiword_24m, 1, sizeof(spiword_24m), stdout) != sizeof(spiword_24m); }' |
            gcc -x c -I "$samsung/drivers/barcode_emul" -o "$KBUILD_OUTPUT/ice4" -
        "$KBUILD_OUTPUT/ice4" > /work/firmware/samsung/ice4.bin
        set -- zImage qcom/qcom-apq8064-samsung-jfltespr.dtb
        ;;
    *) exit 2 ;;
esac

requested=$KBUILD_OUTPUT/requested.config
cat "$repository/kernel/android-armv7.config" "$repository/kernel/$board.config" > "$requested"
./scripts/kconfig/merge_config.sh -m -O "$KBUILD_OUTPUT" "$KBUILD_OUTPUT/.config" "$requested" > /dev/null
make -s olddefconfig
lost=0
while read -r line; do
    case $line in
        '# '*' is not set') option=${line#'# '}; option=${option%' is not set'}; if grep -q "^$option=" "$KBUILD_OUTPUT/.config"; then lost=1; printf 'kept on: %s\n' "$line" >&2; fi ;;
        '' | '#'*) continue ;;
        *=n) option=${line%=n}; if grep -q "^$option=" "$KBUILD_OUTPUT/.config"; then lost=1; printf 'kept on: %s\n' "$line" >&2; fi ;;
        *) if ! grep -qxF "$line" "$KBUILD_OUTPUT/.config"; then lost=1; printf 'dropped: %s\n' "$line" >&2; fi ;;
    esac
done < "$requested"
[ "$lost" -eq 0 ]
make -s -j20 "$@"

if [ "$board" = jfltespr ]; then
    boot=$KBUILD_OUTPUT/arch/arm/boot
    cat "$boot/zImage" "$boot/dts/qcom/qcom-apq8064-samsung-jfltespr.dtb" > "$boot/zImage-dtb"
    # The bootloader puts the ramdisk 32 MiB above the memory base. The decompressor moves itself, with a 64 KiB stack and heap,
    # to just past where the kernel will unpack, and must stay below that.
    end=$((0x8000 + $(stat -c %s "$boot/Image") + 65536 + $(stat -c %s "$boot/zImage-dtb")))
    printf 'the unpacking kernel ends %s bytes below the ramdisk\n' "$((0x2000000 - end))"
    [ "$end" -le "$((0x2000000))" ]
fi
make -s -C tools/bootconfig CC=gcc OUTPUT="$KBUILD_OUTPUT/" "$KBUILD_OUTPUT/bootconfig"
