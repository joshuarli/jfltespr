$(call inherit-product, device/jfltespr/common/system.mk)
$(call inherit-product, device/jfltespr/virt/vendor.mk)
$(call inherit-product, device/google/cuttlefish/vsoc_arm/bootloader.mk)

PRODUCT_NAME := jfltespr_virt_arm
PRODUCT_DEVICE := virt_arm
PRODUCT_BRAND := jfltespr
PRODUCT_MANUFACTURER := jfltespr
PRODUCT_MODEL := ARMv7 virtual phone
