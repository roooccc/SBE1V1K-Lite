#!/bin/bash
# Assemble and verify release artifacts for one built version.
# Output: bin/release/<version>/
#   sbe1v1k-<v>-sysupgrade.bin   standard OpenWrt sysupgrade tar (CONTROL + kernel FIT + squashfs root) + metadata; mainline layout
#   sbe1v1k-<v>-mainline-raw.bin FIT at 0 + squashfs at 7 MiB (YYH http-uboot raw recovery image)
#   sbe1v1k-<v>-fit-uImage.itb, sbe1v1k-<v>-root.squashfs, sbe1v1k-<v>-fdt1.dtb, sbe1v1k-<v>-initramfs.itb
#   manifest/{packages.txt,config,seed,pins/*,source.txt}, SHA256SUMS, verify.txt
set -euo pipefail
cd "$(dirname "$0")/.."
V=$1
# Locate host dumpimage built under build_dir for FIT verification
UBOOT_TOOLS=$(ls -d build_dir/host/u-boot-*/tools 2>/dev/null | head -n 1 || true)
if [ -n "$UBOOT_TOOLS" ] && [ -x "$UBOOT_TOOLS/dumpimage" ]; then
	PATH="$PWD/$UBOOT_TOOLS:$PATH"
	export PATH
fi
IMG=bin/targets/ipq95xx/generic
OUT=bin/release/$V
rm -rf "$OUT"; mkdir -p "$OUT/manifest"
CODE=$(sed -n 's/^CONFIG_VERSION_CODE="\([^"]*\)"$/\1/p' .config | head -n1)
[ -n "$CODE" ] || CODE=$(git rev-parse --short=9 HEAD)
PAT="*-$V-$CODE-*-sbe1v1k_lite"
SU=$(find "$IMG" -maxdepth 1 -name "$PAT-squashfs-sysupgrade.bin" ! -name "*-dev-*" | head -1)
FIT=$(find "$IMG" -maxdepth 1 -name "$PAT-fit-uImage.itb" ! -name "*-dev-*" | head -1)
MAN=$(find "$IMG" -maxdepth 1 -name "$PAT.manifest" ! -name "*-dev-*" | head -1)
[ -n "$SU" ] && [ -n "$FIT" ] || { echo "mkrelease: no $V image in $IMG" >&2; exit 1; }
B=sbe1v1k-$V
MiB=1048576
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
fails=0
chk() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }

