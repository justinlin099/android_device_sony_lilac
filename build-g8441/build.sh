#!/usr/bin/env bash
set -eo pipefail
recipe=$(cd "$(dirname "$0")" && pwd -P)
device=device/sony/lilac
maintainer_report=$(python3 "$recipe/check-maintainer.py" "$recipe/manifest.xml")
printf '%s\n' "$maintainer_report"
if ! cmp -s "$recipe/manifest.xml" .repo/manifests/default.xml; then
    # A checkout using local manifests can resolve to the same pinned projects.
    python3 - "$recipe/manifest.xml" <<'PY'
from pathlib import Path
import subprocess
import sys
from xml.etree import ElementTree

def projects(xml):
    return sorted((p.get("path", p.attrib["name"]), p.attrib["name"], p.attrib["revision"])
                  for p in ElementTree.fromstring(xml).findall("project"))

resolved = subprocess.check_output([".repo/repo/repo", "manifest", "-r", "-o", "-"])
if projects(resolved) != projects(Path(sys.argv[1]).read_bytes()):
    raise SystemExit("Checkout revisions differ from the pinned G8441 manifest")
PY
fi
test "$(git -C kernel/sony/msm8998/KernelSU-Next rev-parse HEAD)" = 465490a26667ba4cf00b3be975a7e28e53978829

export WITH_GMS=true WITH_KSU=true TARGET_UNOFFICIAL_BUILD_ID=GMS-KSU OUT_DIR=out/user
export JOBS="${JOBS:-6}"
export SOONG_GO_MEMORY_LIMIT_GIB="${SOONG_GO_MEMORY_LIMIT_GIB:-36}"
if [[ ! "$SOONG_GO_MEMORY_LIMIT_GIB" =~ ^[1-9][0-9]{0,3}$ ]]; then
    echo "SOONG_GO_MEMORY_LIMIT_GIB must be a whole number from 1 to 9999." >&2
    exit 1
fi
unset USE_CCACHE CCACHE_EXEC CCACHE_DIR CCACHE_SIZE WITH_MICROG KSU_ENABLED

apply_patch() {
    local project="$1" patch="$2"
    if git -C "$project" apply --reverse --check "$patch" 2>/dev/null; then
        return 0
    fi
    git -C "$project" apply --check "$patch"
    git -C "$project" apply "$patch"
}

# PRs #1 and #3 share an earlier parent. The current device tree supplies the GApps ION policy.
fix_base=f16d43e5c6709c36a7ce0885b2089bde29a65dff
if ! git -C "$device" cat-file -e "$fix_base^{commit}" 2>/dev/null; then
    git -C "$device" fetch --depth=1 --no-tags https://github.com/justinlin099/android_device_sony_lilac.git "$fix_base"
fi
pr_patch=$(mktemp)
trap 'rm -f "$pr_patch"' EXIT
for commit in 6b4a15277025b34735e2e32ca801ff21b3093e01 \
              074c6848d4f5d3bb31136014230d8b2fc10b8667; do
    if ! git -C "$device" cat-file -e "$commit^{commit}" 2>/dev/null; then
        git -C "$device" fetch --depth=1 --no-tags https://github.com/justinlin099/android_device_sony_lilac.git "$commit"
    fi
    test "$(git -C "$device" cat-file -p "$commit" | sed -n 's/^parent //p')" = "$fix_base"
    git -C "$device" diff --binary "$fix_base" "$commit" > "$pr_patch"
    apply_patch "$device" "$pr_patch"
done

apply_patch "$device" "$recipe/device-lilac.patch"
apply_patch "$device" "$recipe/lilac-call-volume-acdb.patch"
apply_patch "$device" "$recipe/lilac-app-selection.patch"
apply_patch packages/apps/Dialer "$recipe/lilac-hide-stock-dialer.patch"
apply_patch frameworks/opt/telephony "$recipe/../patches/telephony/lilac-ims-ringback.patch"
apply_patch device/sony/yoshino-common "$recipe/yoshino-ion.patch"
apply_patch vendor/gapps "$recipe/mindthegapps.patch"
apply_patch system/vold "$recipe/vold-legacy-fscrypt.patch"
apply_patch system/vold "$recipe/vold-optional-metadata.patch"
apply_patch vendor/qcom/opensource/power "$recipe/qti-power.patch"
apply_patch vendor/lineage "$recipe/kernel-out.patch"
apply_patch vendor/lineage "$recipe/settings-version.patch"
apply_patch kernel/sony/msm8998 "$recipe/kernel-localversion.patch"
apply_patch build/soong "$recipe/build-number.patch"
apply_patch build/soong "$recipe/soong-memory.patch"
bash "$recipe/toolchains.sh"
python3 "$recipe/prepare-uapi.py"

set +o pipefail
if ! { source build/envsetup.sh && lunch lineage_lilac cp2a user; }; then
    exit 1
fi
set -o pipefail
test "$TARGET_PRODUCT/$TARGET_RELEASE/$TARGET_BUILD_VARIANT" = lineage_lilac/cp2a/user
m installclean
parameters="$ANDROID_PRODUCT_OUT/g8441-build-parameters.txt"
mkdir -p "$ANDROID_PRODUCT_OUT"
build/soong/soong_ui.bash --dumpvars-mode \
    --vars='WITH_GMS WITH_KSU LINEAGE_VERSION TARGET_PRODUCT TARGET_BUILD_VARIANT TARGET_ARCH TARGET_2ND_ARCH TARGET_BOARD_PLATFORM TARGET_KERNEL_CONFIG TARGET_KERNEL_CLANG_VERSION TARGET_KERNEL_ADDITIONAL_FLAGS PLATFORM_SECURITY_PATCH VENDOR_SECURITY_PATCH' | tee "$parameters"
