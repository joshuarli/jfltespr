TARGET_BOARD_PLATFORM := virt_arm
TARGET_ARCH := arm
TARGET_ARCH_VARIANT := armv7-a-neon
TARGET_CPU_ABI := armeabi-v7a
TARGET_CPU_ABI2 := armeabi
# The same as the phone's, so that both share compiled code and the virtual phone runs what the real one does.
TARGET_CPU_VARIANT := krait
TARGET_KERNEL_ARCH := arm

TARGET_KERNEL_PATH := device/jfltespr/kernel/zImage

include device/jfltespr/virt/BoardConfigCommon.mk
