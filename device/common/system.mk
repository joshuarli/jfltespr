# What the virtual phone and the real one have in common: Android without the hardware and apps the project excludes.
$(call inherit-product, $(SRC_TARGET_DIR)/product/generic_system.mk)
PRODUCT_ENFORCE_ARTIFACT_PATH_REQUIREMENTS := relaxed

$(call inherit-product, $(SRC_TARGET_DIR)/product/handheld_system_ext.mk)
$(call inherit-product, $(SRC_TARGET_DIR)/product/handheld_product.mk)

# Linux has no ashmem driver, which Android still picks for apps that target older versions.
PRODUCT_PRODUCT_PROPERTIES += \
    ro.boot.vendor.overlay.theme=com.android.internal.systemui.navbar.gestural \
    sys.use_memfd=true

PRODUCT_PACKAGES += \
    jfltespr_exclusions \
    jfltespr_launcher_overlay \
    jfltespr_settings_overlay

# The default product has no WebView. A product that sets this ships GrapheneOS's own, and still no browser.
ifeq ($(JFLTESPR_WEBVIEW),true)
PRODUCT_PACKAGES += TrichromeWebView
else
PRODUCT_PACKAGES += jfltespr_no_webview
endif

PRODUCT_SOONG_ONLY := true
