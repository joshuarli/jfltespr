#!/bin/sh
# Takes a phone build apart into DEST: the files of each image, the contents of its APEX packages, the parts of each boot
# image, and lists of what they hold. Runs in the build container. Usage: unpack.sh PRODUCT_OUT HOST_BIN BOOT_IMAGES KERNEL_OUT DEST INTERMEDIATES CLANG SYMBOLS
# BOOT_IMAGES is a directory of finished boot images. DEST must not exist. SYMBOLS keeps the symbols that symbols.py finds in INTERMEDIATES and CLANG.
set -eu
product=$1
export PATH="$2:$PATH"
boots=$3
kernel=$4
dest=$5
intermediates=$6
clang=$7
symbols=$8
here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
mkdir -p "$dest/root" "$dest/apex" "$dest/boot"

for partition in system system_ext product vendor; do
    image=$product/$partition.img
    [ -e "$image" ] || continue
    printf '%s %s\n' "$partition" "$(wc -c < "$image")" >> "$dest/sizes"
    fsck.erofs --extract="$dest/root/$partition" --no-preserve "$image" > /dev/null
done
root=$dest/root
# Without a partition of their own these are directories of the system image, which mounts itself at /.
for partition in system_ext product; do
    [ -e "$root/$partition" ] || ln -s "system/system/$partition" "$root/$partition"
done

if [ -e "$product/super.img" ]; then
    python3 "$here/logical.py" "$product/super.img" > "$dest/logical"
fi

apexd_host --tool_path "$(dirname "$2")" --apex_path "$dest/apex" --system_path "$root/system/system" --system_ext_path "$root/system_ext" \
    --product_path "$root/product" --vendor_path "$root/vendor"
checkvintf --check-compat --dirmap "/system:$root/system/system" --dirmap "/system_ext:$root/system_ext" \
    --dirmap "/product:$root/product" --dirmap "/vendor:$root/vendor" --dirmap "/odm:$root/vendor/odm" --dirmap "/apex:$dest/apex" \
    --property ro.product.first_api_level=37 --property ro.board.api_level=202604 > "$dest/vintf" 2>&1 || printf 'exit %s\n' "$?" >> "$dest/vintf"

for image in "$boots"/boot*.img; do
    parts=$dest/boot/$(basename "$image" .img)
    mkdir -p "$parts"
    unpack_bootimg --boot_img "$image" --out "$parts" > "$parts/header"
    unpack_bootimg --boot_img "$image" --out "$parts" --format mkbootimg -0 > "$parts/arguments"
    xargs -0 mkbootimg --output "$parts/repacked" < "$parts/arguments"
    size=$(wc -c < "$parts/repacked")
    if cmp -s -n "$size" "$image" "$parts/repacked"; then echo same; else echo different; fi > "$parts/round-trip"
    wc -c < "$image" > "$parts/size"
    mkdir "$parts/files"
    lz4 -dcq "$parts/ramdisk" > "$parts/ramdisk.cpio"
    (cd "$parts/files" && cpio -idm --quiet --no-absolute-filenames -f 'dev/*' < ../ramdisk.cpio)
    python3 "$here/split_kernel.py" "$parts/kernel" "$parts"
    for tree in "$parts"/*.dtb; do
        "$kernel/scripts/dtc/dtc" -q -I dtb -O dts -o "${tree%.dtb}.dts" "$tree"
    done
done

find "$root" "$dest/apex" -type f -exec sh -c '
    set -eu
    dynamic=$1
    shift
    for file; do
        [ "$(head -c 4 "$file" | tail -c 3)" = ELF ] || continue
        readelf -dW "$file" > "$dynamic"
        awk -v file="$file" "/\(NEEDED\)/ { gsub(/.*\[|\].*/, \"\"); print file, \$0 }" "$dynamic"
    done' files "$dest/dynamic" {} + > "$dest/needed"
rm "$dest/dynamic"
python3 "$here/symbols.py" "$dest" "$intermediates" "$clang" "$kernel" "$symbols"
