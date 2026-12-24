$(call inherit-product, $(SRC_TARGET_DIR)/product/generic_system.mk)
PRODUCT_ENFORCE_ARTIFACT_PATH_REQUIREMENTS := relaxed

$(call inherit-product, $(SRC_TARGET_DIR)/product/handheld_system_ext.mk)
$(call inherit-product, $(SRC_TARGET_DIR)/product/handheld_product.mk)

# Linux has no ashmem driver, which Android still picks for apps that target older versions.
PRODUCT_PRODUCT_PROPERTIES += \
    ro.boot.vendor.overlay.theme=com.android.internal.systemui.navbar.gestural \
    sys.use_memfd=true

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

PRODUCT_SOONG_ONLY := true