printf '%s\n' "$maintainer_report" >> "$parameters"
grep -Fxq "WITH_GMS='true'" "$parameters"
grep -Fxq "WITH_KSU='true'" "$parameters"
grep -Eq "^TARGET_KERNEL_ADDITIONAL_FLAGS='.*CROSS_COMPILE_ARM32=.*CONFIG_KSU=y" "$parameters"
version=$(sed -n "s/^LINEAGE_VERSION='\([^']*\)'$/\1/p" "$parameters")
[[ "$version" =~ ^(24\.0-[0-9]{8})(_[0-9]{6})?-UNOFFICIAL-GMS-KSU-lilac$ ]]
settings_version=${BASH_REMATCH[1]}

headers="$OUT_DIR/soong/.intermediates/vendor/lineage/build/soong/generated_kernel_includes/gen"
m -j"$JOBS" "$headers/.dummy_dep" "$OUT_DIR"/target/product/lilac/vendor/{lib,lib64}/libOmx{Venc,Vdec}.so LilacGooglePlayServices
test -s "$headers/usr/include/linux/msm_mdp.h"
test -s "$headers/usr/include/media/msm_vidc.h"
m -j"$JOBS" bacon recoveryimage
product="$ANDROID_PRODUCT_OUT"
installed_apks=$(find "$product/system" -type f -name '*.apk' -printf '%f\n')
excluded_apks='(AlarmClock|Browser2|Contacts|DeskClock|DeskClockWidgetColorFix|Eleven|Etar|Gallery2|Glimpse|GlimpseFrameworksBaseOverlay|Jelly|Messaging|Music|Twelve)\.apk'
if grep -xiE "$excluded_apks" <<< "$installed_apks"; then
    printf '%s\n' 'An excluded stock app is still present in the product.' >&2
    exit 1
fi

aapt2="$OUT_DIR/host/linux-x86/bin/aapt2"
dialer="$product/system/product/priv-app/Dialer/Dialer.apk"
documents="$product/system/priv-app/DocumentsUI/DocumentsUI.apk"
"$aapt2" dump packagename "$dialer" | grep -Fx com.android.dialer
"$aapt2" dump packagename "$documents" | grep -Fx com.android.documentsui
dialer_badging=$("$aapt2" dump badging "$dialer")
if grep -q '^launchable-activity:' <<< "$dialer_badging"; then
    printf '%s\n' 'The platform Dialer still has a launcher activity.' >&2
    exit 1
fi
dialer_manifest=$("$aapt2" dump xmltree --file AndroidManifest.xml "$dialer")
grep -Fq android.intent.action.DIAL <<< "$dialer_manifest"
grep -Fq android.telecom.InCallService <<< "$dialer_manifest"
documents_manifest=$("$aapt2" dump xmltree --file AndroidManifest.xml "$documents")
grep -Fq android.intent.action.OPEN_DOCUMENT <<< "$documents_manifest"
cmp "$device/config/lilac-app-selection.xml" \
    "$product/system/product/etc/sysconfig/lilac-app-selection.xml"

vendor_policy="$product/vendor/etc/selinux/vendor_sepolicy.cil"
grep -Fx '(allow hal_audio_default ion_device_202604 (chr_file (ioctl read open)))' "$vendor_policy"
grep -Fx '(allowx hal_audio_default ion_device_202604 (ioctl chr_file ((range 0x4900 0x4901) 0x4904)))' "$vendor_policy"
for prop in ro.lineage.version ro.lineage.display.version; do
    grep -Fx "$prop=$settings_version" "$product/system/product/etc/build.prop"
done
grep -Fx '4.4.302' "$product/obj/KERNEL_OBJ/include/config/kernel.release"
build_id=$(sed -n 's/^ro.build.id=//p' "$product/system/build.prop")
build_number=$(sed -n 's/^ro.build.version.incremental=//p' "$product/system/build.prop")
display_id=$(sed -n 's/^ro.build.display.id=//p' "$product/system/build.prop")
[[ -n "$build_id" && -n "$build_number" && ( "$display_id" == "$build_id" || "$display_id" == "$build_id.$build_number" ) ]]
images="$product/obj/PACKAGING/target_files_intermediates/${TARGET_PRODUCT}-target_files/IMAGES"
ota="$product/lineage-$version.zip"
unzip -tq "$ota"
for image in boot recovery; do
    test "$(head -c 8 "$images/$image.img")" = 'ANDROID!'
done
unzip -p "$ota" boot.img | cmp - "$images/boot.img"
PATH="$PATH:$(pwd -P)/prebuilts/build-tools/linux-x86/bin" \
    python3 "$recipe/verify-ota.py" "$ota" --gms-ksu-tools "$(pwd -P)/$OUT_DIR/host/linux-x86/bin" \
    --expected-vold-sha256 "$(sha256sum "$product/system/bin/vold" | cut -d' ' -f1)" \
    --expected-bpf-init "$device/config/init.lilac-bpf-compat.rc"
(
    cd "$product"
    sha256sum "lineage-$version.zip" "${images#"$product"/}/boot.img" "${images#"$product"/}/recovery.img" | tee g8441-SHA256SUMS
)
