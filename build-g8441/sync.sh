#!/usr/bin/env bash
set -euo pipefail
recipe=$(cd "$(dirname "$0")" && pwd -P)
manifest="$recipe/manifest.xml"
if [[ ! -d .repo ]]; then
    if [[ -n "$(find . -mindepth 1 -maxdepth 1 -print -quit)" ]]; then
        echo "Run sync.sh in an empty Android source directory." >&2
        exit 1
    fi
    repo init --standalone-manifest -u "file://$manifest" --depth=1 --git-lfs --no-clone-bundle
else
    cmp "$manifest" .repo/manifests/default.xml
fi
repo sync -c --no-tags --no-clone-bundle --optimized-fetch --retry-fetches=3 -j"${SYNC_JOBS:-6}"
git -C kernel/sony/msm8998 submodule update --init --depth=1 -- KernelSU-Next
test "$(git -C kernel/sony/msm8998/KernelSU-Next rev-parse HEAD)" = 465490a26667ba4cf00b3be975a7e28e53978829
actual=$(mktemp)
trap 'rm -f "$actual"' EXIT
repo manifest -r -o "$actual"
python3 - "$manifest" "$actual" <<'PY'
import sys
from xml.etree import ElementTree


def revisions(path):
    return {p.get("path", p.attrib["name"]): (p.attrib["name"], p.attrib["revision"])
            for p in ElementTree.parse(path).iter("project")}


expected, actual = map(revisions, sys.argv[1:])
differences = sorted(p for p in expected.keys() | actual.keys() if expected.get(p) != actual.get(p))
if differences:
    sys.exit("Unexpected source revisions: " + ", ".join(differences))
print(f"Verified {len(expected)} pinned project revisions.")
PY
repo forall -j"${SYNC_JOBS:-6}" -c 'git diff --quiet --ignore-submodules=untracked && git diff --cached --quiet || { echo "Modified tracked files in $REPO_PATH" >&2; exit 1; }'
