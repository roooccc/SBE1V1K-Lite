#!/bin/sh
# Mock tests for sbe-wireless-relay apply() key/encryption policy (AUDIT-F4).
set -u

TOP=$(cd "$(dirname "$0")/../.." && pwd)
SRC="$TOP/package/luci-app-sbe-hardware/root/usr/sbin/sbe-wireless-relay"
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
BIN="$W/bin"
mkdir -p "$BIN"

cat > "$BIN/uci" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> "$MOCK_UCI_LOG"
case "$*" in
	"-q get sbe_tuning.relay.upstream_select")
		[ -n "${MOCK_SEL:-}" ] && echo "$MOCK_SEL" || exit 1 ;;
	"-q get sbe_tuning.relay.upstream_key")
		[ -n "${MOCK_KEY:-}" ] && echo "$MOCK_KEY" || exit 1 ;;
	"-q get sbe_tuning.relay.ext_ssid")
		[ -n "${MOCK_EXT_SSID:-}" ] && echo "$MOCK_EXT_SSID" || exit 1 ;;
	"-q get sbe_tuning.relay.ext_key")
		[ -n "${MOCK_EXT_KEY:-}" ] && echo "$MOCK_EXT_KEY" || exit 1 ;;
	"-q get wireless.radio0_band0"|"-q get wireless.radio0_band1")
		exit 0 ;;
	"-q get wireless.radio0_band2")
		if [ "${MOCK_HAS_6G:-0}" = "1" ]; then exit 0; else exit 1; fi ;;
	"-q get wireless.default_radio0_band0"|"-q get wireless.default_radio0_band1"|"-q get wireless.default_radio0_band2")
		exit 1 ;;
	"-q get "*)
		exit 1 ;;
	"-q show firewall")
		exit 0 ;;
esac
exit 0
EOF

cat > "$BIN/logger" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> "$MOCK_LOG_LOG"
exit 0
EOF
chmod +x "$BIN/uci" "$BIN/logger"

sed -e "s#/etc/config/wireless#$W/wireless#g" \
    -e "s#/etc/sbe-wireless-relay.bak#$W/wireless.bak#g" \
    -e "s#/etc/init.d/network#true#g" \
    -e "s#/sbin/wifi#true#g" \
    -e "s#/etc/init.d/firewall#true#g" \
    -e "s#/etc/init.d/dnsmasq#true#g" \
    "$SRC" > "$W/relay.sh"
chmod +x "$W/relay.sh"

export PATH="$BIN:$PATH"
export MOCK_UCI_LOG="$W/uci.log" MOCK_LOG_LOG="$W/logger.log"

pass=0
fail=0
total=0
check() {
	name=$1
	shift
	total=$((total + 1))
	if "$@"; then
		pass=$((pass + 1))
	else
		fail=$((fail + 1))
		echo "FAIL: $name"
	fi
}
has() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac; }
lacks() { ! has "$@"; }
eq() { [ "$1" = "$2" ]; }
uci_has() { has "$(cat "$W/uci.log" 2>/dev/null || true)" "$1"; }
uci_lacks() { lacks "$(cat "$W/uci.log" 2>/dev/null || true)" "$1"; }
log_has() { has "$(cat "$W/uci.log" 2>/dev/null || true)" "$1"; }
err_has() { has "$(cat "$W/err" 2>/dev/null || true)" "$1"; }
no_writes() {
	uci_lacks 'set ' && uci_lacks 'delete ' && uci_lacks 'commit ' && [ ! -e "$W/wireless.bak" ]
}
reset_case() {
	rm -f "$W/uci.log" "$W/logger.log" "$W/out" "$W/err" "$W/wireless" "$W/wireless.bak"
	printf "config wifi-device 'radio0_band0'\n" > "$W/wireless"
}
run_apply() {
	: > "$W/uci.log"
	: > "$W/logger.log"
	MOCK_SEL="${MOCK_SEL:-}" MOCK_KEY="${MOCK_KEY:-}" MOCK_EXT_KEY="${MOCK_EXT_KEY:-}" \
	MOCK_EXT_SSID="${MOCK_EXT_SSID:-}" MOCK_HAS_6G="${MOCK_HAS_6G:-0}" \
		sh "$W/relay.sh" apply > "$W/out" 2> "$W/err"
	RC=$?
}

