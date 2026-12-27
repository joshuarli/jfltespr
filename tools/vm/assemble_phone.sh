#!/bin/sh
# Usage: assemble_phone.sh TREE OUT DEVICE KERNEL_OUT KERNEL BOOT_IMAGE MISC DEST PARTITION=IMAGE...
# Puts a real phone's images on two GPT disks with the partition names its fstab uses, so that QEMU can start them on the
# virtual phone's KERNEL. The first ramdisk and the androidboot settings are taken from the phone's BOOT_IMAGE.
set -eu
tree=$1
out=$2
device=$3
kernel=$4
image=$5
boot=$6
misc=$7
dest=$8
shift 8
product=$out/target/product/$device
tools=$out/host/linux-x86/bin
export SGDISK="$tools/sgdisk" SIMG2IMG="$tools/simg2img"

rm -rf "$dest"
mkdir -p "$dest"
cp "$image" "$dest/kernel"

number=0
for partition; do
    number=$((number + 1))
    printf '%s %s %s\n' "$product/${partition#*=}" "${partition%%=*}" "$number"
done > "$dest/system.partitions"
python3 "$tree/device/generic/goldfish/build/tools/mk_combined_img.py" -i "$dest/system.partitions" -o "$dest/system.img"
fallocate --dig-holes "$dest/system.img"

truncate -s 6G "$dest/empty-data.img"
"$SGDISK" --clear --new=1:0:+1M --change-name=1:"$misc" --new=2:0:+64M --change-name=2:cache \
    --new=3:0:0 --change-name=3:userdata "$dest/empty-data.img" > "$dest/data.partitions"
cp --sparse=always "$dest/empty-data.img" "$dest/data.img"

"$tools/unpack_bootimg" --boot_img "$boot" --out "$dest/boot" > "$dest/boot.header"
cp "$dest/boot/ramdisk" "$dest/initrd.img"
{
    awk '
        /^command line args: / {
            for (i = 1; i <= NF; i++) {
                if ($i !~ /^androidboot\./ || $i ~ /^androidboot\.boot_devices=/) continue
                at = index($i, "=")
                printf "%s = \"%s\"\n", substr($i, 1, at - 1), substr($i, at + 1)
                found = 1
            }
        }
        END { exit !found }' "$dest/boot.header"
    cat << EOF
androidboot.boot_devices = "4010000000.pcie"
androidboot.serialno = "REHEARSAL0"
androidboot.verifiedbootstate = "orange"
androidboot.hw_timeout_multiplier = "50"
EOF
} > "$dest/bootconfig"
"$kernel/bootconfig" -a "$dest/bootconfig" "$dest/initrd.img"
