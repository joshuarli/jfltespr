$(call inherit-product, device/jfltespr/common/system.mk)
$(call inherit-product, device/jfltespr/virt_arm/vendor.mk)
$(call inherit-product, device/google/cuttlefish/vsoc_arm/bootloader.mk)

PRODUCT_NAME := jfltespr_virt_arm
PRODUCT_DEVICE := virt_arm
PRODUCT_BRAND := jfltespr
PRODUCT_MANUFACTURER := jfltespr
PRODUCT_MODEL := ARMv7 virtual phone
PRODUCT_VENDOR_PROPERTIES += \
    ro.soc.manufacturer=$(PRODUCT_MANUFACTURER) \
    ro.soc.model=$(PRODUCT_DEVICE)