{
# ---- standard OpenWrt sysupgrade tar + mainline layout ----------------------
tar xOf "$SU" sysupgrade-askey_sbe1v1k/CONTROL > "$W/control" 2>/dev/null
chk "R1 CONTROL BOARD=askey_sbe1v1k + SBE1V1K_LAYOUT=mainline" 'grep -qx "BOARD=askey_sbe1v1k" "$W/control" && grep -qx "SBE1V1K_LAYOUT=mainline" "$W/control"'
tar xOf "$SU" sysupgrade-askey_sbe1v1k/kernel > "$W/kernel.itb" 2>/dev/null
tar xOf "$SU" sysupgrade-askey_sbe1v1k/root > "$W/root.squashfs" 2>/dev/null
ks=$(stat -c %s "$W/kernel.itb"); rs=$(stat -c %s "$W/root.squashfs")
chk "R2 kernel FIT <= 7 MiB ($ks)"      '[ "$ks" -le $((7*MiB)) ] && [ "$(head -c4 "$W/kernel.itb" | xxd -p)" = d00dfeed ]'
chk "R3 root squashfs <= 122 MiB ($rs)" '[ "$rs" -le $((122*MiB)) ] && [ "$(head -c4 "$W/root.squashfs")" = hsqs ]'
read -r used ver < <(python3 -c "import struct,sys;d=open(sys.argv[1],'rb').read(96);print(struct.unpack_from('<Q',d,40)[0],struct.unpack_from('<H',d,28)[0])" "$W/root.squashfs")
chk "R4 squashfs v4 bytes_used<=root member" '[ "$ver" = 4 ] && [ $used -le $rs ]'
fs=$(stat -c %s "$FIT")
chk "R5 kernel member == itb"           'cmp -s "$W/kernel.itb" "$FIT"'
truncate -s "$used" "$W/root.squashfs"
cp "$FIT" "$W/raw.bin"
truncate -s $((7*MiB)) "$W/raw.bin"
cat "$W/root.squashfs" >> "$W/raw.bin"
rw=$(stat -c %s "$W/raw.bin")
chk "R6 mainline raw: FIT@0, hsqs@7MiB, <=129MiB ($rw)" '[ "$(head -c4 "$W/raw.bin" | xxd -p)" = d00dfeed ] && [ "$(dd if="$W/raw.bin" bs=1 skip=$((7*MiB)) count=4 status=none)" = hsqs ] && [ "$rw" -le $((129*MiB)) ]'
# in-OS sysupgrade matches the metadata supported_devices list against board_name
staging_dir/host/bin/fwtool -i "$W/meta.json" "$SU" 2> /dev/null
chk "M1 metadata supports askey,sbe1v1k" 'grep -q "\"askey,sbe1v1k\"" "$W/meta.json"'
chk "M2 metadata version = $V"         'grep -q "\"version\": \"$V\"" "$W/meta.json"'

# ---- FIT shape --------------------------------------------------------------
dumpimage -l "$FIT" > "$W/fit.txt"
chk "F1 kernel@1/fdt@1/conf@1"         'grep -q "(kernel@1)" "$W/fit.txt" && grep -q "(fdt@1)" "$W/fit.txt" && grep -q "Default Configuration: .conf@1." "$W/fit.txt"'
chk "F2 lzma + load=entry=0x42000000"  'grep -q "lzma compressed" "$W/fit.txt" && grep -q "Load Address: 0x42000000" "$W/fit.txt" && grep -q "Entry Point:  0x42000000" "$W/fit.txt"'
idx=$(grep -n "(fdt@1)" "$W/fit.txt" | sed -E 's/.*Image ([0-9]+).*/\1/')
dumpimage -T flat_dt -p "$idx" -o "$OUT/$B-fdt1.dtb" "$FIT" > /dev/null
dtc -I dtb -O dts "$OUT/$B-fdt1.dtb" -o "$W/fdt1.dts" 2> /dev/null
chk "D1 compatible askey,sbe1v1k"      'grep -q "compatible = \"askey,sbe1v1k" "$W/fdt1.dts"'
chk "D2 PHY map 0x14/0x15/0x12/0x13/0x1c/0x00" '[ "$(grep -o "phy_address = <0x[0-9a-f]*>" "$W/fdt1.dts" | tr -d "\n")" = "phy_address = <0x14>phy_address = <0x15>phy_address = <0x12>phy_address = <0x13>phy_address = <0x1c>phy_address = <0x00>" ]'
chk "D4 PPE-DS: 3 nodes, 46 EDMA IRQs"  'grep -q "qcom,ppeds-num = <0x03>" "$W/fdt1.dts" && [ "$(awk "/edma@3ab00000/,/};/" "$W/fdt1.dts" | grep -o "0x00 0x[0-9a-f]* 0x04" | wc -l)" = 46 ]'
chk "D6 WAN port on GMAC (QGMAC_PORT)" 'grep -q "port_mac_sel = \"QGMAC_PORT\"" "$W/fdt1.dts"'
chk "D5 status LED on pwm-leds"        'grep -q "compatible = \"pwm-leds\"" "$W/fdt1.dts"'
chk "D3 no reset-gpios on 10G PHY"     '! awk "/ethernet-phy@0 \{/,/\};/" "$W/fdt1.dts" | grep -q reset-gpios'

# ---- rootfs content ---------------------------------------------------------
unsquashfs -q -no-exit-code -d "$W/r" "$W/root.squashfs" > /dev/null
R=$W/r
chk "C1 release string = $V"           'grep -q "^DISTRIB_RELEASE=.$V.$" "$R/etc/openwrt_release"'
chk "C2 no syslog-ng (logd only)"      '[ ! -e "$R/usr/sbin/syslog-ng" ] && [ -x "$R/sbin/logd" ]'
chk "C3 bluetooth LE stack present (CPC + BlueZ daemon + LuCI)" '[ -x "$R/usr/bin/cpcd" ] && [ -x "$R/usr/bin/cpc_hci_bridge" ] && [ -x "$R/usr/bin/btattach" ] && [ -x "$R/usr/bin/hciconfig" ] && [ -x "$R/usr/bin/bluetoothd" ] && [ -x "$R/usr/bin/bluetoothctl" ] && [ -x "$R/usr/bin/dbus-daemon" ] && [ -x "$R/etc/init.d/sbe-bt" ] && [ -x "$R/etc/init.d/bluetoothd" ] && [ -x "$R/etc/init.d/dbus" ] && [ -L "$R/etc/rc.d/S96sbe-bt" ] && [ -x "$R/usr/sbin/sbe-bt-stack" ] && [ -x "$R/usr/sbin/sbe-bt-pair" ] && [ -x "$R/usr/sbin/sbe-bt-flash" ] && [ -x "$R/usr/sbin/sbe-bt-handshake" ] && [ -x "$R/usr/bin/sx" ] && [ ! -e "$R/usr/sbin/xmodem_send" ] && [ -s "$R/usr/share/sbe-bt/sbe1v1k-rcp.gbl" ] && [ -x "$R/etc/uci-defaults/99-sbe-bt" ] && [ -f "$R/etc/config/sbe_bt" ] && grep -q "option enabled .0." "$R/etc/config/sbe_bt" && grep -q "binding_key_file: /etc/cpcd-binding.key" "$R/etc/cpcd.conf" && grep -q "uart_device_file: /dev/ttyMSM2" "$R/etc/cpcd.conf" && [ -f "$R/lib/modules/6.6.116/bluetooth.ko" ] && [ -f "$R/lib/modules/6.6.116/hci_uart.ko" ] && [ -f "$R/www/luci-static/resources/view/sbetoolbox/bluetooth.js" ] && grep -q "admin/network/bluetooth" "$R/usr/share/luci/menu.d/luci-app-sbe-toolbox.json" && grep -q "bt_set_enabled" "$R/usr/libexec/rpcd/sbe-toolbox" && grep -q "bt_status" "$R/usr/share/rpcd/acl.d/luci-app-sbe-toolbox.json"'
chk "C4 sbe1v1k-lite-defaults present"    '[ -x "$R/usr/sbin/factory-wireless-layout" ]'
chk "C6 port LEDs + offload hotplug" '[ -x "$R/etc/init.d/sbe-port-leds" ] && [ -x "$R/etc/hotplug.d/iface/30-sbe-offload" ]'
chk "C7 offline core feed (signed index + clean pruned payloads)" '[ -f "$R/usr/lib/sbe-core-feed/Packages.sig" ] && grep -q "^Package: block-mount$" "$R/usr/lib/sbe-core-feed/Packages" && ! ls "$R"/usr/lib/sbe-core-feed/block-mount_*.ipk > /dev/null 2>&1 && ls "$R"/usr/lib/sbe-core-feed/libstdcpp6_*.ipk > /dev/null 2>&1 && ls "$R"/usr/lib/sbe-core-feed/kmod-libphy_*.ipk > /dev/null 2>&1 && [ "$(ls "$R"/usr/lib/sbe-core-feed/*.ipk | wc -l)" -le 20 ] && ! ls "$R"/usr/lib/sbe-core-feed/kmod-usb-*.ipk > /dev/null 2>&1 && ! ls "$R"/usr/lib/sbe-core-feed/kmod-fs-btrfs_*.ipk > /dev/null 2>&1 && ! ls "$R"/usr/lib/sbe-core-feed/kmod-qca-nss-macsec_*.ipk > /dev/null 2>&1'
chk "C8 opkg reads the offline feed" 'grep -q "^src/gz sbe_core file:///usr/lib/sbe-core-feed$" "$R/etc/uci-defaults/96-sbe-environment"'
chk "C9 offline feed reaches upgraded units" '[ -x "$R/etc/uci-defaults/97-sbe-core-feed" ]'
chk "C10 WAN TX watchdog configured and enabled at boot" '[ -x "$R/usr/sbin/sbe-wan-txwatch" ] && [ -x "$R/etc/init.d/sbe-wan-txwatch" ] && grep -q "option enabled .1.$" "$R/etc/config/sbe-wan-txwatch" && [ -L "$R/etc/rc.d/S99sbe-wan-txwatch" ]'
chk "C11 WAN gets no TSO/GSO/SG (dynamic WAN, nss-dp TX wedge)" '[ -x "$R/etc/init.d/sbe-10g-offload" ] && grep -q "sbe_wan_device" "$R/etc/init.d/sbe-10g-offload" && grep -q "sbe-common.sh" "$R/etc/init.d/sbe-10g-offload" && grep -q "network.wan.device" "$R/lib/functions/sbe-common.sh" && grep -q "ethtool -K \"\$wan\" gro on tso off gso off sg off" "$R/etc/init.d/sbe-10g-offload" && ! grep -q "ethtool -K eth1" "$R/etc/init.d/sbe-10g-offload" && grep -q wan_check_at "$R/usr/sbin/sbe-wan-txwatch"'
chk "C12 native Bootstrap theme present" 'grep -q "mediaurlbase=.*luci-static/bootstrap" "$R/etc/uci-defaults/98-sbe-bootstrap-theme" && [ ! -e "$R/www/luci-static/argon" ]'
chk "C13 2.4G IoT-compatible defaults + no hidden OWE companion" 'grep -q "radio0_band0.htmode=.HE20" "$R/usr/sbin/factory-wireless-layout" && grep -q "default_radio0_band0.disassoc_low_ack=.0" "$R/usr/sbin/factory-wireless-layout" && ! grep -q "owe_pair" "$R/usr/sbin/factory-wireless-layout" && [ -x "$R/etc/init.d/sbe-wifi-guard" ] && [ -x "$R/etc/uci-defaults/98-sbe-wifi-owe-cleanup" ]'
chk "C14 WAN TSO re-applied after WAN ifup (dynamic WAN)" '[ -x "$R/etc/hotplug.d/iface/31-sbe-wan-tso" ] && grep -q "sbe_wan_device" "$R/etc/hotplug.d/iface/31-sbe-wan-tso" && grep -q "sbe-common.sh" "$R/etc/hotplug.d/iface/31-sbe-wan-tso" && grep -q "network.wan.device" "$R/lib/functions/sbe-common.sh" && grep -q "ethtool -K \"\$wan\" tso off gso off sg off" "$R/etc/hotplug.d/iface/31-sbe-wan-tso" && ! grep -q "ethtool -K eth1" "$R/etc/hotplug.d/iface/31-sbe-wan-tso"'
chk "C15 no HAProxy in slim build" '[ ! -e "$R/usr/sbin/haproxy" ] && [ ! -e "$R/etc/uci-defaults/97-sbe-sample-services" ]'
chk "C16 ECM SFE stats sync waits without counting as load" 'grep -q -a "schedule_timeout_idle" "$R/lib/modules/6.6.116/ecm.ko"'
chk "C19 opkg database rebuilt after an upgrade that kept settings" '[ -x "$R/etc/init.d/sbe-opkg-db" ] && grep -q "^START=13$" "$R/etc/init.d/sbe-opkg-db" && [ -L "$R/etc/rc.d/S13sbe-opkg-db" ]'
chk "C20 mainline layout + generic U-Boot (no legacy U-Boot guard)" '[ ! -e "$R/etc/init.d/sbe-uboot-guard" ] && [ ! -L "$R/etc/rc.d/S98sbe-uboot-guard" ] && grep -q "SBE1V1K_LAYOUT=mainline" "$R/lib/upgrade/platform.sh" && grep -q "bs=1M count=7" "$R/lib/upgrade/platform.sh" && grep -q "p27\$/p29" "$R/etc/uci-defaults/99-z-overlay-selfheal"'
chk "C23 Qualcomm firmware notice present" '[ -f "$R/lib/firmware/ath12k/QCN92XX/hw1.0/Notice.txt" ] && [ -f "$R/lib/firmware/ath12k/QCN9274/hw1.0/Notice.txt" ] && grep -q "Qualcomm Atheros" "$R/lib/firmware/ath12k/QCN92XX/hw1.0/Notice.txt"' 
chk "C22 Wi-Fi performance switch present and default off" '[ -x "$R/etc/init.d/sbe-wifi-performance" ] && grep -q "option wifi_performance .0." "$R/etc/config/sbe_tuning" && grep -q "option wifi_2g_he40 .0." "$R/etc/config/sbe_tuning" && [ -f "$R/www/luci-static/resources/view/sbe-hardware/performance.js" ]'
chk "C18 Nikki boot link present (disabled by default); no service-switch/cleanup leftovers; removed VPN/proxy absent" '[ -x "$R/etc/init.d/nikki" ] && [ -L "$R/etc/rc.d/S99nikki" ] && [ -f "$R/etc/config/nikki" ] && grep -qE "option .enabled. .0." "$R/etc/config/nikki" && [ ! -e "$R/etc/init.d/sbe-services" ] && [ ! -L "$R/etc/rc.d/S99sbe-services" ] && [ ! -e "$R/etc/uci-defaults/99-sbe-services" ] && [ ! -e "$R/etc/uci-defaults/99-sbe-legacy-cleanup" ] && ! grep -q "nikki_enabled\|tailscale_enabled\|zerotier_enabled\|openclash_enabled" "$R/etc/config/sbe_tuning" && [ ! -e "$R/etc/init.d/openclash" ] && [ ! -e "$R/etc/init.d/tailscale" ] && [ ! -e "$R/etc/init.d/zerotier" ] && [ ! -e "$R/etc/init.d/ddns" ] && [ ! -L "$R/etc/rc.d/S99haproxy" ]'
chk "C21 slim release excludes PassWall/OpenClash/dockerman/removed tools" '! grep -Eq "^Package: (docker-compose|luci-app-dockerman|luci-app-passwall|luci-app-openclash|sbe1v1k-lite-openclash-core|haproxy|tailscale|zerotier|luci-app-ddns|ddns-scripts|ddns-scripts-services|tcpdump|file|openssl-util|ell|libzstd|libtirpc|gpiod-tools|libgpiod|i2c-tools|libi2c|rng-tools|iputils-tracepath|iputils-tracepath6)$" "$R/usr/lib/opkg/status" && [ ! -e "$R/usr/bin/xray" ] && [ ! -e "$R/usr/bin/sing-box" ] && [ ! -e "$R/usr/sbin/haproxy" ] && [ ! -e "$R/usr/sbin/tailscaled" ] && [ ! -e "$R/usr/bin/zerotier-one" ] && [ ! -e "$R/usr/bin/tcpdump" ] && [ ! -e "$R/usr/bin/file" ] && [ ! -e "$R/usr/bin/openssl" ] && [ ! -d "$R/etc/openclash" ]'
chk "C17 hardware LuCI pages present (services page removed; no LED/fan config)" '[ ! -e "$R/www/luci-static/resources/view/sbe-hardware/services.js" ] && ! grep -q "admin/system/sbe-services" "$R/usr/share/luci/menu.d/luci-app-sbe-hardware.json" && ! grep -q "sbe-services" "$R/usr/share/rpcd/acl.d/luci-app-sbe-hardware.json" && [ -f "$R/www/luci-static/resources/view/sbe-hardware/performance.js" ] && [ ! -e "$R/www/luci-static/resources/view/sbe-hardware/led.js" ] && [ ! -e "$R/www/luci-static/resources/view/sbe-hardware/fan.js" ] && [ ! -e "$R/usr/sbin/sbe-leds" ] && [ ! -e "$R/etc/init.d/sbe-leds" ] && [ ! -e "$R/etc/config/sbe_leds" ] && [ ! -e "$R/usr/sbin/sbe-fan" ] && [ ! -e "$R/etc/config/sbe_fan" ]'
chk "C24 no Scheduled Tasks / Mount Points / LED Configuration pages" '! grep -q "admin/system/crontab" "$R/usr/share/luci/menu.d/luci-mod-system.json" && ! grep -q "admin/system/mounts" "$R/usr/share/luci/menu.d/luci-mod-system.json" && ! grep -q "admin/system/leds" "$R/usr/share/luci/menu.d/luci-mod-system.json" && [ ! -e "$R/www/luci-static/resources/view/system/crontab.js" ] && [ ! -e "$R/www/luci-static/resources/view/system/mounts.js" ] && [ ! -e "$R/www/luci-static/resources/view/system/leds.js" ]'
chk "C25 native homepage replaces QuickStart (homepage modules present, no iStoreOS link)" '[ -f "$R/www/luci-static/resources/view/sbe-hardware/home.js" ] && [ -x "$R/usr/libexec/sbe-home.uc" ] && grep -q "admin/home" "$R/usr/share/luci/menu.d/luci-app-sbe-hardware.json" && grep -q "sbelite.common" "$R/www/luci-static/resources/view/sbe-hardware/home.js" && grep -q "sbelite.css" "$R/www/luci-static/resources/view/sbe-hardware/home.js" && [ -f "$R/www/luci-static/resources/sbelite.css" ] && [ -f "$R/www/luci-static/resources/sbelite/common.js" ] && grep -q "网络接口状态" "$R/www/luci-static/resources/view/sbe-hardware/home.js" && grep -q "内网配置" "$R/www/luci-static/resources/view/sbe-hardware/home.js" && grep -q "DNS配置" "$R/www/luci-static/resources/view/sbe-hardware/home.js" && grep -q "软件源配置" "$R/www/luci-static/resources/view/sbe-hardware/home.js" && ! grep -q "iStoreOS官网" "$R/www/luci-static/resources/view/sbe-hardware/home.js"'
chk "C26 wireless relay page present" '[ -f "$R/www/luci-static/resources/view/sbe-hardware/wireless-relay.js" ] && [ -x "$R/usr/sbin/sbe-wireless-relay" ] && grep -q "admin/network/sbe-wireless-relay" "$R/usr/share/luci/menu.d/luci-app-sbe-hardware.json"'
chk "C27 spectrum open Wi-Fi defaults and LF factory hook" '! file "$R/usr/sbin/factory-wireless-layout" | grep -q CRLF && grep -q "default_radio0_band0.ssid=\"spectrum_2.4G\"" "$R/usr/sbin/factory-wireless-layout" && grep -q "default_radio0_band1.ssid=\"spectrum_5G\"" "$R/usr/sbin/factory-wireless-layout" && grep -q "default_radio0_band2.ssid=\"spectrum_6G\"" "$R/usr/sbin/factory-wireless-layout"'
chk "C28 LuCI-style network wizard present (native backend)" '[ -f "$R/www/luci-static/resources/view/sbe-hardware/network-wizard.js" ] && grep -q "admin/network/sbe-network-wizard" "$R/usr/share/luci/menu.d/luci-app-sbe-hardware.json" && grep -q "sbelite.common" "$R/www/luci-static/resources/view/sbe-hardware/network-wizard.js" && grep -q "confirmNetSoon" "$R/www/luci-static/resources/view/sbe-hardware/network-wizard.js" && grep -q "pppoe-set" "$R/www/luci-static/resources/view/sbe-hardware/network-wizard.js" && grep -q "gateway-set" "$R/www/luci-static/resources/view/sbe-hardware/network-wizard.js"'
chk "C29 QuickStart suite removed from image" '[ ! -e "$R/usr/sbin/quickstart" ] && [ ! -e "$R/usr/sbin/startdhns" ] && [ ! -d "$R/www/luci-static/quickstart" ] && [ ! -e "$R/usr/lib/lua/luci/controller/quickstart.lua" ] && [ ! -e "$R/usr/lib/lua/luci/controller/istore_backend.lua" ] && [ ! -e "$R/etc/init.d/quickstart" ] && [ ! -e "$R/etc/init.d/startdhns" ] && [ ! -e "$R/usr/share/luci/menu.d/luci-app-quickstart.json" ] && [ ! -e "$R/etc/config/quickstart" ] && [ ! -e "$R/usr/share/quickstart" ] && [ ! -e "$R/usr/lib/lua/luci/view/quickstart" ] && ! grep -q "sbe1v1k-lite-quickstart" "$R/usr/lib/opkg/status"'
chk "C35 legacy client manager intentionally removed (Lite slim)" '[ ! -e "$R/usr/libexec/rpcd/luci.clientmanager" ] && [ ! -e "$R/usr/share/luci/menu.d/luci-app-client-manager.json" ] && [ ! -e "$R/usr/share/rpcd/acl.d/luci-app-client-manager.json" ] && [ ! -e "$R/www/luci-static/resources/view/clientmanager/dashboard.js" ]'
chk "C36 SBE toolbox + eMMC/Mesh/roaming pages present" '[ -x "$R/usr/libexec/rpcd/sbe-toolbox" ] && [ -f "$R/usr/share/luci/menu.d/luci-app-sbe-toolbox.json" ] && [ -f "$R/usr/share/rpcd/acl.d/luci-app-sbe-toolbox.json" ] && [ -f "$R/www/luci-static/resources/view/sbetoolbox/emmc.js" ] && [ -f "$R/www/luci-static/resources/view/sbetoolbox/mesh.js" ] && [ -f "$R/www/luci-static/resources/view/sbetoolbox/roaming.js" ] && [ -f "$R/www/luci-static/resources/sbetoolbox/ui.js" ]'
chk "C37 mesh sync helpers + OUI DB + cron present (token auth, toolbox methods)" '[ -x "$R/www/cgi-bin/sbe-mesh-sync" ] && grep -q "X_SBE_TOKEN" "$R/www/cgi-bin/sbe-mesh-sync" && grep -q "sync_token_from_key" "$R/www/cgi-bin/sbe-mesh-sync" && [ -x "$R/usr/share/sbe/enrich_clients.uc" ] && [ -x "$R/usr/share/sbe/sync_leases.uc" ] && [ -s "$R/usr/share/sbe/oui.txt" ] && [ -x "$R/etc/uci-defaults/99-sbe-mesh-sync-cron" ] && grep -q "/etc/config/sbe_devices" "$R/lib/upgrade/keep.d/sbe1v1k-lite-defaults" && grep -q "emmc_status" "$R/usr/libexec/rpcd/sbe-toolbox" && grep -q "confirm_net" "$R/usr/libexec/rpcd/sbe-toolbox"'
chk "C38 client enrichment present in native lanctrl backend + shared lib" '[ -f "$R/usr/share/ucode/sbelite.uc" ] && grep -q "enrich_device_list" "$R/usr/libexec/sbe-lanctrl.uc" && grep -q "mesh_main_devices" "$R/usr/libexec/sbe-lanctrl.uc" && [ -x "$R/usr/share/sbe/enrich_clients.uc" ]'
chk "C39 Network Wireless menu restored" 'grep -q "admin/network/wireless" "$R/usr/share/luci/menu.d/luci-mod-network.json" && grep -q "network/wireless" "$R/usr/share/luci/menu.d/luci-mod-network.json" && ! grep -q "@wifi-device" "$R/usr/share/luci/menu.d/luci-mod-network.json"'
chk "C40 Status Firewall menu removed" '! grep -q "admin/status/nftables" "$R/usr/share/luci/menu.d/luci-mod-status.json" && ! grep -q "admin/status/iptables" "$R/usr/share/luci/menu.d/luci-mod-status.json" && ! grep -q "title.*Firewall" "$R/usr/share/luci/menu.d/luci-mod-status.json"'
chk "C41 Status Routing/Realtime/Channel Analysis menus removed" '! grep -q "admin/status/routes" "$R/usr/share/luci/menu.d/luci-mod-status.json" && ! grep -q "admin/status/realtime" "$R/usr/share/luci/menu.d/luci-mod-status.json" && ! grep -q "admin/status/channel_analysis" "$R/usr/share/luci/menu.d/luci-mod-status.json"'
chk "C42 native lanctrl backend + schedule enforcement present" '[ -x "$R/usr/libexec/sbe-lanctrl.uc" ] && [ -x "$R/usr/sbin/sbe-lanctrl-apply" ] && [ -x "$R/etc/init.d/sbe-lanctrl" ] && [ -L "$R/etc/rc.d/S99sbe-lanctrl" ] && [ -x "$R/etc/uci-defaults/99-sbe-lanctrl-cron" ] && grep -q "/etc/config/sbe_lanctrl" "$R/lib/upgrade/keep.d/sbe1v1k-lite-defaults" && grep -q "sbe-lanctrl.uc" "$R/usr/share/rpcd/acl.d/luci-app-sbe-hardware.json"'
chk "C43 native device UI has DHCP settings, time limit, direct speed limit, no static/details/float gateway" '[ -f "$R/www/luci-static/resources/view/sbe-hardware/device-management.js" ] && grep -q "device-management" "$R/usr/share/luci/menu.d/luci-app-sbe-hardware.json" && grep -q "DHCP 标签" "$R/www/luci-static/resources/view/sbe-hardware/device-management.js" && grep -q "限速设置" "$R/www/luci-static/resources/view/sbe-hardware/device-management.js" && grep -q "time_on" "$R/www/luci-static/resources/view/sbe-hardware/device-management.js" && grep -q "timeEnabled: time_on" "$R/www/luci-static/resources/view/sbe-hardware/device-management.js" && grep -q "speedLimitConfig" "$R/www/luci-static/resources/view/sbe-hardware/device-management.js" && grep -q "dhcpTagsConfig" "$R/www/luci-static/resources/view/sbe-hardware/device-management.js" && ! grep -qiE "staticDeviceConfig|listStaticDevices|浮动网关|floatGateway" "$R/www/luci-static/resources/view/sbe-hardware/device-management.js"'
	chk "C45 performance page is Wi-Fi/CPU only (NAT stays in Turbo ACC)" '[ -f "$R/www/luci-static/resources/view/sbe-hardware/performance.js" ] && ! grep -q "fullcone_nat" "$R/www/luci-static/resources/view/sbe-hardware/performance.js" && ! grep -q "turboacc" "$R/www/luci-static/resources/view/sbe-hardware/performance.js" && grep -q "wifi_performance" "$R/www/luci-static/resources/view/sbe-hardware/performance.js" && grep -q "cpufreq_governor" "$R/www/luci-static/resources/view/sbe-hardware/performance.js" && grep -q "cpufreq_sampling_rate" "$R/www/luci-static/resources/view/sbe-hardware/performance.js" && grep -q "cpufreq_up_threshold" "$R/www/luci-static/resources/view/sbe-hardware/performance.js" && grep -q "mesh_fast_xmit" "$R/www/luci-static/resources/view/sbe-hardware/performance.js" && grep -q "conntrack_max" "$R/www/luci-static/resources/view/sbe-hardware/performance.js" && grep -q "fullcone_nat" "$R/usr/lib/lua/luci/model/cbi/turboacc.lua" && ! grep -q "turboacc" "$R/usr/share/rpcd/acl.d/luci-app-sbe-hardware.json"'
	chk "C46 native package manager route hidden under iStore; iStore header without version + tabs on packages page" '[ -f "$R/www/luci-static/resources/view/package-manager.js" ] && [ -x "$R/usr/libexec/package-manager-call" ] && [ -f "$R/usr/share/luci/menu.d/luci-app-package-manager.json" ] && grep -q "admin/store/packages" "$R/usr/share/luci/menu.d/luci-app-package-manager.json" && ! grep -q "admin/system/package-manager" "$R/usr/share/luci/menu.d/luci-app-package-manager.json" && ! grep -q "\"title\"" "$R/usr/share/luci/menu.d/luci-app-package-manager.json" && [ -f "$R/www/luci-static/istore/index.js" ] && grep -q "sbe-istore-packages-tab" "$R/usr/lib/lua/luci/view/store/main.htm" && grep -q "/packages" "$R/usr/lib/lua/luci/view/store/main.htm" && grep -q "iStore" "$R/www/luci-static/resources/view/package-manager.js" && grep -q "已安装" "$R/www/luci-static/resources/view/package-manager.js" && grep -q "全部软件" "$R/www/luci-static/resources/view/package-manager.js" && grep -q "手动安装" "$R/www/luci-static/resources/view/package-manager.js" && grep -q "维护" "$R/www/luci-static/resources/view/package-manager.js" && grep -q "软件包" "$R/www/luci-static/resources/view/package-manager.js" && ! grep -q "istore.version" "$R/www/luci-static/resources/view/package-manager.js" && ! grep -q "v<%=id.version%>" "$R/usr/lib/lua/luci/view/store/main.htm"'
	chk "C47 Nikki + Mihomo present and replace OpenClash" '[ -x "$R/usr/bin/mihomo" ] && [ -x "$R/usr/bin/yq" ] && [ -f "$R/etc/init.d/nikki" ] && [ -f "$R/etc/config/nikki" ] && [ -f "$R/etc/nikki/ucode/include.uc" ] && [ -f "$R/usr/share/rpcd/ucode/luci.nikki" ] && [ -f "$R/usr/share/luci/menu.d/luci-app-nikki.json" ] && [ -f "$R/www/luci-static/resources/view/nikki/app.js" ] && grep -q "include" "$R/etc/uci-defaults/99_firewall_nikki" && ! grep -q "openclash" "$R/etc/config/sbe_tuning"'
	chk "C48 native package manager uses IPv4 wrappers like iStore" 'grep -q "istore/ipv4-bin" "$R/usr/libexec/package-manager-call" && grep -q "istore.istore.ipv4" "$R/usr/libexec/package-manager-call" && [ -x "$R/usr/libexec/istore/ipv4-bin/wget" ]'
	chk "C49 Nikki geodata mirror defaults + clash.meta UA default" 'grep -q "testingcf.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@725a031cddf169efd8b336cf7e2ade7d58f375d1" "$R/etc/config/nikki" && ! grep -q "meta-rules-dat@release" "$R/etc/config/nikki" && grep -q "geosite_url" "$R/etc/config/nikki" && [ -x "$R/etc/uci-defaults/99-sbe-nikki-geox" ] && grep -Eq "o\.default *= *.clash\.meta." "$R/www/luci-static/resources/view/nikki/profile.js"'
	chk "C50 homepage port config card + backend present" 'grep -q "openPortConfigModal" "$R/www/luci-static/resources/view/sbe-hardware/home.js" && grep -q "portcfg-set" "$R/www/luci-static/resources/sbelite/home-modals.js" && grep -q "portcfg-get" "$R/usr/libexec/sbe-home.uc" && grep -q "portcfg-set" "$R/usr/libexec/sbe-home.uc" && grep -q "sbe-portcfg-table" "$R/www/luci-static/resources/sbelite.css"'
	chk "C51 port config rollback covers txwatch + offload apply" 'grep -q "sbe-wan-txwatch" "$R/usr/share/ucode/sbehome_portcfg.uc" && grep -q "sbe-10g-offload apply" "$R/usr/share/ucode/sbehome_portcfg.uc" && grep -q "extra_cmd" "$R/usr/share/ucode/sbelite_core.uc"'
	chk "C52 target base-files scripts executable" '[ -x "$R/etc/init.d/sbe-10g-offload" ] && [ -x "$R/etc/init.d/sbe-net-tune" ] && [ -x "$R/etc/init.d/sbe-cpufreq" ] && [ -x "$R/etc/hotplug.d/iface/30-sbe-offload" ] && [ -x "$R/usr/sbin/sbe-wifi-watchdog" ]'
	chk "C56 Turbo ACC init script executable" '[ -x "$R/etc/init.d/turboacc" ]'
	chk "C53 security backports (uhttpd/rpcd/mbedtls/openssl/luci-base)" 'grep -q "^Version: 2026.08.24~373145f7-r1$" "$R/usr/lib/opkg/status" && grep -q "^Version: 2025.09.01~bba95191-r2$" "$R/usr/lib/opkg/status" && grep -q "^Version: 3.6.7-r1$" "$R/usr/lib/opkg/status" && grep -q "^Version: 3.5.9-r1$" "$R/usr/lib/opkg/status" && grep -q "urlencode(p)" "$R/usr/share/ucode/luci/dispatcher.uc"'
chk "C44 all UI page/section headings unified as h2" '! grep -rqE "E\(.h[13456].\)" "$R/www/luci-static/resources/view" "$R/www/luci-static/resources/form.js" "$R/www/luci-static/resources/ui.js" && ! grep -rqE "<h[13456][ >]" "$R/www/luci-static/resources/view" "$R/www/luci-static/resources/form.js" "$R/www/luci-static/resources/ui.js" && ! grep -rqE "<h[13456][ >]" "$R/usr/lib/lua/luci/view/cbi" "$R/usr/share/ucode/luci/template" && grep -q "E(.h2.,{},this.title)" "$R/www/luci-static/resources/form.js"'
chk "C30 iStore origin-first and IPv4 default" 'grep -q "Try origin server" "$R/bin/is-opkg" && grep -q "Try mirror server" "$R/bin/is-opkg" && grep -q "^[[:space:]]*option ipv4 .1." "$R/etc/config/istore" && [ -x "$R/etc/uci-defaults/99-sbe-istore-ipv4" ]'
chk "C34 LuCI menu cache invalidates on UCI config changes" 'grep -q "/etc/config/\*" "$R/usr/share/ucode/luci/dispatcher.uc" && grep -q "cachefiles" "$R/usr/share/ucode/luci/dispatcher.uc"'
chk "C33 status wireless cards only (no click-through, no stations table)" 'grep -q "%s Wi-Fi" "$R/www/luci-static/resources/view/status/include/60_wifi.js" && grep -q "2.4G" "$R/www/luci-static/resources/view/status/include/60_wifi.js" && ! grep -q "admin/network/wireless" "$R/www/luci-static/resources/view/status/include/60_wifi.js" && ! grep -q "window.location.href" "$R/www/luci-static/resources/view/status/include/60_wifi.js" && ! grep -q "wifi_assoclist_table" "$R/www/luci-static/resources/view/status/include/60_wifi.js"'
chk "C32 wireless page hides generic driver/standard names" '! grep -q "Generic MAC80211" "$R/www/luci-static/resources/view/network/wireless.js" && ! grep -q "Wireless Controller" "$R/www/luci-static/resources/view/network/wireless.js" && ! grep -q "Generic MAC80211" "$R/www/luci-static/resources/view/status/include/60_wifi.js" && ! grep -q "Wireless Controller" "$R/www/luci-static/resources/view/status/include/60_wifi.js" && grep -q "%s Wi-Fi" "$R/www/luci-static/resources/view/network/wireless.js" && grep -q "%s Wi-Fi" "$R/www/luci-static/resources/view/status/include/60_wifi.js" && grep -q "2.4G" "$R/www/luci-static/resources/view/network/wireless.js" && grep -q "2.4G" "$R/www/luci-static/resources/view/status/include/60_wifi.js"'
chk "C31 IPv6 iptables-nft available" '[ -x "$R/usr/sbin/ip6tables" ] && [ -e "$R/usr/sbin/xtables-nft-multi" ]'
chk "C5 ath12k + QCN9224 firmware"     '[ -f "$R/lib/firmware/ath12k/QCN92XX/hw1.0/amss.bin" ] && [ -f "$R/lib/firmware/ath12k/QCN92XX/hw1.0/board-2.bin" ] && [ -f "$R/lib/modules/6.6.116/ath12k_wifi7.ko" ] && [ ! -e "$R/lib/modules/6.6.116/ath12k_wifi6.ko" ] && [ ! -e "$R/lib/modules/6.6.116/ath12k_wifi8.ko" ] && [ ! -e "$R/lib/modules/6.6.116/sa_test.ko" ]'
chk "C55 smart-home control plane + Docker runtime present, default off, no hub payload in image" '[ -x "$R/usr/bin/dockerd" ] && [ -x "$R/usr/bin/docker" ] && [ -x "$R/usr/bin/containerd" ] && [ -x "$R/usr/sbin/runc" ] && [ -x "$R/usr/sbin/sbe-smarthome-ctl" ] && [ -x "$R/etc/init.d/sbe-smarthome" ] && [ -L "$R/etc/rc.d/S98sbe-smarthome" ] && [ -f "$R/etc/config/sbe_smarthome" ] && grep -q "option enabled .0." "$R/etc/config/sbe_smarthome" && [ -x "$R/www/cgi-bin/sbe-smarthome-upload" ] && [ -f "$R/www/luci-static/resources/view/sbetoolbox/smarthome.js" ] && [ -f "$R/usr/share/sbe-smarthome/sbe_hub/__init__.py" ] && [ -f "$R/usr/share/sbe-smarthome/scripts/sync_proxies.py" ] && [ -f "$R/usr/share/sbe-smarthome/scripts/sync_homekit.py" ] && grep -q "smarthome_status" "$R/usr/libexec/rpcd/sbe-toolbox" && grep -q "smarthome_status" "$R/usr/share/rpcd/acl.d/luci-app-sbe-toolbox.json" && [ ! -e "$R/opt/homeassistant" ] && [ ! -e "$R/srv/sbe-data" ]'
chk "C54 PPE QoS/audit baseline (split modules, 5GHz lock, NAT66)" '[ -x "$R/usr/sbin/sbe-ppe-qos" ] && [ -x "$R/etc/init.d/sbe-qos" ] && [ -f "$R/www/luci-static/resources/view/sbetoolbox/gameqos2.js" ] && [ -f "$R/www/luci-static/resources/sbelite/home-modals.js" ] && [ -f "$R/www/luci-static/resources/sbetoolbox/ui.css" ] && grep -q "admin/network/game-qos" "$R/usr/share/luci/menu.d/luci-app-sbe-toolbox.json" && grep -q "qos_status" "$R/usr/share/rpcd/acl.d/luci-app-sbe-toolbox.json" && grep -q "36-64 149-165" "$R/etc/init.d/sbe-wifi-guard" && grep -q "NAT66" "$R/www/luci-static/resources/view/firewall/zones.js" && grep -q "ppeDsInfo" "$R/www/luci-static/resources/view/status/include/10_system.js" && [ -f "$R/usr/share/ucode/sbelite_core.uc" ] && [ -f "$R/usr/share/ucode/sbehome_net.uc" ] && [ -f "$R/lib/functions/sbe-common.sh" ]'
grep '^Package: ' "$R/usr/lib/opkg/status" | sed 's/^Package: //' | LC_ALL=C sort > "$OUT/manifest/packages.txt"

} 2>&1 | tee "$OUT/verify.txt"
fails=$(grep -c '^FAIL' "$OUT/verify.txt" || true)

