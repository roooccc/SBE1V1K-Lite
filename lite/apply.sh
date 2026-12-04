#!/bin/sh
# SBE1V1K-Lite bootstrap: apply the Lite trim/rebrand on a full upstream clone.
# Usage: sh lite/apply.sh /path/to/upstream-clone
set -eu

TARGET=${1:-.}
LITE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
cd "$TARGET"

[ -f rules.mk ] && [ -d target ] && [ -d package ] || {
	echo "apply.sh: not an OpenWrt/source tree: $TARGET" >&2
	exit 1
}

mv_if() {
	if [ -e "$1" ] && [ ! -e "$2" ]; then
		git mv -- "$1" "$2"
	fi
}

echo "== 1/6 removing unwanted paths =="
for p in \
	docs \
	.github \
	README-EN.md \
	FLASHING-GUIDE.md \
	FLASHING-GUIDE-EN.md \
	llms.txt \
	package/luci-app-filetransfer
do
	git rm -r --ignore-unmatch -- "$p" >/dev/null 2>&1 || true
done

echo "== 2/6 renaming packages =="
mv_if package/orangeyoo-defaults package/sbe1v1k-lite-defaults
mv_if package/orangeyoo-quickstart package/sbe1v1k-lite-quickstart
mv_if package/orangeyoo-openclash-core package/sbe1v1k-lite-openclash-core
mv_if package/firmware/orangeyoo-sbe1v1k-bdf package/firmware/sbe1v1k-lite-bdf
mv_if package/firmware/orangeyoo-sbe1v1k-firmware-qcn9224 package/firmware/sbe1v1k-lite-firmware-qcn9224
mv_if package/sbe1v1k-lite-defaults/files/lib/upgrade/keep.d/orangeyoo-defaults \
      package/sbe1v1k-lite-defaults/files/lib/upgrade/keep.d/sbe1v1k-lite-defaults

echo "== 3/6 rebranding text files (copyright/author lines untouched) =="
python3 - "$PWD" <<'PY'
import os, re, sys

root = sys.argv[1]
roots = [
    "release",
    "package/sbe1v1k-lite-defaults",
    "package/sbe1v1k-lite-quickstart",
    "package/sbe1v1k-lite-openclash-core",
    "package/firmware/sbe1v1k-lite-bdf",
    "package/firmware/sbe1v1k-lite-firmware-qcn9224",
    "package/sbe-pppoe-padt",
    "target/linux/feeds/ipq95xx",
    "target/linux/feeds/files-6.6",
]

# Never rewrite legal attribution lines.
skip_line = re.compile(r"Copyright|Author:|SPDX|License|LICENSE")

