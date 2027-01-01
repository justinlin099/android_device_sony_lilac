// SPDX-License-Identifier: Apache-2.0
#include <android-base/logging.h>
#include <android-base/unique_fd.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>
#include <sys/system_properties.h>
#include <unistd.h>
#include <cstring>
#include <string_view>

namespace {
// On both lilac SKUs the factory regulatory label is LTALabel (UFS sda2).
// ueventd hasn't created /dev/block/bootdevice/by-name yet. Open read-only
// and immediately unlink the private node. Never mount or replay the journal.
bool isDocomo() {
    constexpr char node[] = "/dev/.lilac-label";
    if (mknod(node, S_IFBLK | 0400, makedev(8, 2)) != 0) {
        PLOG(WARNING) << "lilac: cannot create label reader";
        return false;
    }
    android::base::unique_fd fd(open(node, O_RDONLY | O_CLOEXEC | O_NOFOLLOW));
    if (unlink(node)) PLOG(WARNING) << "lilac: cannot remove label reader";
    if (fd.get() < 0) return false;
    unsigned char magic[2];
    if (pread(fd.get(), magic, 2, 1024 + 56) != 2 || magic[0] != 0x53 || magic[1] != 0xef)
        return false;

    // Labels differ in layout. Require the type and model together in the
    // same 4 KiB block. Ambiguous or missing labels retain the build default.
    char block[4096];
    bool jp = false;
    for (off_t off = 0; off < 16 * 1024 * 1024; off += sizeof(block)) {
        if (TEMP_FAILURE_RETRY(pread(fd.get(), block, sizeof(block), off)) != sizeof(block))
            return false;
        std::string_view html(block, sizeof(block));
        if (html.find("PM-1061-BV") != html.npos && html.find("G8441") != html.npos)
            return false;
        if (html.find("PM-1060-BV") != html.npos && html.find("SO-02K") != html.npos)
            jp = true;
    }
    return jp;
}

void publish(const char* key, const char* value) {
    auto* pi = const_cast<prop_info*>(__system_property_find(key));
    if (pi) {
        __system_property_update(pi, value, strlen(value));
    } else {
        __system_property_add(key, strlen(key), value, strlen(value));
    }
}
}  // namespace

void vendor_load_properties() {
    if (access("/system/bin/recovery", F_OK) == 0 || !isDocomo()) return;
    LOG(INFO) << "lilac: SO-02K factory label";
    for (const char* key : {"ro.product.model", "ro.product.system.model",
                            "ro.product.system_ext.model", "ro.product.product.model",
                            "ro.product.vendor.model", "ro.product.odm.model",
                            "ro.product.vendor_dlkm.model", "ro.semc.product.model"}) {
        publish(key, "SO-02K");
    }
    publish("ro.semc.ms_type_id", "PM-1060-BV");
}
