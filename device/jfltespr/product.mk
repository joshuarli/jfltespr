$(call inherit-product, device/jfltespr/common/system.mk)
$(call inherit-product, device/jfltespr/common/phone.mk)

# The phone's `system` partition is too small for Android's images side by side, so it is divided into logical ones.
PRODUCT_USE_DYNAMIC_PARTITIONS := true

PRODUCT_COPY_FILES += device/jfltespr/kernel/zImage-dtb:kernel
PRODUCT_PACKAGES += \
    fstab.jfltespr \
    fstab.jfltespr.ramdisk \
    init.jfltespr.rc

PRODUCT_NAME := jfltespr_phone
# The boot image holds the only ramdisk, so the phone's first-stage fstab goes in the generic one.
PRODUCT_ARTIFACT_PATH_REQUIREMENT_ALLOWED_LIST += ramdisk/system/etc/fstab.jfltespr
PRODUCT_DEVICE := jfltespr
PRODUCT_BRAND := samsung
PRODUCT_MANUFACTURER := samsung
PRODUCT_MODEL := SPH-L720
PRODUCT_VENDOR_PROPERTIES += \
    ro.sf.lcd_density=480 \
    ro.soc.manufacturer=Qualcomm \
    ro.soc.model=APQ8064
