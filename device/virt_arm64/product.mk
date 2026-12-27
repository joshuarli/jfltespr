$(call inherit-product, $(SRC_TARGET_DIR)/product/core_64_bit_only.mk)
$(call inherit-product, device/jfltespr/common/system.mk)
$(call inherit-product, device/jfltespr/virt/vendor.mk)
$(call inherit-product, device/google/cuttlefish/vsoc_arm64/bootloader.mk)

PRODUCT_NAME := jfltespr_virt_arm64
PRODUCT_DEVICE := virt_arm64
PRODUCT_BRAND := jfltespr
PRODUCT_MANUFACTURER := jfltespr
PRODUCT_MODEL := ARM64 virtual phone
