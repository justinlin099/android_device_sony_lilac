"""Check the system and kernel actually shipped in a full G8441 block OTA."""

import argparse
import hashlib
import shutil
import struct
import subprocess
import tempfile
import zipfile
import zlib
from pathlib import Path


def restore_system(transfer_list, data, image):
    lines = transfer_list.splitlines()
    if lines[0] != "4":
        raise ValueError("Expected a version 4 Android transfer list")
    block_size = 4096
    zeroes = bytes(1024 * 1024)
    image_end = 0
    for line in lines[4:]:
        operation, block_ranges = line.split()
        if operation not in {"new", "zero", "erase"}:
            raise ValueError(f"Expected a full OTA, found {operation}")
        count, *bounds = map(int, block_ranges.split(","))
        if count != len(bounds) or count % 2:
            raise ValueError(f"Invalid block ranges in {line}")
        for start, end in zip(bounds[::2], bounds[1::2]):
            if not 0 <= start < end:
                raise ValueError(f"Invalid block interval {start}..{end}")
            image_end = max(image_end, end * block_size)
            image.seek(start * block_size)
            remaining = (end - start) * block_size
            while remaining:
                size = min(remaining, len(zeroes))
                chunk = data.read(size) if operation == "new" else zeroes[:size]
                if not chunk:
                    raise ValueError("Truncated system data")
                image.write(chunk)
                remaining -= len(chunk)
    if data.read(1):
        raise ValueError("System data extends beyond the transfer list")
    image.truncate(image_end)


def verify_ksu_kernel(boot):
    if boot[:8] != b"ANDROID!":
        raise ValueError("Expected a legacy Android boot image")
    kernel_size = struct.unpack_from("<I", boot, 8)[0]
    page_size = struct.unpack_from("<I", boot, 36)[0]
    kernel = zlib.decompress(boot[page_size:page_size + kernel_size], wbits=31)
    start = kernel.index(b"IKCFG_ST\x1f\x8b\x08") + len(b"IKCFG_ST")
    config = zlib.decompress(kernel[start:], wbits=31).splitlines()
    for flag in (b"CONFIG_KSU=y", b"CONFIG_SECURITY_SELINUX=y", b"CONFIG_KEYS=y",
                 b"CONFIG_EXT4_FS_ICE_ENCRYPTION=y", b"CONFIG_ION_IMPORT_DEVICE=y"):
        if flag not in config:
            raise ValueError(f"Missing {flag!r} in the packaged kernel")
        print(f"boot.img | kernel | {flag.decode()}")


def extract_image_file(system, path, destination):
    subprocess.run(["debugfs", "-R", f'dump "{path}" "{destination}"', system],
                   capture_output=True, check=True)
    if not destination.is_file() or not destination.stat().st_size:
        raise ValueError(f"Missing file {path}")
    return destination


def verify_legacy_vold(system, system_root, scratch, expected_hash):
    vold = extract_image_file(system, f"{system_root}/bin/vold", scratch / "vold")
    with vold.open("rb") as stream:
        actual = hashlib.file_digest(stream, "sha256").hexdigest()
    if actual != expected_hash:
        raise ValueError(f"Packaged vold differs from the rebuilt binary: {actual}")
    dependencies = subprocess.check_output(["readelf", "-dW", vold], text=True)
    if "[libkeyutils.so]" not in dependencies:
        raise ValueError("vold has no dependency on libkeyutils.so")
    library = extract_image_file(system, f"{system_root}/lib64/libkeyutils.so", scratch / "libkeyutils.so")
    expected = {"add_key", "keyctl_search", "keyctl_unlink"}
    for binary, imports in [(vold, True), (library, False)]:
        table = subprocess.check_output(["readelf", "--dyn-syms", "-W", binary], text=True)
        symbols = set()
        for row in table.splitlines():
            parts = row.split()
            if len(parts) >= 8 and parts[3] == "FUNC" and (parts[6] == "UND") == imports:
                symbols.add(parts[7].split("@")[0])
        if missing := expected - symbols:
            raise ValueError(f"{binary.name} is missing symbols: {', '.join(sorted(missing))}")
    print(f"system.img | vold | SHA-256 {actual} | libkeyutils.so | {', '.join(sorted(expected))}")


