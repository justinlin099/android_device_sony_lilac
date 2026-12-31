#!/vendor/bin/sh
#
# Runtime NFC controller selector for unified lilac ROM:
#   - Global G8441:        NXP PN553 (pn553.ko + android.hardware.nfc@1.1-service)
#   - NTT docomo SO-02K:   Sony CXD224x + ROHM BD7602 (sony_carillon_nfc.ko +
#                          android.hardware.nfc@1.1-service.cxd)
#
# Architecture inspired by sunplex07's yoshino NFC variant selector.

TAG="lilac-nfc"
log_i() { /vendor/bin/log -p i -t "$TAG" "$1"; }
log_w() { /vendor/bin/log -p w -t "$TAG" "$1"; }

# Guard: if a driver is already loaded (e.g. re-invoked), report it without
# probing the bus underneath an active driver.
if /vendor/bin/grep -q '^sony_carillon_nfc ' /proc/modules 2>/dev/null; then
    log_i "sony_carillon_nfc already loaded; keeping felica"
    /vendor/bin/setprop vendor.nfc.variant felica
    exit 0
fi
if /vendor/bin/grep -q '^pn553 ' /proc/modules 2>/dev/null; then
    log_i "pn553 already loaded; keeping nxp"
    /vendor/bin/setprop vendor.nfc.variant nxp
    exit 0
fi

override=$(/vendor/bin/getprop persist.sys.nfc_variant)
variant=""

case "$override" in
    nxp|felica)
        variant="$override"
        log_i "using user override: $variant"
        ;;
    *)
        # Auto-detect on BLSP7 (/dev/i2c-7):
        #   0x1e = ROHM BD7602 FeliCa LDO (SO-02K only)
        #   0x29 = Sony CXD224x FeliCa/NFC (SO-02K only)
        if /vendor/bin/i2cget -y 7 0x1e 0x00 >/dev/null 2>&1 || \
           /vendor/bin/i2cget -y 7 0x29 0x00 >/dev/null 2>&1; then
            variant="felica"
            log_i "detected Sony CXD224x/BD7602 FeliCa on i2c-7 (SO-02K)"
        else
            variant="nxp"
            log_i "no FeliCa IC on i2c-7; selecting NXP PN553 (G8441)"
        fi
        ;;
esac

if [ "$variant" = "felica" ]; then
    if ! /vendor/bin/insmod /vendor/lib/modules/sony_carillon_nfc.ko; then
        log_w "insmod sony_carillon_nfc.ko failed"
    fi
else
    if ! /vendor/bin/insmod /vendor/lib/modules/pn553.ko; then
        log_w "insmod pn553.ko failed"
    fi
fi

/vendor/bin/setprop vendor.nfc.variant "$variant"
exit 0
