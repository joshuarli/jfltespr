# The parts of a real phone's board that do not depend on its processor or bootloader.
# The phones have no A/B slots. Unless a board says so, the build names logical partitions for them.
AB_OTA_UPDATER := false
TARGET_NO_RECOVERY := true

include build/make/target/board/BoardConfigMainlineCommon.mk

BOARD_RAMDISK_USE_LZ4 := true
BOARD_USES_GENERIC_KERNEL_IMAGE :=
BOARD_USES_RECOVERY_AS_BOOT :=
BOARD_MOVE_RECOVERY_RESOURCES_TO_VENDOR_BOOT :=
BOARD_MOVE_GSI_AVB_KEYS_TO_VENDOR_BOOT :=
BOARD_USES_METADATA_PARTITION := true
BOARD_FLASH_BLOCK_SIZE := 131072

BOARD_SYSTEMIMAGE_FILE_SYSTEM_TYPE := erofs
BOARD_VENDORIMAGE_FILE_SYSTEM_TYPE := erofs
TARGET_COPY_OUT_VENDOR := vendor
TARGET_USERIMAGES_USE_EXT4 := true

BOARD_VENDOR_SEPOLICY_DIRS += device/jfltespr/common/sepolicy
ifneq ($(JFLTESPR_BOARD_MESA),true)
BOARD_VENDOR_SEPOLICY_DIRS += device/jfltespr/common/sepolicy_software_drawing
endif

# The audio service discards sound and records silence until a board has mixer settings that connect its speaker and microphone.
BOARD_KERNEL_CMDLINE := loop.max_part=7 androidboot.audio.tinyalsa.ignore_output=true androidboot.audio.tinyalsa.simulate_input=true

# The Wi-Fi drivers are used through the kernel's standard wireless interface, like Android's simulated radio.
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
