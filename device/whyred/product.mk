$(call inherit-product, $(SRC_TARGET_DIR)/product/core_64_bit_only.mk)
$(call inherit-product, device/jfltespr/common/system.mk)
$(call inherit-product, device/jfltespr/common/phone.mk)
# The system image also holds system_ext and product, which this rule keeps out of it.
PRODUCT_ENFORCE_ARTIFACT_PATH_REQUIREMENTS := false

PRODUCT_NAME := whyred_phone
# The boot image holds the only ramdisk, so the phone's first-stage fstab goes in the generic one.
PRODUCT_ARTIFACT_PATH_REQUIREMENT_ALLOWED_LIST += ramdisk/system/etc/fstab.whyred
PRODUCT_DEVICE := whyred
PRODUCT_BRAND := xiaomi
PRODUCT_MANUFACTURER := Xiaomi
PRODUCT_MODEL := Redmi Note 5 Pro

PRODUCT_COPY_FILES += \
    device/jfltespr/kernel/Image.gz-dtb-tianma:kernel \
    $(foreach file,ath10k/WCN3990/hw1.0/board-2.bin ath10k/WCN3990/hw1.0/firmware-5.bin qcom/a530_pfp.fw qcom/a530_pm4.fw,\
        device/jfltespr/firmware/$(file):$(TARGET_COPY_OUT_VENDOR)/firmware/$(file))

# The phone's modem partition is mounted over this directory, which must exist in the image.
PRODUCT_COPY_FILES += device/jfltespr/whyred/firmware.json:$(TARGET_COPY_OUT_VENDOR)/firmware/modem/firmware.json

PRODUCT_PACKAGES += \
    fstab.whyred \
    fstab.whyred.ramdisk \
    init.whyred.rc

# The Wi-Fi radio is run by the modem's processor, which boots only while something serves it its files.
PRODUCT_SOONG_NAMESPACES += device/linaro/dragonboard
PRODUCT_PACKAGES += \
    rmtfs \
    tqftpserv \
    wlanmdsp.mbn.whyred

PRODUCT_VENDOR_PROPERTIES += \
    ro.sf.lcd_density=440 \
    ro.soc.manufacturer=Qualcomm \
    ro.soc.model=SDM636
