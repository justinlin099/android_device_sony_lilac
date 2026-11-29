# LineageOS 24 for the Xperia XZ1 Compact G8441

This recipe builds an unofficial Android 17 (`cp2a`) full OTA, boot image and recovery for the international G8441. It selects `lineage_lilac`, the `user` variant, ARM64 MindTheGapps and KernelSU-Next. The build uses the port's AOSP test keys.

## Build

Keep the checkout containing this recipe outside the Android source directory. The following commands run as a regular user with a writable home and configured Git identity. The tested Linux x86-64 build environment is the image `docker.io/lineageos4microg/docker-lineage-cicd@sha256:b14f5e7d112554033b6debc68dd604f4e10563b59f97227fc83c5ea60db586dc`. It provides Repo, Git LFS, Python 3.12, GNU build tools, unzip and debugfs.

Run these commands from the root of the device repository.

```sh
recipe="$(pwd -P)/build-g8441"
mkdir -p "$HOME/g8441-build/src"
cd "$HOME/g8441-build/src"
bash "$recipe/sync.sh"
bash "$recipe/build.sh"
```

The cluster test uses an empty `src` on a 320 GiB volume for sources, toolchains, intermediates and system-image verification. Both scripts default to six parallel jobs. Set `SYNC_JOBS` and `JOBS` separately to adjust them. The toolchains live in `../toolchains` and the Android output under `out/user`. A failed download can be retried with the same command. After a successful sync, rerun `build.sh` to resume an interrupted build.

The Soong graph generator starts with an empty environment. The host-side launcher patch passes `SOONG_GO_MEMORY_LIMIT_GIB` to Go as a soft memory limit for that process. The recipe defaults to 36 GiB. Allow additional memory for the operating system and the other build tools.

## Sources and compatibility changes

`manifest.xml` pins the 1,247 projects used for the G8441 build. These include the maintainer's Lilac, Yoshino, Sony vendor, MSM8998 kernel, system/core and Connectivity sources. The Qualcomm media source is from the MSM8998 CAF branch. Git LFS supplies the public vendor prebuilts. The kernel gitlink pins KernelSU-Next to `465490a26667`. The build selects Clang `r536225` and the pinned ARM and AArch64 cross-compilers.

The device base is `f16d43e5c670`. The recipe applies the exact commit of each of the three device fixes before the additional patches. Those commits remain fixed if a PR is updated. [G8441 BPF profile](https://github.com/justinlin099/android_device_sony_lilac/pull/1) · [Setup and Play services graphics](https://github.com/justinlin099/android_device_sony_lilac/pull/2) · [KernelSU compiler flags](https://github.com/justinlin099/android_device_sony_lilac/pull/3)

| Project | Changes applied by this recipe |
| --- | --- |
| `device/sony/lilac` | Select the legacy compiler paths, fix subdirectory makefile discovery and inherit the ARM64 GApps product with `WITH_GMS=true`. The reference build sets the G8441 vendor security patch date to the platform date. This is a metadata setting. The Sony vendor blobs retain their pinned revisions. |
| `vendor/gapps` | Select the Lilac packaging of Play services. Kernel 4.4 lacks EROFS support. During the build, deapexer extracts the original Google-signed APK and its two permission and preinstallation XML files from the pinned APEX for installation on the ext4 product filesystem. |
| `system/vold` | Support the legacy session keyring for fscrypt v1 on this kernel and handle a missing `/metadata` fstab entry. The keyring change backports [LineageOS commit 5cbee14](https://github.com/LineageOS/android_system_vold/commit/5cbee1431fcd7e0b0174e0bea22a11145f1cf592). |
| `device/sony/yoshino-common`, Qualcomm media and power | Select the Sony-compatible libion implementation, expose the MSM8998 media namespace and honor the board's switch for the default QTI power service. |
| `vendor/lineage` | Handle the relative kernel output directory and export the actual Sony kernel UAPI headers into Soong's declared inputs and outputs for the codec and display builds. |

## Outputs and checks

The build runs `lunch lineage_lilac cp2a user` with `WITH_GMS=true` and `WITH_KSU=true`, then builds `bacon recoveryimage`. The full OTA and `g8441-build-parameters.txt` are under `out/user/target/product/lilac/`. The matching `boot.img` and `recovery.img` paths and SHA-256 digests are in `g8441-SHA256SUMS` in the same directory.

The verification step reads the ext4 system and the kernel from the resulting OTA. It checks the G8441 block-OTA target, `ro.build.type=user`, `ro.debuggable=0`, the BPF init file, the legacy vold symbols, the Play Store, Google Services Framework, Google Setup Wizard and Play services. The APK and both XML payloads must match the pinned MindTheGapps files byte for byte. The embedded kernel must enable KernelSU, SELinux, ION import and the legacy encryption support. The OTA's boot image must match the packaged boot image.