cp "$SU" "$OUT/$B-sysupgrade.bin"
cp "$FIT" "$OUT/$B-fit-uImage.itb"
cp "$W/root.squashfs" "$OUT/$B-root.squashfs"
cp "$W/raw.bin" "$OUT/$B-mainline-raw.bin"
INIT=$(find "$IMG" -maxdepth 1 -name "$PAT-initramfs-fit-uImage.itb" ! -name "*-dev-*" | head -1)
[ -z "$INIT" ] || cp "$INIT" "$OUT/$B-initramfs.itb"
cp .config "$OUT/manifest/config"
cp release/config/sbe1v1k.seed "$OUT/manifest/seed"
cp -r release/pins "$OUT/manifest/pins"
cp "$MAN" "$OUT/manifest/opkg.manifest"
{
	echo "version=$V"
	echo "source_commit=$(git rev-parse HEAD)"
	echo "source_tag=$(git describe --tags --exact-match HEAD 2>/dev/null || echo none)"
	echo "qsdk_base=21a8d1339"
	echo "source_date_epoch=${SOURCE_DATE_EPOCH:-unset}"
	for d in feeds/packages feeds/luci feeds/routing feeds/telephony; do echo "feed_${d#feeds/}=$(git -C "$d" rev-parse HEAD)"; done
	echo "toolchain=$(ls -d staging_dir/toolchain-* | sed 's|.*/||')"
	echo "host=$(uname -srm); $(. /etc/os-release; echo "$PRETTY_NAME")"
} > "$OUT/manifest/source.txt"
(cd "$OUT" && find . -type f ! -name SHA256SUMS | LC_ALL=C sort | xargs sha256sum > SHA256SUMS)
if [ -x release/tests/run.sh ]; then
	if ! release/tests/run.sh > "$OUT/tests.txt" 2>&1; then
		cat "$OUT/tests.txt"
		fails=$((fails + 1))
	else
		tail -n 3 "$OUT/tests.txt"
	fi
fi
echo "mkrelease: $V fails=$fails -> $OUT"
[ "$fails" = 0 ]
