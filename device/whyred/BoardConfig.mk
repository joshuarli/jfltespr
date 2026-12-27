TARGET_BOARD_PLATFORM := sdm660
TARGET_BOOTLOADER_BOARD_NAME := whyred
TARGET_ARCH := arm64
TARGET_ARCH_VARIANT := armv8-a
TARGET_CPU_ABI := arm64-v8a
TARGET_CPU_VARIANT := cortex-a53
TARGET_KERNEL_ARCH := arm64

include device/jfltespr/common/BoardConfigPhone.mk

# The bootloader reads the page size from this header and the device tree from the end of the kernel. It ignores the
# addresses, which are the ones postmarketOS and LineageOS use.
BOARD_BOOT_HEADER_VERSION := 0
BOARD_MKBOOTIMG_ARGS := --base 0x00000000 --pagesize 4096 --kernel_offset 0x8000 --ramdisk_offset 0x1000000 --tags_offset 0x100
BOARD_KERNEL_CMDLINE += androidboot.hardware=whyred androidboot.boot_devices=soc@0/c0c4000.mmc
# Partition sizes are the phone's, from the LineageOS board files. `system` has room for Android's system, system_ext and
# product together, so each image is written to the partition of its own name and none is divided.
BOARD_BOOTIMAGE_PARTITION_SIZE := 67108864
BOARD_SYSTEMIMAGE_PARTITION_SIZE := 3221225472
BOARD_VENDORIMAGE_PARTITION_SIZE := 838860800
TARGET_COPY_OUT_SYSTEM_EXT := system/system_ext
TARGET_COPY_OUT_PRODUCT := system/product
BOARD_SYSTEM_EXTIMAGE_FILE_SYSTEM_TYPE :=
BOARD_PRODUCTIMAGE_FILE_SYSTEM_TYPE :=

# An unlocked bootloader does not check these images, and no released one holds a key of this project.
BOARD_AVB_ENABLE := false

BOARD_VENDOR_SEPOLICY_DIRS += device/jfltespr/whyred/sepolicy

$(call soong_config_set,minigbm,platform,msm)
