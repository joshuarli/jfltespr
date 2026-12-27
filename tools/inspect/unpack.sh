#!/bin/sh
# Takes a phone build apart into DEST: the files of each image, the contents of its APEX packages, the parts of each boot
# image, and lists of what they hold. Runs in the build container. Usage: unpack.sh PRODUCT_OUT HOST_BIN BOOT_IMAGES KERNEL_OUT DEST
# BOOT_IMAGES is a directory of finished boot images. DEST must not exist.
set -eu
product=$1
export PATH="$2:$PATH"
boots=$3
kernel=$4
dest=$5
mkdir -p "$dest/root" "$dest/apex" "$dest/boot"

for partition in system system_ext product vendor; do
    image=$product/$partition.img
    [ -e "$image" ] || continue
    printf '%s %s\n' "$partition" "$(stat -c %s "$image")" >> "$dest/sizes"
    fsck.erofs --extract="$dest/root/$partition" --no-preserve "$image" > /dev/null
done
root=$dest/root
# Without a partition of their own these are directories of the system image, which mounts itself at /.
for partition in system_ext product; do
    [ -e "$root/$partition" ] || ln -s "system/system/$partition" "$root/$partition"
done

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
    size=$(stat -c %s "$parts/repacked")
    if cmp -s -n "$size" "$image" "$parts/repacked"; then echo same; else echo different; fi > "$parts/round-trip"
    stat -c %s "$image" > "$parts/size"
    mkdir "$parts/files"
    (cd "$parts/files" && lz4 -dc ../ramdisk | cpio -idm --quiet --no-absolute-filenames -f 'dev/*')
    python3 - "$parts/kernel" "$parts" << 'END'
import pathlib, sys, zlib
data = pathlib.Path(sys.argv[1]).read_bytes()
out = pathlib.Path(sys.argv[2])
start = 0
if data[:2] == b"\x1f\x8b":
    inflate = zlib.decompressobj(31)
    (out / "Image").write_bytes(inflate.decompress(data) + inflate.flush())
    start = len(data) - len(inflate.unused_data)
trees = []
at = data.find(b"\xd0\x0d\xfe\xed", start)
while at >= 0:
    size = int.from_bytes(data[at + 4:at + 8], "big")
    if at + size <= len(data) and data[at + 20:at + 24] == b"\0\0\0\x11":
        trees.append(data[at:at + size])
        at += size
    else:
        at += 4
    at = data.find(b"\xd0\x0d\xfe\xed", at)
for number, tree in enumerate(trees):
    (out / f"{number}.dtb").write_bytes(tree)
END
    for tree in "$parts"/*.dtb; do
        "$kernel/scripts/dtc/dtc" -q -I dtb -O dts -o "${tree%.dtb}.dts" "$tree"
    done
done

find "$root" "$dest/apex" -type f -exec sh -c '
    for file; do
        [ "$(head -c 4 "$file" | tail -c 3)" = ELF ] || continue
        readelf -dW "$file" 2> /dev/null | sed -n "s/.*(NEEDED).*\[\(.*\)\]/\1/p" | while read -r library; do printf "%s %s\n" "$file" "$library"; done
    done' files {} + > "$dest/needed"