# 1. Open upstream, no 6GHz, no ext_key.
reset_case
MOCK_SEL='0|none|OpenWifi'; MOCK_KEY=''; MOCK_EXT_KEY=''; MOCK_EXT_SSID=''; MOCK_HAS_6G=0
run_apply
check "open no-6G succeeds" eq "$RC" 0
check "open no-6G relay_sta encryption none" uci_has 'set wireless.relay_sta.encryption=none'
check "open no-6G relay_sta no key" uci_lacks 'set wireless.relay_sta.key='
check "open no-6G ext AP none" uci_has 'set wireless.default_radio0_band1.encryption=none'
check "open no-6G ext AP key deleted" uci_has 'delete wireless.default_radio0_band1.key'
check "open no-6G old upstream key deleted" uci_has 'delete sbe_tuning.relay.upstream_key'
check "open no-6G commits wireless" uci_has 'commit wireless'
check "open no-6G commits sbe_tuning" uci_has 'commit sbe_tuning'

# 2. Open upstream, 6GHz present, no ext_key -> reject before writes.
reset_case
MOCK_SEL='0|none|OpenWifi'; MOCK_KEY=''; MOCK_EXT_KEY=''; MOCK_EXT_SSID=''; MOCK_HAS_6G=1
run_apply
check "open 6GHz without ext_key fails" test "$RC" -ne 0
check "open 6GHz error mentions 6GHz" err_has '6GHz'
check "open 6GHz error mentions WPA3-SAE" err_has 'WPA3-SAE'
check "open 6GHz rejection has no writes/backup" no_writes

# 3. Open upstream, 6GHz present, ext_key supplied.
reset_case
MOCK_SEL='0|none|OpenWifi'; MOCK_KEY=''; MOCK_EXT_KEY='extpass88'; MOCK_EXT_SSID=''; MOCK_HAS_6G=1
run_apply
check "open 6GHz with ext_key succeeds" eq "$RC" 0
check "open 6GHz ext AP is sae" uci_has 'set wireless.default_radio0_band2.encryption=sae'
check "open 6GHz ext AP uses ext_key" uci_has 'set wireless.default_radio0_band2.key=extpass88'
check "open 6GHz ext AP ieee80211w=2" uci_has 'set wireless.default_radio0_band2.ieee80211w=2'
check "open 6GHz 5G ext AP psk2" uci_has 'set wireless.default_radio0_band1.encryption=psk2'
check "open 6GHz 5G ext AP uses ext_key" uci_has 'set wireless.default_radio0_band1.key=extpass88'
check "open 6GHz relay_sta none" uci_has 'set wireless.relay_sta.encryption=none'
check "open 6GHz relay_sta no key" uci_lacks 'set wireless.relay_sta.key='

# 4. psk2 upstream inherits key into extension APs.
reset_case
MOCK_SEL='1|psk2|HomeWiFi'; MOCK_KEY='upstreampass'; MOCK_EXT_KEY=''; MOCK_EXT_SSID=''; MOCK_HAS_6G=1
run_apply
check "psk2 upstream succeeds" eq "$RC" 0
check "psk2 relay_sta encryption" uci_has 'set wireless.relay_sta.encryption=psk2'
check "psk2 relay_sta ieee80211w=0" uci_has 'set wireless.relay_sta.ieee80211w=0'
check "psk2 relay_sta key" uci_has 'set wireless.relay_sta.key=upstreampass'
check "psk2 2.4G ext inherits key" uci_has 'set wireless.default_radio0_band0.key=upstreampass'
check "psk2 6G ext sae inherits key" uci_has 'set wireless.default_radio0_band2.key=upstreampass'
check "psk2 6G ext ieee80211w=2" uci_has 'set wireless.default_radio0_band2.ieee80211w=2'

# 5. Open upstream, 6GHz present, short ext_key fails.
reset_case
MOCK_SEL='0|none|OpenWifi'; MOCK_KEY=''; MOCK_EXT_KEY='short'; MOCK_EXT_SSID=''; MOCK_HAS_6G=1
run_apply
check "short ext_key fails" test "$RC" -ne 0
check "short ext_key error" err_has '至少需要 8 位'
check "short ext_key no writes/backup" no_writes