# Order matters: full paths and hyphenated package names before generic tokens.
repl = [
    ("package/firmware/orangeyoo-sbe1v1k-firmware-qcn9224", "package/firmware/sbe1v1k-lite-firmware-qcn9224"),
    ("package/firmware/orangeyoo-sbe1v1k-bdf", "package/firmware/sbe1v1k-lite-bdf"),
    ("package/orangeyoo-defaults", "package/sbe1v1k-lite-defaults"),
    ("package/orangeyoo-quickstart", "package/sbe1v1k-lite-quickstart"),
    ("package/orangeyoo-openclash-core", "package/sbe1v1k-lite-openclash-core"),
    ("package/firmware/orangeyoo-", "package/firmware/sbe1v1k-lite-"),
    ("package/orangeyoo-", "package/sbe1v1k-lite-"),
    ("orangeyoo-sbe1v1k-firmware-qcn9224", "sbe1v1k-lite-firmware-qcn9224"),
    ("orangeyoo-sbe1v1k-bdf", "sbe1v1k-lite-bdf"),
    ("orangeyoo-openclash-core", "sbe1v1k-lite-openclash-core"),
    ("orangeyoo-quickstart", "sbe1v1k-lite-quickstart"),
    ("orangeyoo-defaults", "sbe1v1k-lite-defaults"),
    ("istoreos-sbe1v1k-orangeyoo", "istoreos-sbe1v1k-lite"),
    ("iStoreOS-SBE1V1K-Orangeyoo", "iStoreOS-SBE1V1K-Lite"),
    ("DEVICE_VENDOR := Orangeyoo", "DEVICE_VENDOR := SBE1V1K-Lite"),
    ("Orangeyoo 2.0", "SBE1V1K-Lite 2.0"),
    ("Orangeyoo firmware", "SBE1V1K-Lite firmware"),
    ("Orangeyoo SBE1V1K", "SBE1V1K-Lite"),
    ("Orangeyoo community tree", "SBE1V1K-Lite community tree"),
    ("Orangeyoo image", "SBE1V1K-Lite image"),
    ("Orangeyoo 0001 patch", "SBE1V1K-Lite 0001 patch"),
    ("Device/orangeyoo_sbe1v1k", "Device/sbe1v1k_lite"),
    ("DEVICE_orangeyoo_sbe1v1k", "DEVICE_sbe1v1k_lite"),
    ("TARGET_DEVICES += orangeyoo_sbe1v1k", "TARGET_DEVICES += sbe1v1k_lite"),
    ("orangeyoo_sbe1v1k", "sbe1v1k_lite"),
    ("orangeyoo,sbe1v1k", "askey,sbe1v1k"),
    ("Orangeyoo", "SBE1V1K-Lite"),
    ("Wiro iStoreOS", "SBE1V1K-Lite"),
    ("Wiro SBE1V1K", "SBE1V1K-Lite"),
    ("Wiro", "SBE1V1K-Lite"),
    ("wiro", "sbe1v1k-lite"),
]

changed = 0
for r in roots:
    base = os.path.join(root, r)
    if not os.path.isdir(base):
        continue
    for dirpath, _dirs, files in os.walk(base):
        for name in files:
            path = os.path.join(dirpath, name)
            try:
                data = open(path, "rb").read()
            except OSError:
                continue
            if b"\x00" in data:
                continue
            try:
                text = data.decode("utf-8")
            except UnicodeDecodeError:
                continue
            lines = text.split("\n")
            dirty = False
            for i, line in enumerate(lines):
                if skip_line.search(line):
                    continue
                new = line
                for a, b in repl:
                    new = new.replace(a, b)
                # Second pass: lowercase path/package refs (never capital names).
                new = new.replace("orangeyoo", "sbe1v1k-lite")
                if new != line:
                    lines[i] = new
                    dirty = True
            if dirty:
                open(path, "w", encoding="utf-8", newline="\n").write("\n".join(lines))
                changed += 1
print("rebranded files:", changed)
PY

echo "== 4/6 rewriting generic.mk device packages =="
python3 - <<'PY'
import re

path = "target/linux/feeds/ipq95xx/image/generic.mk"
lines = open(path, encoding="utf-8").read().split("\n")
block = [
    "\tDEVICE_PACKAGES := kmod-ath12k sbe1v1k-lite-firmware-qcn9224 \\",
    "\t\tluci-app-store luci-app-openclash luci-app-istorex sbe1v1k-lite-quickstart \\",
    "\t\t-dnsmasq-dhcpv6 dnsmasq-full sbe1v1k-lite-defaults sbe-pppoe-padt \\",
    "\t\tsbe1v1k-lite-bdf kmod-hwmon-pwmfan kmod-qca-nss-ecm-standard \\",
    "\t\t-kmod-qca-nss-eip -kmod-qca-nss-eip-crypto -kmod-qca-nss-eip-ipsec \\",
    "\t\t-mwan3 luci-app-adblock adblock luci-app-package-manager \\",
    "\t\tluci-lib-fs luci-app-passwall chinadns-ng \\",
    "\t\tdns2socks ipt2socks microsocks tcping xray-core sing-box \\",
    "\t\tluci-app-dockerman cgroupfs-mount luci-app-turboacc \\",
    "\t\tyq sbe1v1k-lite-openclash-core -syslog-ng kmod-leds-pwm \\",
    "\t\tblock-mount blkid \\",
    "\t\twget-ssl \\",
    "\t\tkmod-tun tailscale zerotier",
]
out = []
i = 0
while i < len(lines):
    line = lines[i]
    if re.match(r"^\s*SUPPORTED_DEVICES\s*:=", line):
        out.append("\tSUPPORTED_DEVICES := askey,sbe1v1k")
        i += 1
        continue
    if re.match(r"^\s*DEVICE_PACKAGES\s*:=", line):
        out.extend(block)
        while i < len(lines) and lines[i].rstrip().endswith("\\"):
            i += 1
        i += 1
        continue
    out.append(line)
    i += 1
