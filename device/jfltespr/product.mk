$(call inherit-product, device/jfltespr/common/system.mk)
$(call inherit-product, device/jfltespr/jfltespr/vendor.mk)

PRODUCT_NAME := jfltespr_phone
# The boot image holds the only ramdisk, so the phone's first-stage fstab goes in the generic one.
PRODUCT_ARTIFACT_PATH_REQUIREMENT_ALLOWED_LIST += ramdisk/system/etc/fstab.jfltespr
PRODUCT_DEVICE := jfltespr
PRODUCT_BRAND := samsung
PRODUCT_MANUFACTURER := samsung
PRODUCT_MODEL := SPH-L720
PRODUCT_VENDOR_PROPERTIES += \
    ro.soc.manufacturer=Qualcomm \
    ro.soc.model=APQ8064
