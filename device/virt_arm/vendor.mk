# Cuttlefish's slim phone vendor side without the hardware this device never exposes:
# radio, Bluetooth, GNSS, camera, NFC, UWB, Thread and biometrics.
CF_VENDOR_NO_UWB := true
CF_VENDOR_NO_THREADNETWORK := true
LOCAL_ENABLE_WIDEVINE := false
LOCAL_ENABLE_CONFIRMATIONUI := false
LOCAL_ENABLE_OEMLOCK := false
LOCAL_ENABLE_LIGHT := false
# Cuttlefish's own sensors are fed by its host process, which QEMU does not have.
LOCAL_SENSOR_PRODUCT_PACKAGE := com.android.hardware.sensors

PRODUCT_MANIFEST_FILES += device/google/cuttlefish/shared/config/product_manifest.xml
SYSTEM_EXT_MANIFEST_FILES += device/google/cuttlefish/shared/config/system_ext_manifest.xml

$(call inherit-product, $(SRC_TARGET_DIR)/product/handheld_vendor.mk)
$(call inherit-product, frameworks/native/build/phone-xhdpi-2048-dalvik-heap.mk)
$(call inherit-product, device/google/cuttlefish/shared/graphics/device_vendor.mk)
$(call inherit-product, device/google/cuttlefish/shared/identity/device_vendor.mk)
$(call inherit-product, device/google/cuttlefish/shared/swiftshader/device_vendor.mk)
$(call inherit-product, device/google/cuttlefish/shared/sensors/device_vendor.mk)
$(call inherit-product, device/google/cuttlefish/shared/vibrator/device_vendor.mk)
$(call inherit-product, device/google/cuttlefish/shared/device.mk)

PRODUCT_COPY_FILES += \
    frameworks/native/data/etc/handheld_core_hardware.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/handheld_core_hardware.xml \
    frameworks/native/data/etc/android.hardware.ethernet.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.ethernet.xml \
    frameworks/native/data/etc/aosp_excluded_hardware.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/aosp_excluded_hardware.xml \
    device/jfltespr/virt_arm/excluded_hardware.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/jfltespr_excluded_hardware.xml

PRODUCT_PACKAGES += \
    cuttlefish_phone_overlay_frameworks_base_core \
    fstab.virt_arm \
    fstab.virt_arm.vendor_ramdisk

# The only network interface is wired; Cuttlefish would rename it for its simulated modem.
PRODUCT_VENDOR_PROPERTIES += ro.vendor.disable_rename_eth0=true

TARGET_BOARD_INFO_FILE := device/google/cuttlefish/shared/slim/android-info.txt
