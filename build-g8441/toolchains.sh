#!/usr/bin/env bash
set -euo pipefail

tools_dir="$(dirname "$(pwd -P)")/toolchains"
mkdir -p "$tools_dir"
exec 9>"$tools_dir/.lock"
flock 9

checkout() {
    local directory="$1" project="$2" revision="$3" subtree="${4:-}"
    local dest="$tools_dir/$directory"
    local -a filter=()
    if [[ ! -d "$dest/.git" ]]; then
        git init -q "$dest"
        git -C "$dest" remote add origin "https://android.googlesource.com/$project"
    fi
    if [[ -n "$subtree" ]]; then
        filter=(--filter=blob:none)
        git -C "$dest" config remote.origin.promisor true
        git -C "$dest" config remote.origin.partialclonefilter blob:none
        git -C "$dest" sparse-checkout set --cone "$subtree"
    fi
    if [[ "$(git -C "$dest" rev-parse --verify HEAD 2>/dev/null || true)" != "$revision" ]]; then
        for delay in 0 5 20; do
            sleep "$delay"
            if git -C "$dest" fetch --depth=1 --no-tags "${filter[@]}" origin "$revision"; then
                break
            fi
        done
    fi
    git -C "$dest" checkout --quiet --detach "$revision"
    git -C "$dest" diff --quiet HEAD --
    git -C "$dest" rev-parse HEAD
}

# r536225 is still required by the 4.4 device kernel. Android 17 ships newer Clang versions.
checkout clang platform/prebuilts/clang/host/linux-x86 2d4dcbff7cb42f360f368bacf51cfe711fd1cb0f clang-r536225
checkout arm platform/prebuilts/gcc/linux-x86/arm/arm-linux-androideabi-4.9 5a8beef7b1aa2c8ca0dfe4a00358559d12dfa3b6
checkout arm64 platform/prebuilts/gcc/linux-x86/aarch64/aarch64-linux-android-4.9 84fb09fafc92a3d9b4d160f049d46c3c784cc941

"$tools_dir/clang/clang-r536225/bin/clang" --version | head -n 1
"$tools_dir/arm/bin/arm-linux-androidkernel-ld" --version | head -n 1
"$tools_dir/arm64/bin/aarch64-linux-android-elfedit" --version | head -n 1
