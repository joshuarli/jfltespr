TARGET_BOARD_PLATFORM := apq8064
TARGET_BOOTLOADER_BOARD_NAME := jfltespr
TARGET_ARCH := arm
TARGET_ARCH_VARIANT := armv7-a-neon
TARGET_CPU_ABI := armeabi-v7a
TARGET_CPU_ABI2 := armeabi
TARGET_CPU_VARIANT := krait
TARGET_KERNEL_ARCH := arm
TARGET_NO_RECOVERY := true

include build/make/target/board/BoardConfigMainlineCommon.mk

# The bootloader reads the oldest boot image format, with the device tree appended to the kernel.
BOARD_BOOT_HEADER_VERSION := 0
BOARD_MKBOOTIMG_ARGS := --base 0x80200000 --pagesize 2048 --kernel_offset 0x8000 --ramdisk_offset 0x2000000 --tags_offset 0x100
BOARD_KERNEL_CMDLINE := androidboot.hardware=jfltespr androidboot.boot_devices=soc/12400000.mmc loop.max_part=7
BOARD_RAMDISK_USE_LZ4 := true
BOARD_USES_GENERIC_KERNEL_IMAGE :=
BOARD_USES_RECOVERY_AS_BOOT :=
BOARD_MOVE_RECOVERY_RESOURCES_TO_VENDOR_BOOT :=
BOARD_MOVE_GSI_AVB_KEYS_TO_VENDOR_BOOT :=

# Partition sizes are the phone's, from the LineageOS board files. Its `system` partition holds Android's logical
# partitions, and its `cache` partition, which this Android does not use, is mounted as /metadata.
BOARD_BOOTIMAGE_PARTITION_SIZE := 10485760
BOARD_SUPER_PARTITION_SIZE := 2894069760
BOARD_SUPER_PARTITION_METADATA_DEVICE := system
BOARD_SUPER_PARTITION_GROUPS := android
BOARD_ANDROID_PARTITION_LIST := system system_ext product vendor
BOARD_ANDROID_SIZE := 2889875456
BOARD_BUILD_SUPER_IMAGE_BY_DEFAULT := true
BOARD_USES_METADATA_PARTITION := true
BOARD_FLASH_BLOCK_SIZE := 131072

BOARD_SYSTEMIMAGE_FILE_SYSTEM_TYPE := erofs
BOARD_SYSTEM_EXTIMAGE_FILE_SYSTEM_TYPE := erofs
BOARD_PRODUCTIMAGE_FILE_SYSTEM_TYPE := erofs
BOARD_VENDORIMAGE_FILE_SYSTEM_TYPE := erofs
TARGET_COPY_OUT_SYSTEM_EXT := system_ext
TARGET_COPY_OUT_PRODUCT := product
TARGET_COPY_OUT_VENDOR := vendor
TARGET_USERIMAGES_USE_EXT4 := true

# The phone's bootloader does not verify boot images, and it has no partition for the metadata.
BOARD_AVB_ENABLE := false

BOARD_VENDOR_SEPOLICY_DIRS += device/jfltespr/jfltespr/sepolicy

$(call soong_config_set,minigbm,platform,msm)

# brcmfmac is driven through the kernel's standard wireless interface, like Android's simulated radio.
BOARD_WLAN_DEVICE := emulator
BOARD_WPA_SUPPLICANT_DRIVER := NL80211
BOARD_WPA_SUPPLICANT_PRIVATE_LIB := lib_driver_cmd_simulated_cf_bp
BOARD_HOSTAPD_DRIVER := NL80211
BOARD_HOSTAPD_PRIVATE_LIB := lib_driver_cmd_simulated_cf_bp
WPA_SUPPLICANT_VERSION := VER_0_8_X
WIFI_HAL_INTERFACE_COMBINATIONS := {{{STA}, 1}}
WIFI_DRIVER_FW_PATH_PARAM := "/dev/null"
WIFI_DRIVER_FW_PATH_STA := "/dev/null"
WIFI_DRIVER_FW_PATH_AP := "/dev/null"
