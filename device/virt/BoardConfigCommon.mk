# The board of every virtual phone. The including file sets the architecture and TARGET_KERNEL_PATH.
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

# The kernel has every driver built in; the prebuilt modules belong to another kernel.
BOARD_KERNEL_VERSION :=
BOARD_VENDOR_RAMDISK_KERNEL_MODULES :=
BOARD_VENDOR_RAMDISK_KERNEL_MODULES_OPTIONS_FILE :=
BOARD_VENDOR_KERNEL_MODULES :=
BOARD_VENDOR_KERNEL_MODULES_BLOCKLIST_FILE :=
BOARD_SYSTEM_KERNEL_MODULES :=
BOARD_GENERIC_RAMDISK_KERNEL_MODULES_LOAD :=
