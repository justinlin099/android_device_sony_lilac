#
# Copyright (C) 2017 The LineageOS Project
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#      http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

### INHERIT FROM YOSHINO-COMMON
include device/sony/yoshino-common/BoardConfigPlatform.mk
include vendor/sony/lilac/BoardConfigVendor.mk

DEVICE_PATH := device/sony/lilac

PRODUCT_PLATFORM := yoshino

# The Yoshino vendor stack exposes a HIDL gralloc 2.1 mapper.
$(call soong_config_set_bool,libui,legacy_gralloc,true)

# Work around the pinned Rust LLVM's arm64 ThinLTO metadata crash.
$(call soong_config_set_bool,lilac,disable_rust_arm64_thinlto,true)

### BOOTLOADER
ifeq ($(TARGET_PRODUCT),lineage_lilac_dcm)
    TARGET_BOOTLOADER_BOARD_NAME := SO-02K
else
    TARGET_BOOTLOADER_BOARD_NAME := G8441
endif

### KERNEL
ifeq ($(TARGET_PRODUCT),lineage_lilac_dcm)
    TARGET_KERNEL_CONFIG := lineage-msm8998-yoshino-lilac_dcm_defconfig
else
    TARGET_KERNEL_CONFIG := lineage-msm8998-yoshino-lilac_defconfig
endif

ifneq ($(filter lineage_lilac lineage_lilac_dcm,$(TARGET_PRODUCT)),)
    # Keep the ramdisk beyond the arm64 kernel image reservation.
    BOARD_MKBOOTIMG_ARGS += --ramdisk_offset 0x04000000
endif

ifneq ($(filter lineage_lilac lineage_lilac_dcm,$(TARGET_PRODUCT)),)
    # Allow a temporary userdebug build to collect complete SELinux denials.
    ifneq ($(WITH_LILAC_PERMISSIVE_BRINGUP):$(TARGET_BUILD_VARIANT),true:userdebug)
        BOARD_KERNEL_CMDLINE := $(filter-out androidboot.selinux=permissive,$(BOARD_KERNEL_CMDLINE))
    endif
    # aconfig initializes before userdata is available on legacy lilac.
    BOARD_ROOT_EXTRA_FOLDERS += metadata/aconfig
    PRODUCT_PRIVATE_SEPOLICY_DIRS += $(DEVICE_PATH)/sepolicy/private
    ifeq ($(WITH_GMS),true)
        PRODUCT_PRIVATE_SEPOLICY_DIRS += $(DEVICE_PATH)/sepolicy/private-gms
    endif
    BOARD_VENDOR_SEPOLICY_DIRS += device/sony/lilac/sepolicy/vendor
endif
BOARD_KERNEL_CMDLINE += androidboot.hardware=lilac

### PARTITIONS
# See also /proc/partitions on the device
BOARD_SYSTEMIMAGE_PARTITION_SIZE := 5242880000
BOARD_USERDATAIMAGE_PARTITION_SIZE := 23753875456
BOARD_VENDORIMAGE_PARTITION_SIZE := 1610612736

### DISPLAY
TARGET_SCREEN_DENSITY := 320

### PROPS
# Add device-specific ones
TARGET_SYSTEM_PROP += $(DEVICE_PATH)/system.prop
TARGET_VENDOR_PROP += $(DEVICE_PATH)/vendor.prop

ifeq ($(WITH_SELINUX_COLLECT),true)
	TARGET_SYSTEM_PROP += $(DEVICE_PATH)/selinux_collect.prop
endif

# KernelSU defaults to enabled upstream, so select the Kconfig explicitly.
ifeq ($(WITH_KSU),true)
    TARGET_KERNEL_CONFIG_EXT += $(DEVICE_PATH)/configs/kernel/ksu.config
else
    TARGET_KERNEL_CONFIG_EXT += $(DEVICE_PATH)/configs/kernel/nonksu.config
endif

# The 4.4 module signing tool needs OpenSSL CMS for SHA-512 signatures.
TARGET_KERNEL_ADDITIONAL_FLAGS += KBUILD_SIGN_FILE_HOSTCC=/usr/bin/cc

ifneq ($(filter lineage_lilac lineage_lilac_dcm,$(TARGET_PRODUCT)),)
    TARGET_KERNEL_ADDITIONAL_FLAGS += PAHOLE=$(abspath prebuilts/kernel-build-tools/linux-x86/bin/pahole)
endif

ifeq ($(TARGET_PRODUCT),lineage_lilac)
$(call soong_config_set,libinit,vendor_init_lib,//device/sony/lilac:libinit_lilac)
endif
