#!/bin/sh
# Usage: assemble_virt_arm.sh TREE OUT DEVICE KERNEL_OUT KERNEL DEST
# Packs a build of the virtual phone DEVICE into two GPT disks and an initramfs that QEMU boots without a bootloader,
# so the values a bootloader would pass to Android are computed here.
set -eu
tree=$1
out=$2
device=$3
kernel=$4
image=$5
dest=$6
product=$out/target/product/$device
tools=$out/host/linux-x86/bin
export SGDISK="$tools/sgdisk" SIMG2IMG="$tools/simg2img"

rm -rf "$dest"
mkdir -p "$dest"
cp "$image" "$dest/kernel"

number=0
for image in vbmeta vbmeta_system vbmeta_system_dlkm vbmeta_vendor_dlkm boot init_boot vendor_boot super; do
    number=$((number + 1))
    label=${image}_a
    [ "$image" = super ] && label=super
    printf '%s %s %s\n' "$product/$image.img" "$label" "$number"
done > "$dest/system.partitions"
python3 "$tree/device/generic/goldfish/build/tools/mk_combined_img.py" -i "$dest/system.partitions" -o "$dest/system.img"
fallocate --dig-holes "$dest/system.img"

# Android writes to data.img; a Mac that boots a copy of this directory starts from the empty one.
truncate -s 6G "$dest/empty-data.img"
"$SGDISK" --clear --new=1:0:+1M --change-name=1:misc --new=2:0:+64M --change-name=2:metadata \
    --new=3:0:0 --change-name=3:userdata "$dest/empty-data.img" > "$dest/data.partitions"
cp --sparse=always "$dest/empty-data.img" "$dest/data.img"

digest=$("$tools/avbtool" calculate_vbmeta_digest --image "$product/vbmeta.img")
size=0
for image in vbmeta vbmeta_system vbmeta_system_dlkm vbmeta_vendor_dlkm boot init_boot; do
    "$tools/avbtool" info_image --image "$product/$image.img" > "$dest/$image.avb"
    blocks=$(awk '/^(Header|Authentication|Auxiliary) Block:/ { total += $3 } END { print total }' "$dest/$image.avb")
    size=$((size + blocks))
done
cat > "$dest/bootconfig" << EOF
androidboot.boot_devices = "4010000000.pcie"
androidboot.hardware = "cutf_cvm"
androidboot.fstab_suffix = "virt"
androidboot.slot_suffix = "_a"
androidboot.force_normal_boot = "1"
androidboot.serialno = "$(printf %s "$device" | tr -d _ | tr '[:lower:]' '[:upper:]')0"
androidboot.serialconsole = "1"
androidboot.console = "hvc1"
androidboot.verifiedbootstate = "orange"
androidboot.vbmeta.device_state = "unlocked"
androidboot.vbmeta.hash_alg = "sha256"
androidboot.vbmeta.size = "$size"
androidboot.vbmeta.digest = "$digest"
androidboot.lcd_density = "320"
androidboot.enable_bootanimation = "0"
androidboot.hw_timeout_multiplier = "50"
androidboot.enable_confirmationui = "0"
androidboot.hypervisor.vm.supported = "0"
androidboot.hypervisor.protected_vm.supported = "0"
androidboot.audio.tinyalsa.ignore_output = "true"
androidboot.audio.tinyalsa.simulate_input = "true"
androidboot.cpuvulkan.version = "4202496"
androidboot.hardware.gralloc = "minigbm"
androidboot.hardware.hwcomposer = "drm"
androidboot.hardware.hwcomposer.display_finder_mode = "drm"
androidboot.hardware.hwcomposer.display_framebuffer_format = "rgba"
androidboot.hardware.egl = "angle"
androidboot.hardware.vulkan = "pastel"
androidboot.opengles.version = "196609"
androidboot.vendor.apex.com.android.hardware.keymint = "com.android.hardware.keymint.rust_nonsecure"
androidboot.vendor.apex.com.android.hardware.gatekeeper = "com.android.hardware.gatekeeper.nonsecure"
androidboot.vendor.apex.com.android.hardware.graphics.composer = "com.android.hardware.graphics.composer.drm_hwcomposer"
EOF
cat "$product/ramdisk.img" "$product/vendor_ramdisk.img" > "$dest/initrd.img"
"$kernel/bootconfig" -a "$dest/bootconfig" "$dest/initrd.img"