def verify_system_apps(system, system_root, scratch, tools):
    def extract(path):
        return extract_image_file(system, f"{system_root}/{path}", scratch / Path(path).name)

    def check_apk(path, package_id):
        actual = subprocess.check_output([tools / "aapt2", "dump", "packagename", path], text=True).strip()
        if actual != package_id:
            raise ValueError(f"Expected {package_id} in {path.name}, found {actual}")
        print(f"system.img | {path.name} | {actual}")

    webview = extract("product/app/webview/webview.apk")
    badging = subprocess.check_output([tools / "aapt2", "dump", "badging", webview], text=True)
    package_info = next(line for line in badging.splitlines() if line.startswith("package: "))
    print(f"system.img | {webview.name} | {package_info}")
    check_apk(extract("product/priv-app/Phonesky/Phonesky.apk"), "com.android.vending")
    check_apk(extract("system_ext/priv-app/SetupWizard/SetupWizard.apk"), "com.google.android.setupwizard")
    check_apk(extract("system_ext/priv-app/GoogleServicesFramework/GoogleServicesFramework.apk"),
              "com.google.android.gsf")
    # Byte hashes of the files extracted from the pinned MindTheGapps APEX.
    upstream_files = {
        "product/priv-app/LilacGooglePlayServices/PrebuiltGmsCoreVic.apk":
            "35f23040de6362a77103edb4b23825cfed7310ab6efe4d59310f817d79e6c1c2",
        "product/etc/permissions/privapp_allowlist_com.google.android.gmssystem.xml":
            "2bca05d3f803a362ebf95354e299654bb25ea65c4083fa516b6dd95b26b56a7f",
        "product/etc/sysconfig/preinstalled_packages_com.google.android.gmssystem.xml":
            "f1fcd4d27845c367743ece1c5ba2252158c7c1e0a9657c78037e926c0d6113c3",
    }
    for path, expected in upstream_files.items():
        local = extract(path)
        with local.open("rb") as stream:
            if hashlib.file_digest(stream, "sha256").hexdigest() != expected:
                raise ValueError(f"{path} differs from the pinned MindTheGapps file")
        if path.endswith(".apk"):
            check_apk(local, "com.google.android.gms")
        print(f"system.img | {path} | SHA-256 {expected}")
    apex_path = f"{system_root}/product/apex/com.google.android.gmssystem.prodvic.apex"
    status = subprocess.run(["debugfs", "-R", f"stat {apex_path}", system],
                            capture_output=True, check=True, text=True)
    if "Inode:" in status.stdout or "File not found" not in status.stderr:
        raise ValueError(f"Expected the incompatible EROFS APEX to be absent at {apex_path}")


def verify(package, gms_ksu_tools, expected_vold_sha256, expected_bpf_init):
    with tempfile.TemporaryDirectory() as directory, zipfile.ZipFile(package) as ota:
        scratch = Path(directory)
        metadata = dict(line.split("=", 1) for line in ota.read("META-INF/com/android/metadata").decode().splitlines())
        for field, expected in (("pre-device", "lilac"), ("ota-type", "BLOCK"), ("post-sdk-level", "37")):
            if metadata.get(field) != expected:
                raise ValueError(f"Unexpected OTA target: {field}={metadata.get(field)}")
        print("G8441 block OTA, Android SDK 37, build", metadata["post-build-incremental"])
        transfer_list = ota.read("system.transfer.list").decode("ascii")
        system = scratch / "system.img"
        with system.open("wb") as image:
            if "system.new.dat.br" in ota.namelist():
                compressed = scratch / "system.new.dat.br"
                with ota.open(compressed.name) as source, compressed.open("wb") as target:
                    shutil.copyfileobj(source, target, length=1024 * 1024)
                brotli = shutil.which("brotli") or gms_ksu_tools / "brotli"
                with subprocess.Popen([brotli, "-dc", compressed], stdout=subprocess.PIPE) as decoder:
                    try:
                        restore_system(transfer_list, decoder.stdout, image)
                    finally:
                        decoder.stdout.close()
                    if decoder.wait():
                        raise ValueError("Brotli decompression failed")
            else:
                with ota.open("system.new.dat") as data:
                    restore_system(transfer_list, data, image)
        for path in ["/system/build.prop", "/build.prop", "/system/etc/build.prop", "/etc/build.prop"]:
            result = subprocess.run(["debugfs", "-R", f"cat {path}", system], capture_output=True)
            values = [line for line in result.stdout.splitlines() if line.startswith(b"ro.build.type=")]
            if values:
                if values != [b"ro.build.type=user"]:
                    raise ValueError(f"Unexpected build type in {path}: {values!r}")
                print(f"{Path(package).name} | system.img | {path} | ro.build.type=user")
                for key in (b"ro.build.flavor", b"ro.debuggable", b"ro.build.tags",
                            b"ro.build.version.release", b"ro.build.version.sdk", b"ro.build.version.security_patch"):
                    for line in result.stdout.splitlines():
                        if line.startswith(key + b"="):
                            print(line.decode("ascii"))
                system_root = "/system" if path.startswith("/system/") else ""
                rule = extract_image_file(system, f"{system_root}/product/etc/init/init.lilac-bpf-compat.rc",
                                          scratch / "init.lilac-bpf-compat.rc").read_bytes()
                if rule != expected_bpf_init.read_bytes():
                    raise ValueError("The OTA contains an unexpected G8441 BPF init rule")
                print(f"system.img | init.lilac-bpf-compat.rc | SHA-256 {hashlib.sha256(rule).hexdigest()}")
                verify_legacy_vold(system, system_root, scratch, expected_vold_sha256)
                if b"ro.debuggable=0" not in result.stdout.splitlines():
                    raise ValueError("Expected ro.debuggable=0 in the packaged system")
                verify_ksu_kernel(ota.read("boot.img"))
                verify_system_apps(system, system_root, scratch, gms_ksu_tools)
                return
        raise ValueError("ro.build.type was absent from the system build properties")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("package", type=Path)
    parser.add_argument("--gms-ksu-tools", type=Path, required=True,
                        help="Verify GApps and the boot kernel with binaries from Android's host bin directory.")
    parser.add_argument("--expected-vold-sha256", required=True, help="Verify the rebuilt vold and the legacy fscrypt keyring symbols.")
    parser.add_argument("--expected-bpf-init", type=Path, required=True, help="Compare the G8441 network init rule with the shipped OTA.")
    args = parser.parse_args()
    verify(args.package, args.gms_ksu_tools, args.expected_vold_sha256, args.expected_bpf_init)
