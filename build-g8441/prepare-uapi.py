"""Export the Sony 4.4 kernel's actual UAPI and declare every header to Soong."""

import filecmp
import io
import json
import os
import re
import subprocess
import tarfile
import tempfile
from pathlib import Path


def prepare():
    root = Path.cwd()
    module = root / "vendor/lineage/build/soong"
    archive = module / "lilac-kernel-uapi.tar"
    tools = root.parent / "toolchains"
    compiler = tools / "clang/clang-r536225/bin/clang"
    with tempfile.TemporaryDirectory(dir=module, prefix=".lilac-uapi-") as directory:
        scratch = Path(directory)
        subprocess.run([
            root / "prebuilts/build-tools/linux-x86/bin/make", "-s", f"-j{os.environ.get('JOBS', '6')}",
            "-C", "kernel/sony/msm8998", f"O={scratch}", "ARCH=arm64",
            f"HOSTCC={compiler}", f"CC={compiler}", "CLANG_TRIPLE=aarch64-linux-gnu-",
            f"CROSS_COMPILE={tools}/arm64/bin/aarch64-linux-android-",
            f"CROSS_COMPILE_ARM32={tools}/arm/bin/arm-linux-androidkernel-",
            "headers_install",
        ], check=True)
        subprocess.run(["vendor/lineage/tools/clean_headers.sh", scratch], check=True)
        includes = scratch / "usr/include"
        paths = sorted(
            file.relative_to(scratch).as_posix()
            for file in includes.rglob("*")
            if file.is_file() and not any(part.startswith(".") for part in file.relative_to(includes).parts)
        )
        for required in ("linux/msm_mdp.h", "media/msm_vidc.h", "asm/signal.h", "linux/eventpoll.h"):
            if f"usr/include/{required}" not in paths:
                raise RuntimeError(f"Missing exported kernel header {required}")

        candidate = scratch / archive.name
        with tarfile.open(candidate, "w") as tar:
            for path in paths:
                contents = (scratch / path).read_bytes()
                item = tarfile.TarInfo(path)
                item.mode = 0o644
                item.size = len(contents)
                tar.addfile(item, io.BytesIO(contents))
        if not archive.exists() or not filecmp.cmp(candidate, archive, shallow=False):
            candidate.replace(archive)

    spec = module / "Android.bp"
    declaration = (
        'genrule {\n    name: "generated_kernel_includes",\n'
        f'    srcs: ["{archive.name}"],\n'
        '    cmd: "tar -xf $(in) -C $(genDir) && touch $(genDir)/.dummy_dep",\n'
        '    export_include_dirs: ["usr/include"],\n'
        '    out: [\n' + ''.join(f"        {json.dumps(path)},\n" for path in [".dummy_dep", *paths]) +
        '    ],\n}\n'
    )
    old = spec.read_text()
    updated, count = re.subn(
        r'^(?:lineage_generator|genrule) \{\n    name: "generated_kernel_includes",\n.*?^\}\n',
        lambda _: declaration, old, flags=re.MULTILINE | re.DOTALL,
    )
    if count != 1:
        raise RuntimeError("Expected exactly one generated_kernel_includes declaration")
    if old != updated:
        temporary = spec.with_suffix(".bp.new")
        temporary.write_text(updated)
        temporary.replace(spec)
    print(f"Exported {len(paths)} Sony arm64 UAPI files for Soong", flush=True)


if __name__ == "__main__":
    prepare()
