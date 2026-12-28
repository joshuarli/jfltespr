# The vendor side of a real phone on a mainline kernel: only services that use standard kernel interfaces.
# A product adds its kernel image, its fstab and what its board alone needs.
PRODUCT_SHIPPING_API_LEVEL := 37

$(call inherit-product, $(SRC_TARGET_DIR)/product/handheld_vendor.mk)
$(call inherit-product, $(SRC_TARGET_DIR)/product/languages_full.mk)
$(call inherit-product, $(SRC_TARGET_DIR)/product/updatable_apex.mk)
$(call inherit-product, $(SRC_TARGET_DIR)/product/generic_ramdisk.mk)
$(call inherit-product, $(SRC_TARGET_DIR)/product/emulated_storage.mk)
$(call inherit-product, frameworks/native/build/phone-xhdpi-2048-dalvik-heap.mk)
$(call inherit-product, frameworks/av/services/audiopolicy/audio_policy_config_vendor_1.mk)
$(call inherit-product, hardware/interfaces/audio/aidl/default/audio_effects.mk)

PRODUCT_SOONG_NAMESPACES += device/generic/goldfish

PRODUCT_COPY_FILES += \
    frameworks/native/data/etc/aosp_excluded_hardware.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/aosp_excluded_hardware.xml \
    frameworks/native/data/etc/handheld_core_hardware.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/handheld_core_hardware.xml \
    frameworks/native/data/etc/android.hardware.wifi.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.wifi.xml

PRODUCT_PACKAGES += \
    e2fsck \
    init.phone.rc \
    ueventd.phone.rc

# Display: the kernel's modesetting driver. The processor draws everything, unless the product sets this for a phone whose graphics processor Mesa drives.
ifeq ($(JFLTESPR_MESA),true)
PRODUCT_PACKAGES += \
    gralloc.minigbm \
    libEGL_mesa.phone \
    libGLESv2_mesa.phone \
    libgallium_dri.phone
PRODUCT_VENDOR_PROPERTIES += \
    debug.hwui.renderer=skiagl \
    debug.renderengine.backend=skiaglthreaded \
    ro.hardware.egl=mesa
else
PRODUCT_REQUIRES_INSECURE_EXECMEM_FOR_SWIFTSHADER := true
PRODUCT_PACKAGES += vulkan.pastel
PRODUCT_VENDOR_PROPERTIES += \
    ro.cpuvulkan.version=4202496 \
    ro.hardware.egl=angle \
    ro.hardware.vulkan=pastel
endif
PRODUCT_PACKAGES += \
    android.hardware.graphics.allocator-service.minigbm \
    com.android.hardware.graphics.composer.drm_hwcomposer \
    mapper.minigbm
PRODUCT_VENDOR_PROPERTIES += \
    debug.sf.nobootanimation=1 \
    ro.hardware.gralloc=minigbm \
    ro.opengles.version=196609 \
    vendor.hwc.drm.device=/dev/dri/card0 \
    vendor.minigbm.debug=nocompression

# There is no working secure hardware, so keys and lock screen attempts are protected by software only.
PRODUCT_PACKAGES += \
    com.android.hardware.gatekeeper.nonsecure \
    com.android.hardware.keymint.rust_nonsecure

PRODUCT_PACKAGES += \
    android.hardware.drm-service.clearkey \
    android.hardware.health-service.example \
    android.hardware.media.c2-default-service \
    com.android.hardware.audio \
    com.android.hardware.power \
    com.android.hardware.usb \
    com.android.hardware.wifi \
    com.google.cf.wpa_supplicant \
    jfltespr_audio_policy

# This property belongs to the system, so the vendor image may not set it.
PRODUCT_PRODUCT_PROPERTIES += persist.sys.usb.config=adb

PRODUCT_VENDOR_PROPERTIES += \
    media.c2.hal.selection=aidl \
    persist.sys.zram_enabled=1 \
    ro.carrier=unknown \
    ro.surface_flinger.running_without_sync_framework=true \
    wifi.interface=wlan0

DEVICE_MANIFEST_FILE := device/jfltespr/common/manifest.xml
PRODUCT_OTA_ENFORCE_VINTF_KERNEL_REQUIREMENTS := false
PRODUCT_COMPRESSED_APEX := false
PRODUCT_SET_DEBUGFS_RESTRICTIONS := true