open(path, "w", encoding="utf-8", newline="\n").write("\n".join(out))
PY

echo "== 4b/6 patching boot scripts =="
python3 - <<'PY'
import sys

# turboacc: skip the redundant dnsmasq/firewall restart on boot.
path = "package/luci-app-turboacc/root/etc/init.d/turboacc"
text = open(path, encoding="utf-8").read().replace("\r\n", "\n")
needle = "\nstart(){\n"
if needle not in text:
    sys.exit("turboacc: start() not found")
if "\nboot() {" not in text:
    boot = """
boot() {
\t# At boot dnsmasq and firewall have already started with the committed
\t# UCI. Restarting them here only adds boot time and a short outage.
\trestart_utils="false"
\tstart
}
"""
    text = text.replace(needle, boot + needle, 1)
open(path, "w", encoding="utf-8", newline="\n").write(text)

# factory-wireless-layout: don't wait up to 120 s on every boot.
path = "package/sbe1v1k-lite-defaults/files/usr/sbin/factory-wireless-layout"
text = open(path, encoding="utf-8").read().replace("\r\n", "\n")
base = '[ -n "$BASE" ] || exit 0\n'
if base not in text:
    sys.exit("factory-wireless-layout: BASE check not found")
early = base + """
# Skip the wireless-config wait entirely on normal boots. Both markers are
# created by the one-time migration/factory-layout passes below; if they are
# present there is nothing to do.
DONE=/etc/sbe-factory-wireless-v1
MIG=/etc/sbe-wifi-width-v2
[ -e $DONE ] && [ -e $MIG ] && exit 0
"""
if "DONE=/etc/sbe-factory-wireless-v1\nMIG=" not in text:
    text = text.replace(base, early, 1)
old_comment = "# asynchronously; wait (bounded, ~2 min) for the sections to appear."
new_comment = "# asynchronously; wait only on first boot/migration, bounded to ~10 s."
if old_comment in text:
    text = text.replace(old_comment, new_comment, 1)
elif new_comment not in text:
    sys.exit("factory-wireless-layout: wait comment not found")
old_loop = 'while [ -z "$(uci -q get wireless.default_radio0_band0.ssid)" ] && [ $n -lt 60 ]; do'
new_loop = 'while [ -z "$(uci -q get wireless.default_radio0_band0.ssid)" ] && [ $n -lt 5 ]; do'
if old_loop in text:
    text = text.replace(old_loop, new_loop, 1)
elif new_loop not in text:
    sys.exit("factory-wireless-layout: wait loop not found")
open(path, "w", encoding="utf-8", newline="\n").write(text)
print("boot scripts patched")
PY

echo "== 5/6 release script tweaks =="
sed -i '/CONFIG_REPRODUCIBLE_DEBUG_INFO=/d' release/check-config.sh
sed -i 's/istoreos-sbe1v1k-orangeyoo-/istoreos-sbe1v1k-lite-/g' release/mkrelease.sh

echo "== 6/6 installing Lite seed / docs / pins =="
cp "$LITE/seed" release/config/sbe1v1k.seed
cp "$LITE/README.md" README.md
cp "$LITE/ATTRIBUTION.md" ATTRIBUTION.md
cp "$LITE/dl.sha256" release/pins/dl.sha256
cp "$LITE/binaries.sha256" release/pins/binaries.sha256
cp "$LITE/allow.list" release/scan-rules/allow.list

echo "== done =="
git status --short | head -60
