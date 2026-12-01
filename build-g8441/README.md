# LineageOS 24 for the Xperia XZ1 Compact G8441

This recipe builds an unofficial Android 17 (`cp2a`) full OTA, boot image and recovery for the international G8441. It selects `lineage_lilac`, the `user` variant, ARM64 MindTheGapps and KernelSU-Next. The build uses the port's AOSP test keys.

## Build

Keep the checkout containing this recipe outside the Android source directory. The following commands run as a regular user with a writable home and configured Git identity. The tested Linux x86-64 build environment is the image `docker.io/lineageos4microg/docker-lineage-cicd@sha256:b14f5e7d112554033b6debc68dd604f4e10563b59f97227fc83c5ea60db586dc`. It provides Repo, Git LFS, Python 3.12, GNU build tools, unzip and debugfs.

Run these commands from the device repository with this recipe checked out. They select the Android incremental, Android build timestamp and parallelism of the tested build `1796162519`. For a new build, omit `BUILD_NUMBER` and `BUILD_DATETIME` to use the normal build defaults.

```sh
recipe="$(pwd -P)/build-g8441"
mkdir -p "$HOME/g8441-build/src"
cd "$HOME/g8441-build/src"
bash "$recipe/sync.sh"
BUILD_NUMBER=1796162519 BUILD_DATETIME=1796162519 JOBS=8 GOMAXPROCS=8 \
    SOONG_GO_MEMORY_LIMIT_GIB=36 bash "$recipe/build.sh"
```

The clean cluster build of `1795955441` started with an empty `src` on a 320 GiB volume for sources, toolchains, intermediates and system-image verification. Both scripts default to six parallel jobs. Set `SYNC_JOBS` and `JOBS` separately to adjust them. The toolchains live in `../toolchains` and the Android output under `out/user`. A failed download can be retried with the same command. After a successful sync, rerun `build.sh` to resume an interrupted build. The recipe runs `m installclean` before rebuilding the product files so an earlier output directory cannot carry forward an excluded APK.

The Soong graph generator starts with an empty environment. The host-side launcher patch passes `SOONG_GO_MEMORY_LIMIT_GIB` to Go as a soft memory limit for that process. The recipe defaults to 36 GiB. Allow additional memory for the operating system and the other build tools.

## Sources and compatibility changes

`manifest.xml` pins the 1,247 projects used for the G8441 build. At the start of each build, the recipe compares every `justinlin099` checkout with its live upstream branch and records both revisions in the log and in `g8441-build-parameters.txt`. Git LFS supplies the public vendor prebuilts. The kernel gitlink pins KernelSU-Next to `465490a26667`. The build selects Clang `r536225` and the pinned ARM and AArch64 cross-compilers.

