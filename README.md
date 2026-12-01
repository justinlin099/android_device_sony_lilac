Device configuration for Sony Xperia XZ1 Compact (lilac)
========================================================

Mobile data on the single-SIM G8441 (LineageOS 24.0)
----------------------------------------------------

The G8441 can display an exclamation mark next to the mobile signal even when
mobile internet works. The telephony patch publishes the selected data
subscription when a single active modem uses the legacy `ALLOW_DATA` path.

Apply the patch once per fresh Android source checkout, after syncing and
before building. For the [pinned G8441 recipe](https://github.com/justinlin099/android_device_sony_lilac/pull/4),
run this between `sync.sh` and `build.sh`. Start in the device checkout that
contains the patch and set the Android source path to match your workspace.

```sh
telephony_patch="$(pwd -P)/patches/telephony/0001-single-modem-active-data-sub.patch"
cd ~/g8441-build/src
git -C frameworks/opt/telephony apply --check "$telephony_patch" &&
    git -C frameworks/opt/telephony apply "$telephony_patch"
```

The patch and its `PhoneSwitcherTest` regression case target
`LineageOS/android_frameworks_opt_telephony` at
`3e3411c08a55b32f42dd5d7cbcd10bc33c12f705`.

Description
-----------

This repository is for LineageOS 20.0 on Sony Xperia XZ1 Compact (lilac).

How to build LineageOS
----------------------

* Make a workspace:

        mkdir -p ~/lineageos
        cd ~/lineageos

* Initialize the repo:

        repo init -u git://github.com/LineageOS/android.git -b lineage-20.0

* Create a local manifest:

        vim .repo/local_manifests/roomservice.xml

        <?xml version="1.0" encoding="UTF-8"?>
        <manifest>
            <!-- SONY -->
            <project name="whatawurst/android_kernel_sony_msm8998" path="kernel/sony/msm8998" remote="github" revision="lineage-20" />
            <project name="whatawurst/android_device_sony_yoshino-common" path="device/sony/yoshino-common" remote="github" revision="lineage-20" />
            <project name="whatawurst/android_device_sony_lilac" path="device/sony/lilac" remote="github" revision="lineage-20" />

            <!-- blobs for lilac -->
            <project name="whatawurst/android_vendor_sony_yoshino-common" path="vendor/sony/yoshino-common" remote="github" revision="lineage-20" />
            <project name="whatawurst/android_vendor_sony_lilac" path="vendor/sony/lilac" remote="github" revision="lineage-20" />
        </manifest>

* Sync the repo:

        repo sync

* Setup the environment

        source build/envsetup.sh
        lunch lineage_lilac-userdebug

* Build LineageOS

        make -j8 bacon
