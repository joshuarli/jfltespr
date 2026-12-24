#!/bin/sh
# Usage: assemble_emulator.sh TREE OUT DEST
# Packs a Soong-only build of the emulator product into the files the emulator reads.
# Only the Make-based build has rules for these; the steps follow build/make/core/Makefile.
set -eu
tree=$1
out=$2
dest=$3
product=$out/target/product/emu64x
tools=$out/host/linux-x86/bin
ramdisk=$out/soong/.intermediates/build/soong/fsgen/sdk_phone64_x86_64_generated_ramdisk_image/android_common/ramdisk.img
goldfish=$tree/device/generic/goldfish/build/tools

rm -rf "$dest"
mkdir -p "$dest/system"
for name in kernel-ranchu kernel_cmdline.txt advancedFeatures.ini config.ini encryptionkey.img userdata.img; do
    cp "$product/$name" "$dest/$name"
done
modem=$dest/data/misc/modem_simulator
mkdir -p "$modem/etc/modem_simulator/files" "$dest/data/misc/emulator/config"
cp "$tree/device/generic/goldfish/hals/radio/data/iccprofile_for_sim0.xml" "$tree/device/generic/goldfish/hals/radio/data/iccprofile_for_sim1.xml" "$modem/"
cp "$tree/device/generic/goldfish/hals/radio/data/numeric_operator.xml" "$modem/etc/modem_simulator/files/"
cp "$tree/device/generic/goldfish/hals/radio/EmulatorRadioConfig/radioconfig.xml" "$dest/data/misc/emulator/config/"
cp "$tree/device/generic/goldfish/emulator-info.txt" "$dest/data/misc/emulator/version.txt"
cp "$product/system/build.prop" "$dest/system/build.prop"
cat "$ramdisk" "$product/vendor_ramdisk.img" > "$dest/ramdisk-qemu.img"

printf '%s vbmeta 1\n%s super 2\n' "$product/vbmeta.img" "$product/super.img" > "$dest/system-qemu-config.txt"
export SGDISK="$tools/sgdisk" SIMG2IMG="$tools/simg2img" AVBTOOL="$tools/avbtool"
python3 "$goldfish/mk_combined_img.py" -i "$dest/system-qemu-config.txt" -o "$dest/system-qemu.img"
fallocate --dig-holes "$dest/system-qemu.img"
"$goldfish/mk_vbmeta_boot_params.sh" "$product/vbmeta.img" "$product/system.img" "$dest/VerifiedBootParams.textproto"