The device base is `a1bab43411b9`. It supplies the GApps-specific ION policy and includes the device subdirectories in the Android build. The recipe applies the G8441 BPF profile, KernelSU compiler flags and Sony voice calibration fix. [BPF PR #1](https://github.com/justinlin099/android_device_sony_lilac/pull/1) · [KernelSU PR #3](https://github.com/justinlin099/android_device_sony_lilac/pull/3) · [Audio PR #6 at `2e2d590`](https://github.com/justinlin099/android_device_sony_lilac/commit/2e2d59008fa5acf90a0243e6ec37506c95b46c68)

`build.sh` applies the bundled `lilac-call-volume-acdb.patch` to the pinned device checkout. This lets Sony's 32-bit ACDB loader in `hal_audio_default` open `/dev/ion` read-only and use `ION_IOC_ALLOC`, `ION_IOC_FREE` and `ION_IOC_SHARE` for voice calibration. After the build the script checks both rules in the generated vendor SELinux policy.

| Project | Changes applied by this recipe |
| --- | --- |
| `device/sony/lilac` | Select the legacy compiler paths and inherit the ARM64 GApps product with `WITH_GMS=true`. The reference build sets the G8441 vendor security patch date to the platform date. This is a metadata setting. The Sony vendor blobs retain their pinned revisions. |
| `device/sony/lilac`, `packages/apps/Dialer` | Omit the stock Contacts, Calendar, Gallery, Music, Clock, Messaging and Jelly apps. The platform Dialer and DocumentsUI remain packaged with their app drawer entries hidden. |
| `frameworks/opt/telephony` | During outgoing IMS alerting on Lilac, let call progression events drive local ringback. [Ringback patch](../patches/telephony/lilac-ims-ringback.patch) |
| `vendor/gapps` | Select the Lilac packaging of Play services. Kernel 4.4 lacks EROFS support. During the build, deapexer extracts the original Google-signed APK and its two permission and preinstallation XML files from the pinned APEX for installation on the ext4 product filesystem. |
| `system/vold` | Support the legacy session keyring for fscrypt v1 on this kernel and handle a missing `/metadata` fstab entry. The keyring change backports [LineageOS commit 5cbee14](https://github.com/LineageOS/android_system_vold/commit/5cbee1431fcd7e0b0174e0bea22a11145f1cf592). |
| `device/sony/yoshino-common`, Qualcomm power | Select Sony's legacy libion implementation and honor the board's switch for the default QTI power service. The upstream Yoshino tree at `1663001f7642` supplies the MSM8998 media modules. |
| `vendor/lineage` | Handle the relative kernel output directory and export the actual Sony kernel UAPI headers into Soong's declared inputs and outputs for the codec and display builds. |

## Outputs and checks

The build runs `lunch lineage_lilac cp2a user` with `WITH_GMS=true` and `WITH_KSU=true`, then builds `bacon recoveryimage`. The full OTA and `g8441-build-parameters.txt` are under `out/user/target/product/lilac/`. The matching `boot.img` and `recovery.img` paths and SHA-256 digests are in `g8441-SHA256SUMS` in the same directory.

Android version settings on the G8441 show `24.0-YYYYMMDD` using the UTC build date, kernel release `4.4.302`, and the Android build ID in the build-number field. The OTA filename includes the build type, options and device codename.

The verification step reads the ext4 system and the kernel from the resulting OTA. It checks the G8441 block-OTA target, `ro.build.type=user`, `ro.debuggable=0`, the BPF init file, the legacy vold symbols, the Play Store, Google Services Framework, Google Setup Wizard and Play services. The APK and both XML payloads must match the pinned MindTheGapps files byte for byte. The embedded kernel must enable KernelSU, SELinux, ION import and the legacy encryption support. The OTA's boot image must match the packaged boot image.

The build checks that the excluded APKs are absent, the platform Dialer has no launcher activity and still declares its dialing and in-call interfaces, and DocumentsUI declares `ACTION_OPEN_DOCUMENT`. It also compares the installed DocumentsUI launcher override with the patched device configuration.

## Reference build 1796162519

The 2026-12-01 cluster build applied the three additional patches to the sources used to rebuild `1796136056` from PR #4 at `4c5e068`. It reused compiled intermediates and restaged the product with `m installclean`. The reference OTA was `lineage-24.0-20261201-UNOFFICIAL-GMS-KSU-lilac.zip` with SHA-256 `d753d86ccb1f959c25a7228e3194cdc177fb6262b0d4701862fe9b30bcdfbf42`. The released ZIP can differ from a rebuild because the build host and build time affect the output.

A physical G8441 accepted the OTA over ADB sideload from `1796136056`. Recovery returned status `0`, Android finished booting as `user`, and the existing profile and its 24 user-installed apps were preserved. The app drawer and document picker checks passed. Google Phone and Google Messages remained selected on the test device. The tested OTA includes the stock calculator.

On outgoing VoLTE and Wi-Fi calling tests, the tester heard ringback before answer and clear speech after answer. The device reported LTE with Wi-Fi off for the first check and IWLAN for the second.

## Reference build 1796136056

To build this earlier version, use its recipe in a separate Android source directory. Run the sync step from that recipe and set `BUILD_NUMBER=1796136056` and `BUILD_DATETIME=1796136358` when invoking `build.sh`. [Recipe for 1796136056 at `4c5e068`](https://github.com/drstoehr/android_device_sony_lilac/tree/4c5e068af22f0d2742f478b330daa2feb09c29ef/build-g8441)

The 2026-12-01 cluster build reused the source and output from the previous reference build and added the bundled audio patch. All seven maintainer revisions matched the pinned manifest at build time. The tested OTA was `lineage-24.0-20261201-UNOFFICIAL-GMS-KSU-lilac.zip`, SHA-256 `b6782cb9d6b275dd256c5f71f76301acad9e85a898af8ad3373d77749eb1c950`. The SHA-256 of `/vendor/etc/selinux/precompiled_sepolicy` in this OTA was `7d53cc09a1c9939da20933792e09998ba4c3b6121cc33d3f89bdfb8a67038f29`. LineageOS uses the build host's UTC date for the ZIP name, and the kernel records the build host and time. A later compilation can therefore produce a different filename and OTA digest.

A physical G8441 updated from `1796060223` with user data preserved. SELinux was enforcing and the loader logged `ACDB -> init done!`. On a VoLTE earpiece call that still negotiated EVS-SWB (HD+), the listener heard the previously distorted voice clearly. The tester also confirmed that adjusting the in-call volume produced an audible change. [G8441 device test in PR #6](https://github.com/justinlin099/android_device_sony_lilac/pull/6)

## Reference build 1796060223

The 2026-11-30 cluster build updated the Lilac and Yoshino checkouts and reused the existing output directory. To reproduce that earlier build, use its recipe in a separate clean Android source directory. Set `recipe` to the `build-g8441` directory at that revision, run its sync step and then use the command below. [Recipe for 1796060223 at `8db366a`](https://github.com/drstoehr/android_device_sony_lilac/tree/8db366a300d16361df2f9a582d740dbd17b189a5/build-g8441)

```sh
BUILD_NUMBER=1796060223 JOBS=8 GOMAXPROCS=8 SOONG_GO_MEMORY_LIMIT_GIB=36 bash "$recipe/build.sh"
```

The tested OTA was `lineage-24.0-20261130-UNOFFICIAL-GMS-KSU-lilac.zip`, SHA-256 `3be06b768061a5d537b1c5b0e0a0dc6575fd2baaff073a7748717b685dd0f9e3`. A physical G8441 accepted the update over ADB sideload and booted with its existing user profile and apps. Android Settings displayed LineageOS `24.0-20261130`, kernel `4.4.302` and build number `CP2A.260605.016`. The launcher, Settings and Play Store opened, and the KernelSU-Next manager started a shell with UID and GID `0` while SELinux was enforcing.
