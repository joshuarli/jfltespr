TARGET_BOARD_PLATFORM := virt_arm
TARGET_ARCH := arm
TARGET_ARCH_VARIANT := armv7-a-neon
TARGET_CPU_ABI := armeabi-v7a
TARGET_CPU_ABI2 := armeabi
TARGET_CPU_VARIANT := cortex-a15
TARGET_KERNEL_ARCH := arm

TARGET_KERNEL_PATH := device/jfltespr/kernel/zImage

include device/google/cuttlefish/shared/BoardConfig.mk
include device/google/cuttlefish/shared/bluetooth/BoardConfig.mk
include device/google/cuttlefish/shared/camera/BoardConfig.mk
include device/google/cuttlefish/shared/gnss/BoardConfig.mk
include device/google/cuttlefish/shared/graphics/BoardConfig.mk
include device/google/cuttlefish/shared/identity/BoardConfig.mk
include device/google/cuttlefish/shared/reboot_escrow/BoardConfig.mk
include device/google/cuttlefish/shared/sensors/BoardConfig.mk
include device/google/cuttlefish/shared/swiftshader/BoardConfig.mk
include device/google/cuttlefish/shared/telephony/BoardConfig.mk
include device/google/cuttlefish/shared/vibrator/BoardConfig.mk

# The kernel has every driver built in; there are no 32-bit Arm module prebuilts.
BOARD_KERNEL_VERSION :=
BOARD_VENDOR_RAMDISK_KERNEL_MODULES :=
BOARD_VENDOR_RAMDISK_KERNEL_MODULES_OPTIONS_FILE :=
BOARD_VENDOR_KERNEL_MODULES :=
BOARD_VENDOR_KERNEL_MODULES_BLOCKLIST_FILE :=
BOARD_SYSTEM_KERNEL_MODULES :=
BOARD_GENERIC_RAMDISK_KERNEL_MODULES_LOAD :=