# 6. Encrypted upstream missing/short key fails.
reset_case
MOCK_SEL='1|psk2|HomeWiFi'; MOCK_KEY=''; MOCK_EXT_KEY=''; MOCK_EXT_SSID=''; MOCK_HAS_6G=1
run_apply
check "missing upstream key fails" test "$RC" -ne 0
check "missing upstream key error" err_has '必须填写上游 Wi-Fi 密码'
check "missing upstream key no writes/backup" no_writes
reset_case
MOCK_SEL='1|psk2|HomeWiFi'; MOCK_KEY='short'; MOCK_EXT_KEY=''; MOCK_EXT_SSID=''; MOCK_HAS_6G=1
run_apply
check "short upstream key fails" test "$RC" -ne 0
check "short upstream key error" err_has '上游 Wi-Fi 密码至少需要 8 位'
check "short upstream key no writes/backup" no_writes

# 7. Stale upstream_key must not be inherited when upstream is open.
reset_case
MOCK_SEL='0|none|OpenWifi'; MOCK_KEY='oldpass123'; MOCK_EXT_KEY=''; MOCK_EXT_SSID=''; MOCK_HAS_6G=0
run_apply
check "open with stale key succeeds" eq "$RC" 0
check "open with stale key relay_sta none" uci_has 'set wireless.relay_sta.encryption=none'
check "open with stale key relay_sta no key" uci_lacks 'set wireless.relay_sta.key='
check "open with stale key ext AP none" uci_has 'set wireless.default_radio0_band1.encryption=none'
check "open with stale key ext AP no key" uci_lacks 'set wireless.default_radio0_band1.key='
check "open with stale key deletes upstream_key" uci_has 'delete sbe_tuning.relay.upstream_key'
reset_case
MOCK_SEL='0|none|OpenWifi'; MOCK_KEY='short'; MOCK_EXT_KEY=''; MOCK_EXT_SSID=''; MOCK_HAS_6G=0
run_apply
check "open with stale short key succeeds" eq "$RC" 0
check "open with stale short key keeps ext open" uci_has 'set wireless.default_radio0_band1.encryption=none'

# 8. sae / sae-mixed upstream and their failure paths.
for enc in sae sae-mixed; do
	reset_case
	MOCK_SEL="1|${enc}|HomeWiFi"; MOCK_KEY='saepass88'; MOCK_EXT_KEY=''; MOCK_EXT_SSID=''; MOCK_HAS_6G=1
	run_apply
	check "${enc} upstream succeeds" eq "$RC" 0
	check "${enc} relay_sta encryption" uci_has "set wireless.relay_sta.encryption=${enc}"
	check "${enc} relay_sta ieee80211w=2" uci_has 'set wireless.relay_sta.ieee80211w=2'
	check "${enc} relay_sta key" uci_has 'set wireless.relay_sta.key=saepass88'
	check "${enc} 2.4G ext inherits key" uci_has 'set wireless.default_radio0_band0.encryption=psk2'
	check "${enc} 6G ext sae" uci_has 'set wireless.default_radio0_band2.encryption=sae'
	check "${enc} 6G ext key" uci_has 'set wireless.default_radio0_band2.key=saepass88'

	reset_case
	MOCK_SEL="1|${enc}|HomeWiFi"; MOCK_KEY=''; MOCK_EXT_KEY=''; MOCK_EXT_SSID=''; MOCK_HAS_6G=1
	run_apply
	check "${enc} missing key fails" test "$RC" -ne 0
	check "${enc} missing key error" err_has '必须填写上游 Wi-Fi 密码'
	check "${enc} missing key no writes/backup" no_writes

	reset_case
	MOCK_SEL="1|${enc}|HomeWiFi"; MOCK_KEY='short'; MOCK_EXT_KEY=''; MOCK_EXT_SSID=''; MOCK_HAS_6G=1
	run_apply
	check "${enc} short key fails" test "$RC" -ne 0
	check "${enc} short key error" err_has '上游 Wi-Fi 密码至少需要 8 位'
	check "${enc} short key no writes/backup" no_writes
done

# AUDIT-F6: scan moved to the ucode relay-scan backend; old text scan entry is gone.
RC=0
sh "$W/relay.sh" scan > "$W/out" 2> "$W/err" || RC=$?
check "scan subcommand removed" eq "$RC" 2
check "scan usage lists apply and disable" err_has 'apply|disable'

if [ "$fail" -eq 0 ]; then
	echo "wireless relay tests: $total PASS"
	exit 0
fi
echo "wireless relay tests: $((total - fail)) PASS / $fail FAIL"
exit 1
