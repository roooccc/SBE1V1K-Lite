#!/bin/sh
# Static UI/backend contract checks for the custom Lite LuCI pages.
set -u

TOP=$(cd "$(dirname "$0")/../.." && pwd)
VIEWS="$TOP/package/luci-app-sbe-hardware/htdocs/luci-static/resources/view/sbe-hardware"
TBOX="$TOP/package/luci-app-sbe-toolbox/htdocs/luci-static/resources/view/sbetoolbox"
RES="$TOP/package/luci-app-sbe-hardware/htdocs/luci-static/resources"

fails=0
total=0
check() {
	name=$1
	shift
	total=$((total + 1))
	if ! "$@"; then
		fails=$((fails + 1))
		echo "FAIL: $name"
	fi
}
has() { grep -qF -- "$2" "$1"; }
lacks() { ! grep -qF -- "$2" "$1"; }

# Custom views that do not use LuCI form.Map must hide the generic footer.
for f in "$VIEWS/home.js" "$VIEWS/device-management.js" \
         "$TBOX/emmc.js" "$TBOX/mesh.js" "$TBOX/roaming.js" "$TBOX/gameqos2.js" \
         "$TBOX/bluetooth.js"; do
	n=${f#"$TOP"/}
	check "$n hides save footer" has "$f" 'handleSave: null'
	check "$n hides apply footer" has "$f" 'handleSaveApply: null'
	check "$n hides reset footer" has "$f" 'handleReset: null'
done

# Home page split: view keeps layout/polling, modals live in a shared module.
check "home view imports modal module" has "$VIEWS/home.js" "'require sbelite.home-modals as HM'"
check "home modal module exists" test -f "$RES/sbelite/home-modals.js"
check "home view calls modal module" has "$VIEWS/home.js" 'HM.openLanModal'
check "wireless relay hint explains open upstream ext networks" has "$VIEWS/wireless-relay.js" '2.4G/5G 扩展网络保持开放'
check "wireless relay hint requires 6GHz SAE key" has "$VIEWS/wireless-relay.js" '6GHz 扩展网络使用 WPA3-SAE'
check "wireless relay hint requires at least 8 chars" has "$VIEWS/wireless-relay.js" '填写时至少 8 位'
check "hardware Makefile installs modal module" has "$TOP/package/luci-app-sbe-hardware/Makefile" 'htdocs/luci-static/resources/sbelite/*.js'

# IPv4/mask validation reuses LuCI modules; DHCP pool math lives in ucode.
COMMON="$RES/sbelite/common.js"
HOMEMOD="$RES/sbelite/home-modals.js"
WIZ="$VIEWS/network-wizard.js"
SBEHOME_UC="$TOP/package/luci-app-sbe-hardware/root/usr/libexec/sbe-home.uc"
NET_UC="$TOP/package/luci-app-sbe-hardware/root/usr/share/ucode/sbehome_net.uc"
check "common.js requires validation" has "$COMMON" "'require validation';"
check "common.js requires network" has "$COMMON" "'require network';"
check "common.js uses validation.parseIPv4" has "$COMMON" 'validation.parseIPv4'
check "common.js uses network.maskToPrefix" has "$COMMON" 'network.maskToPrefix'
check "common.js exports isIPv4" has "$COMMON" 'isIPv4: isIPv4'
check "common.js exports isValidMask" has "$COMMON" 'isValidMask: isValidMask'
check "common.js drops old ipv4 regex" lacks "$COMMON" "test(v || '')"
check "common.js drops old mask bits logic" lacks "$COMMON" "var bits = ''"
check "common.js drops ip4ToInt impl" lacks "$COMMON" 'function ip4ToInt'
check "common.js drops intToIp4 impl" lacks "$COMMON" 'function intToIp4'
check "common.js drops poolFromConfig impl" lacks "$COMMON" 'function poolFromConfig'
check "common.js drops poolRange impl" lacks "$COMMON" 'function poolRange'
check "common.js drops ip4ToInt export" lacks "$COMMON" 'ip4ToInt:'
check "common.js drops intToIp4 export" lacks "$COMMON" 'intToIp4:'
check "common.js drops poolFromConfig export" lacks "$COMMON" 'poolFromConfig:'
check "common.js drops poolRange export" lacks "$COMMON" 'poolRange:'
check "network wizard validates mask with isValidMask" has "$WIZ" 'S.isValidMask(smask)'
check "network wizard no longer validates mask as IPv4" lacks "$WIZ" 'S.isIPv4(smask)'
check "home modal previews pool via lan-pool" has "$HOMEMOD" "S.callHome('lan-pool'"
check "home modal drops S.poolRange" lacks "$HOMEMOD" 'S.poolRange'
check "home modal drops S.poolFromConfig" lacks "$HOMEMOD" 'S.poolFromConfig'
check "sbe-home dispatches lan-pool" has "$SBEHOME_UC" 'lan-pool'
check "sbehome_net implements cmd_lan_pool" has "$NET_UC" 'cmd_lan_pool'

# Wireless relay scan uses ubus iwinfo JSON via ucode, no text parsing.
RELAY_SH="$TOP/package/luci-app-sbe-hardware/root/usr/sbin/sbe-wireless-relay"
RELAY_JS="$VIEWS/wireless-relay.js"
WIZARD_UC="$TOP/package/luci-app-sbe-hardware/root/usr/share/ucode/sbehome_wizard.uc"
check "relay shell has no iwinfo text scan" lacks "$RELAY_SH" 'iwinfo'
check "relay shell has no ESSID parsing" lacks "$RELAY_SH" 'ESSID:'
check "relay shell has no Encryption parsing" lacks "$RELAY_SH" 'Encryption:'
check "relay shell has no fixed scan tmpbase" lacks "$RELAY_SH" 'tmpbase'
check "relay shell usage apply or disable only" has "$RELAY_SH" 'usage: $0 apply|disable'
check "relay view uses common helper" has "$RELAY_JS" "'require sbelite.common as S'"
check "relay view scans via relay-scan" has "$RELAY_JS" "S.callHome('relay-scan'"
check "relay view has no mapEncryption" lacks "$RELAY_JS" 'mapEncryption'
check "relay view has no parseScan" lacks "$RELAY_JS" 'parseScan'
check "relay view has no iwinfo text" lacks "$RELAY_JS" 'iwinfo'
check "relay view has no ESSID parsing" lacks "$RELAY_JS" 'ESSID:'
check "relay view has no Encryption parsing" lacks "$RELAY_JS" 'Encryption:'
check "sbe-home dispatches relay-scan" has "$SBEHOME_UC" 'relay-scan'
check "sbehome_wizard implements cmd_relay_scan" has "$WIZARD_UC" 'cmd_relay_scan'
check "sbehome_wizard lists iwinfo devices" has "$WIZARD_UC" 'ubus call iwinfo devices'
check "sbehome_wizard calls ubus iwinfo scan" has "$WIZARD_UC" 'ubus call iwinfo scan'

# Toolbox mesh/roaming status uses ubus iwinfo JSON, no iw text parsing.
TBOX_MESH_UC="$TOP/package/luci-app-sbe-toolbox/root/usr/share/ucode/sbetoolbox_mesh.uc"
TBOX_UI="$TOP/package/luci-app-sbe-toolbox/htdocs/luci-static/resources/sbetoolbox/ui.js"
MOCK_UBUS="$TOP/release/tests/mock/bin/ubus"
check "toolbox mesh calls ubus iwinfo" has "$TBOX_MESH_UC" 'ubus call iwinfo '
check "toolbox mesh enumerates iwinfo devices" has "$TBOX_MESH_UC" "iwinfo_call('devices'"
check "toolbox mesh queries iwinfo info" has "$TBOX_MESH_UC" "iwinfo_call('info'"
check "toolbox mesh queries iwinfo assoclist" has "$TBOX_MESH_UC" "iwinfo_call('assoclist'"
check "toolbox mesh reads mesh plink field" has "$TBOX_MESH_UC" "s['mesh plink']"
check "toolbox mesh maps wifi-mld ifname" has "$TBOX_MESH_UC" "c.foreach('wireless', 'wifi-mld'"
check "toolbox mesh drops iw dev parsing" lacks "$TBOX_MESH_UC" 'iw dev'
check "toolbox mesh drops station dump parsing" lacks "$TBOX_MESH_UC" 'station dump'
check "toolbox mesh drops tx bitrate text parsing" lacks "$TBOX_MESH_UC" 'tx bitrate:'
check "toolbox mesh drops rx bitrate text parsing" lacks "$TBOX_MESH_UC" 'rx bitrate:'
check "toolbox mesh drops inactive time text parsing" lacks "$TBOX_MESH_UC" 'inactive time:'
check "toolbox mesh drops mesh plink text parsing" lacks "$TBOX_MESH_UC" 'mesh plink:'
check "toolbox ui formatRate reads rate.rate" has "$TBOX_UI" 'rate.rate'
check "toolbox ui formatRate reads rate.mhz" has "$TBOX_UI" 'rate.mhz'
check "toolbox ui formatRate reads rate.eht" has "$TBOX_UI" 'rate.eht'
check "toolbox ui formatRate reads rate.he" has "$TBOX_UI" 'rate.he'
check "toolbox ui formatRate reads rate.vht" has "$TBOX_UI" 'rate.vht'
check "toolbox ui drops MBit text parsing" lacks "$TBOX_UI" 'MBit'
check "toolbox ui drops EHT-MCS text parsing" lacks "$TBOX_UI" 'EHT-MCS'
check "toolbox ui drops HE-MCS text parsing" lacks "$TBOX_UI" 'HE-MCS'
check "toolbox ui drops VHT-MCS text parsing" lacks "$TBOX_UI" 'VHT-MCS'
check "mock ubus serves iwinfo info" has "$MOCK_UBUS" 'call iwinfo info'
check "mock ubus serves iwinfo assoclist" has "$MOCK_UBUS" 'call iwinfo assoclist'

# CSS is a static file, not a giant injected JS string.
check "toolbox ui.js links ui.css" has "$TOP/package/luci-app-sbe-toolbox/htdocs/luci-static/resources/sbetoolbox/ui.js" '/luci-static/resources/sbetoolbox/ui.css'
check "toolbox ui.css exists" test -f "$TOP/package/luci-app-sbe-toolbox/htdocs/luci-static/resources/sbetoolbox/ui.css"
check "toolbox ui.js has no injected style blob" lacks "$TOP/package/luci-app-sbe-toolbox/htdocs/luci-static/resources/sbetoolbox/ui.js" '.sbe-pad { padding'

# Toolbox menu paths must resolve to view files.
for pair in \
	"sbetoolbox/emmc:emmc.js" \
	"sbetoolbox/mesh:mesh.js" \
	"sbetoolbox/roaming:roaming.js" \
	"sbetoolbox/gameqos2:gameqos2.js" \
	"sbetoolbox/bluetooth:bluetooth.js"; do
	want=${pair%%:*}; file=${pair#*:}
	check "menu $want exists" has "$TOP/package/luci-app-sbe-toolbox/root/usr/share/luci/menu.d/luci-app-sbe-toolbox.json" "\"path\": \"$want\""
	check "view $file exists" test -f "$TBOX/$file"
done

# qos_status/apply_qos must be granted by ACL and exposed by rpcd backend.
check "acl grants qos_status" has "$TOP/package/luci-app-sbe-toolbox/root/usr/share/rpcd/acl.d/luci-app-sbe-toolbox.json" 'qos_status'
check "acl grants apply_qos" has "$TOP/package/luci-app-sbe-toolbox/root/usr/share/rpcd/acl.d/luci-app-sbe-toolbox.json" 'apply_qos'
check "toolbox exposes qos_status" has "$TOP/package/luci-app-sbe-toolbox/root/usr/libexec/rpcd/sbe-toolbox" 'qos_status:'
check "toolbox validates WAN ifname" has "$TOP/package/luci-app-sbe-toolbox/root/usr/libexec/rpcd/sbe-toolbox" 'valid_ifname'

# Bluetooth status/switch methods must be granted by ACL and exposed by rpcd backend.
check "acl grants bt_status" has "$TOP/package/luci-app-sbe-toolbox/root/usr/share/rpcd/acl.d/luci-app-sbe-toolbox.json" 'bt_status'
check "acl grants bt_set_enabled" has "$TOP/package/luci-app-sbe-toolbox/root/usr/share/rpcd/acl.d/luci-app-sbe-toolbox.json" 'bt_set_enabled'
check "toolbox exposes bt_status" has "$TOP/package/luci-app-sbe-toolbox/root/usr/libexec/rpcd/sbe-toolbox" 'bt_status:'
check "toolbox exposes bt_set_enabled" has "$TOP/package/luci-app-sbe-toolbox/root/usr/libexec/rpcd/sbe-toolbox" 'bt_set_enabled:'
check "bluetooth view exposes switch" has "$TBOX/bluetooth.js" 'callSetEnabled'
check "bluetooth view renders adapter status" has "$TBOX/bluetooth.js" 'hci_present'
FLASH="$TOP/package/silabs/sbe-bt/files/usr/sbin/sbe-bt-flash"
HS="$TOP/package/silabs/sbe-bt/sbe-bt-handshake.c"
BTMK="$TOP/package/silabs/sbe-bt/Makefile"
MKR="$TOP/release/mkrelease.sh"
check "flash helper defaults to on-board UART" has "$FLASH" '/dev/ttyMSM2'
check "flash helper defaults to bundled A020F512 RCP image" has "$FLASH" '/usr/share/sbe-bt/sbe1v1k-rcp.gbl'
check "bundled EFR32 RCP image present" test -s "$TOP/package/silabs/sbe-bt/files/usr/share/sbe-bt/sbe1v1k-rcp.gbl"
check "flash helper toggles EFR32 reset/boot GPIOs" has "$FLASH" 'gpio576'
check "flash helper uses sbe-bt handshake helper" has "$FLASH" '/usr/sbin/sbe-bt-handshake'
check "flash helper supports SBE_BT_SX override default sx" has "$FLASH" 'SBE_BT_SX-sx'
check "flash helper invokes sx xmodem with bounded timeout" has "$FLASH" '--xmodem -t 50'
check "flash helper no longer calls self-written sender" lacks "$FLASH" 'xmodem_send'
check "flash helper has no lrzsz receiver calls" sh -c '! grep -nE "(^|[^A-Za-z_])(lrz|rz|rx|rb)([^A-Za-z_]|$)" "$1"' _ "$FLASH"
check "flash helper preflights regular executable paths" has "$FLASH" '[ -f "$p" ] && [ -x "$p" ]'
check "flash helper preserves empty env override for early rejection" has "$FLASH" '${SBE_BT_SX-sx}'
check "handshake glue uses H4-independent 115200 CRTSCTS" has "$HS" 'CRTSCTS'
check "handshake glue uses 115200 baud" has "$HS" 'B115200'
check "handshake glue waits for Gecko prompt" has "$HS" 'BL > '
check "handshake glue clears HUPCL" has "$HS" 'HUPCL'
check "handshake glue has no XMODEM protocol implementation" sh -c '! grep -nE "crc|SOH|EOT|ACK|NAK|0x01|0x04" "$1"' _ "$HS"
check "self-written xmodem sender removed" test ! -e "$TOP/package/silabs/sbe-bt/xmodem_send.c"
check "sbe-bt Makefile depends on lrzsz" has "$BTMK" '+lrzsz'
check "sbe-bt Makefile bumps PKG_RELEASE to 2" has "$BTMK" 'PKG_RELEASE:=2'
check "sbe-bt Makefile installs handshake helper" has "$BTMK" '/usr/sbin/sbe-bt-handshake'
check "sbe-bt Makefile no longer builds self-written sender" lacks "$BTMK" 'xmodem_send'
check "sbe-bt flash pty test present" test -s "$TOP/release/tests/test_sbe_bt_flash.py"
check "mkrelease C3 drops positive old-sender requirement" lacks "$MKR" '[ -x "$R/usr/sbin/xmodem_send" ]'
check "mkrelease C3 requires handshake + sx + old sender absent" sh -c 'grep -qF "[ -x \"\$R/usr/sbin/sbe-bt-handshake\" ]" "$1" && grep -qF "[ -x \"\$R/usr/bin/sx\" ]" "$1" && grep -qF "[ ! -e \"\$R/usr/sbin/xmodem_send\" ]" "$1"' _ "$MKR"

# Optional smart-home control plane (default off, Docker runtime only, P42 data disk).
SH="$TOP/package/silabs/sbe-smarthome"
check "smarthome default disabled" has "$SH/files/etc/config/sbe_smarthome" "option enabled '0'"
check "bluetooth default disabled" has "$TOP/package/silabs/sbe-bt/files/etc/config/sbe_bt" "option enabled '0'"
check "smarthome ctl uses P42 user_data" has "$SH/files/usr/sbin/sbe-smarthome-ctl" 'user_data'
check "smarthome ctl defaults to /srv/sbe-data" has "$SH/files/usr/sbin/sbe-smarthome-ctl" '/srv/sbe-data'
check "smarthome ctl refuses unconfirmed format" has "$SH/files/usr/sbin/sbe-smarthome-ctl" 'confirmation required'
UP="$SH/files/www/cgi-bin/sbe-smarthome-upload"
SHJS="$TBOX/smarthome.js"
check "smarthome upload is chunked" has "$UP" 'sbe-smarthome-pack.tar'
check "smarthome upload uses session access with timeout" has "$UP" 'ubus -t 5 call session access'
check "smarthome upload parses without whitespace word splitting" lacks "$UP" 'for kv in $(printf'
check "smarthome upload disables glob during split" has "$UP" 'set -f'
check "smarthome upload has no session get" lacks "$UP" 'session get'
check "smarthome upload checks toolbox ACL" has "$UP" 'luci-app-sbe-toolbox'
check "smarthome upload checks access-group" has "$UP" 'access-group'
check "smarthome upload has no query sid parser" lacks "$UP" 'sid=*)'
check "smarthome upload uses private temp chunk" has "$UP" 'mktemp'
check "smarthome upload uses noclobber create" has "$UP" 'set -C'
check "smarthome upload caps pack size" has "$UP" 'MAX_PACK_MB='
check "smarthome upload uses .upload dir" has "$UP" '.upload'
check "smarthome upload returns resync" has "$UP" 'resync'
check "smarthome js has no sid query" lacks "$SHJS" 'sid='
check "smarthome js has no Math.random" lacks "$SHJS" 'Math.random'
check "smarthome js uses crypto random" has "$SHJS" 'crypto.getRandomValues'
check "smarthome js persists fid" has "$SHJS" 'sessionStorage.getItem'
check "smarthome js stores fid" has "$SHJS" 'sessionStorage.setItem'
check "smarthome js clears fid" has "$SHJS" 'removeItem'
check "smarthome js keys fid by file metadata" has "$SHJS" 'file.lastModified'
check "smarthome js wraps upload errors in promise" has "$SHJS" 'Promise.resolve().then'
check "smarthome hub component exposes QR" has "$SH/files/usr/share/sbe-smarthome/sbe_hub/__init__.py" 'sbe_homekit_qr.json'
check "smarthome proxy sync targets esphome_xiaomi_mesh" has "$SH/files/usr/share/sbe-smarthome/scripts/sync_proxies.py" 'esphome_xiaomi_mesh'
check "acl grants smarthome_status" has "$TOP/package/luci-app-sbe-toolbox/root/usr/share/rpcd/acl.d/luci-app-sbe-toolbox.json" 'smarthome_status'
check "toolbox exposes smarthome_status" has "$TOP/package/luci-app-sbe-toolbox/root/usr/libexec/rpcd/sbe-toolbox" 'smarthome_status:'
check "smarthome view exposes switch" has "$TBOX/smarthome.js" 'callSetEnabled'
# AUDIT-F10: sync_homekit.py uses PyYAML structural edits + atomic replace.
HK="$SH/files/usr/share/sbe-smarthome/scripts/sync_homekit.py"
check "homekit script imports yaml" has "$HK" 'import yaml'
check "homekit script composes with SafeLoader" has "$HK" 'yaml.compose(cfg_text, Loader=yaml.SafeLoader)'
check "homekit script uses safe_dump" has "$HK" 'yaml.safe_dump'
check "homekit script uses os.replace" has "$HK" 'os.replace'
check "homekit script supports config dir override" has "$HK" 'SBE_HA_CONFIG_DIR'
check "homekit script structurally handles sbe_hub" has "$HK" '"sbe_hub"'
check "homekit script drops regex homekit removal" lacks "$HK" "re.sub(r'(?m)^homekit:"
check "homekit script drops string-concat block" lacks "$HK" "block = ("
check "homekit script drops direct non-atomic write" lacks "$HK" 'open(OUT, "w"'
check "homekit fixture test present" test -f "$TOP/release/tests/test_sync_homekit.py"

# Mesh sync accepts tokens only from the header and uses shared helpers.
MESH="$TOP/package/luci-app-sbe-toolbox/root/www/cgi-bin/sbe-mesh-sync"
check "mesh sync has no query token" lacks "$MESH" 'QUERY_STRING'
check "mesh sync uses mesh_peer_allowed" has "$MESH" 'mesh_peer_allowed'
check "mesh sync uses token_matches" has "$MESH" 'token_matches'
LIB="$TOP/package/sbe1v1k-lite-defaults/files/usr/share/ucode/sbelite_mesh.uc"
check "mesh token has no hand-written sha256" lacks "$LIB" 'sha256_hex'
check "mesh token has no sha_k table" lacks "$LIB" 'sha_k'
check "mesh token has no sha_rotr" lacks "$LIB" 'sha_rotr'
check "mesh token uses sha256sum" has "$LIB" 'sha256sum'
check "mesh token uses mkstemp" has "$LIB" 'mkstemp'
check "mesh fetch uses curl" has "$LIB" 'curl -fsS'
check "mesh fetch reads header from proc fd" has "$LIB" '-H @/proc/self/fd/'
check "mesh fetch has no wget header argv" lacks "$LIB" 'wget -q -T 2 --header'
check "mesh fetch has no X-SBE-Token command template" lacks "$LIB" "--header='X-SBE-Token"

# F9: root-private runtime dir replaces fixed tmp paths; no fixed tmp/sbe_* names
TMP_SBE_PREFIX="/tmp/sbe""_"
TMP_SBE_MAIN="$TMP_SBE_PREFIX/main_leases.json"
TMP_SBE_QOS="$TMP_SBE_PREFIX/qos.nft"
TMP_SBE_SPEED="$TMP_SBE_PREFIX/lanctrl_speeds"
CORE_UC="$TOP/package/sbe1v1k-lite-defaults/files/usr/share/ucode/sbelite_core.uc"
COMMON_SH="$TOP/package/sbe1v1k-lite-defaults/files/lib/functions/sbe-common.sh"
LAN_APPLY="$TOP/package/luci-app-sbe-hardware/root/usr/sbin/sbe-lanctrl-apply"
QOS_SCRIPT="$TOP/package/sbe1v1k-lite-defaults/files/etc/init.d/sbe-qos"
SPEED_SCRIPT="$TOP/package/luci-app-sbe-hardware/root/usr/sbin/sbe-lanctrl-speed"
LAN_UC="$TOP/package/luci-app-sbe-hardware/root/usr/libexec/sbe-lanctrl.uc"
SYNC_LEASES="$TOP/package/sbe1v1k-lite-defaults/files/usr/share/sbe/sync_leases.uc"
ENRICH_CLIENTS="$TOP/package/sbe1v1k-lite-defaults/files/usr/share/sbe/enrich_clients.uc"
TBOX_DEVICE="$TOP/package/luci-app-sbe-toolbox/root/usr/share/ucode/sbetoolbox_device.uc"
WIFI_START="$TOP/package/sbe1v1k-lite-defaults/files/etc/hotplug.d/ieee80211/20-sbe-wifi-start"
BT_PAIR="$TOP/package/silabs/sbe-bt/files/usr/sbin/sbe-bt-pair"
check "common defines sbe_private_dir" has "$COMMON_SH" 'sbe_private_dir()'
check "common defines sbe_run_dir" has "$COMMON_SH" 'sbe_run_dir()'
check "core defines sbe_run_dir" has "$CORE_UC" 'function sbe_run_dir'
check "core defines private_dir_ok" has "$CORE_UC" 'function private_dir_ok'
check "core defines ensure_private_dir" has "$CORE_UC" 'function ensure_private_dir'
check "core defines rollback_restore_body" has "$CORE_UC" 'function rollback_restore_body'
check "core drops /tmp/sbe-net-rollback" lacks "$CORE_UC" '/tmp/sbe-net-rollback'
check "mesh drops fixed main leases path" lacks "$LIB" "$TMP_SBE_MAIN"
check "mesh drops fixed oui cache path" lacks "$LIB" '/tmp/sbe-oui-cache'
check "mesh uses private cache helper" has "$LIB" 'ensure_private_dir'
check "lanctrl apply has no /tmp state default" lacks "$LAN_APPLY" 'STATE_DIR=${SBE_LANCTRL_STATE_DIR:-/tmp}'
check "lanctrl apply sources common" has "$LAN_APPLY" 'SBE_COMMON_SH'
check "lanctrl apply uses sbe_private_dir" has "$LAN_APPLY" 'sbe_private_dir "$STATE_DIR"'
check "lanctrl apply umask 077" has "$LAN_APPLY" 'umask 077'
check "lanctrl apply mktemp fail-closed" has "$LAN_APPLY" 'mktemp -d "$STATE_DIR/nft.XXXXXX") || {'
check "lanctrl apply trap cleanup" has "$LAN_APPLY" "trap '[ -n"
check "sbe-qos uses sbe_private_dir" has "$QOS_SCRIPT" 'sbe_private_dir "$base"'
check "sbe-qos mktemp" has "$QOS_SCRIPT" 'mktemp "$base/sbe_qos.XXXXXX"'
check "sbe-qos mktemp fail-closed" has "$QOS_SCRIPT" 'mktemp "$base/sbe_qos.XXXXXX") || {'
check "sbe-qos drops fixed nft path" lacks "$QOS_SCRIPT" "$TMP_SBE_QOS"
check "sbe-qos drops fixed tmp prefix" lacks "$QOS_SCRIPT" "$TMP_SBE_PREFIX"
check "speed default private" has "$SPEED_SCRIPT" "DEFAULT_OUT = RUN_DIR + '/lanctrl_speeds'"
check "speed drops fixed tmp default" lacks "$SPEED_SCRIPT" "$TMP_SBE_SPEED"
check "lanctrl uc default speed private" has "$LAN_UC" '/var/run/sbe/lanctrl_speeds'
check "lanctrl uc drops fixed speed path" lacks "$LAN_UC" "$TMP_SBE_SPEED"
check "lanctrl uc drops fixed main leases" lacks "$LAN_UC" "$TMP_SBE_MAIN"
check "sync leases uses private temp dir" has "$SYNC_LEASES" 'ensure_private_dir'
check "sync leases drops fixed temp file" lacks "$SYNC_LEASES" '/tmp/dhcp.leases.sbe'
check "enrich clients drops fixed main leases" lacks "$ENRICH_CLIENTS" "$TMP_SBE_MAIN"
check "toolbox device drops fixed main leases" lacks "$TBOX_DEVICE" "$TMP_SBE_MAIN"
check "wifi start lock under /var/run" has "$WIFI_START" '/var/run/sbe-wifi-start.lock'
check "wifi start drops /tmp lock" lacks "$WIFI_START" '/tmp/sbe-wifi-start.lock'
check "bt pair log under /var/run" has "$BT_PAIR" '/var/run/sbe-bt-pair.log'
check "bt pair drops /tmp log" lacks "$BT_PAIR" '/tmp/sbe-bt-pair.log'
check "test_api_mock default speed private" has "$TOP/release/tests/test_api_mock.uc" '/var/run/sbe/lanctrl_speeds'
check "test_api_mock drops fixed speed default" lacks "$TOP/release/tests/test_api_mock.uc" "$TMP_SBE_SPEED"
check "package has no fixed tmp/sbe_ paths" sh -c '! grep -rIn --exclude-dir=.git "/tmp/sbe""_" "$1"' _ "$TOP/package"

# AUDIT-F14: QoS status parses `tc -j -s qdisc` JSON (top-level stats).
QOS_UC="$TOP/package/luci-app-sbe-toolbox/root/usr/share/ucode/sbetoolbox_qos.uc"
check "qos drops Sent text regex" lacks "$QOS_UC" 'Sent\s+'
check "qos uses tc -j -s qdisc show dev" has "$QOS_UC" 'tc -j -s qdisc show dev ${wan_dev} 2>/dev/null'
check "qos parses qdisc stats json" has "$QOS_UC" 'parse_qdisc_stats'
check "qos uses json()" has "$QOS_UC" 'json(raw)'
check "qos reads top-level bytes" has "$QOS_UC" 'q.bytes'
check "qos reads top-level packets" has "$QOS_UC" 'q.packets'
check "qos fixture test present" test -f "$TOP/release/tests/test_sbetoolbox_qos.uc"
check "qos mock shim present" test -f "$TOP/release/tests/mock_qos/sbelite.uc"

# AUDIT-F15: feed rewrite uses fs.writefile + fs.rename and reports failures.
check "home net drops system mv" lacks "$NET_UC" "system('mv"
check "home net imports rename" has "$NET_UC" 'rename, unlink'
check "home net calls rename" has "$NET_UC" 'rename(tmp, path)'
check "home net exports apply_softsource" has "$NET_UC" 'export function apply_softsource(base, dist_path, apk_path)'
check "home net reports save failure" has "$NET_UC" "fail('保存软件源失败')"
check "home net cmd uses apply_softsource" has "$NET_UC" 'return apply_softsource(base, DISTFEEDS, APK_DISTFEEDS)'
check "home net fixture test present" test -f "$TOP/release/tests/test_sbehome_net.uc"

# AUDIT-F16: shared 6G open-AP sanitize rule + board.d dedupe.
SAN_6G="$TOP/package/sbe1v1k-lite-defaults/files/lib/functions/sbe-6g-sanitize.sh"
SAN_O2="$TOP/target/linux/feeds/ipq95xx/base-files/etc/init.d/o2-wifi-sanitize"
SAN_99="$TOP/target/linux/feeds/ipq95xx/base-files/etc/uci-defaults/99-6g-sae-sanitizer"
BOARD1="$TOP/target/linux/feeds/ipq95xx/base-files/etc/board.d/01_network"
BOARD2="$TOP/target/linux/feeds/ipq95xx/base-files/etc/board.d/02_ipq_board"
check "6g sanitize shared file present" test -f "$SAN_6G"
check "6g sanitize shared function" has "$SAN_6G" 'sbe_6g_sanitize_open_aps()'
check "6g sanitize defaults makefile installs shared" has "$TOP/package/sbe1v1k-lite-defaults/Makefile" 'sbe-6g-sanitize.sh $(1)/lib/functions/sbe-6g-sanitize.sh'
check "6g sanitize o2 default path" has "$SAN_O2" 'SBE_6G_SANITIZE_SH:-/lib/functions/sbe-6g-sanitize.sh'
check "6g sanitize o2 sources shared" has "$SAN_O2" '. "$SBE_6G_SANITIZE_SH"'
check "6g sanitize o2 calls shared" has "$SAN_O2" 'sbe_6g_sanitize_open_aps "boot pass"'
check "6g sanitize 99 default path" has "$SAN_99" 'SBE_6G_SANITIZE_SH:-/lib/functions/sbe-6g-sanitize.sh'
check "6g sanitize 99 sources shared" has "$SAN_99" '. "$SBE_6G_SANITIZE_SH"'
check "6g sanitize 99 calls shared" has "$SAN_99" 'sbe_6g_sanitize_open_aps "first boot"'
check "6g sanitize 99 drops sae wildcard" lacks "$SAN_99" '*sae*'
check "6g sanitize fixture test present" test -f "$TOP/release/tests/test_6g_sanitize.sh"
check "board 01_network single sbe1v1k" test "$(grep -c 'askey,sbe1v1k' "$BOARD1")" = 1
check "board 02_ipq_board single sbe1v1k" test "$(grep -c 'askey,sbe1v1k' "$BOARD2")" = 1

# Source-side C44 equivalent: no h1/h3/h4/h5/h6 headings in custom views/resources.
check "views avoid non-h2 headings" sh -c '! grep -rqE "E\(.h[13456].\)|<h[13456][ >]" "$1" "$2" "$3"' _ "$VIEWS" "$TBOX" "$RES"

if [ "$fails" -eq 0 ]; then
	echo "static UI contract tests: $total PASS"
	exit 0
fi
echo "static UI contract tests: $((total - fails)) PASS / $fails FAIL"
exit 1
