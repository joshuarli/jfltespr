#!/bin/sh
# Patches, configures and builds an ARM kernel in $KBUILD_OUTPUT, failing when Kconfig drops a requested option.
# Usage: build.sh FRAGMENT PATCH..., from the kernel source directory
set -eu
fragment=$1
shift
for change; do
    patch -p1 -R -s -f --dry-run < "$change" > /dev/null || patch -p1 -N < "$change"
done
mkdir -p "$KBUILD_OUTPUT"
make -s multi_v7_defconfig
./scripts/kconfig/merge_config.sh -m -O "$KBUILD_OUTPUT" "$KBUILD_OUTPUT/.config" "$fragment" > /dev/null
make -s olddefconfig
lost=0
while read -r line; do
    case $line in
        '# '*' is not set') option=${line#'# '}; option=${option%' is not set'}; if grep -q "^$option=" "$KBUILD_OUTPUT/.config"; then lost=1; printf 'kept on: %s\n' "$line" >&2; fi ;;
        '' | '#'*) continue ;;
        *=n) option=${line%=n}; if grep -q "^$option=" "$KBUILD_OUTPUT/.config"; then lost=1; printf 'kept on: %s\n' "$line" >&2; fi ;;
        *) if ! grep -qxF "$line" "$KBUILD_OUTPUT/.config"; then lost=1; printf 'dropped: %s\n' "$line" >&2; fi ;;
    esac
done < "$fragment"
[ "$lost" -eq 0 ]
make -s -j20 zImage
make -s -C tools/bootconfig CC=gcc OUTPUT="$KBUILD_OUTPUT/" "$KBUILD_OUTPUT/bootconfig"
