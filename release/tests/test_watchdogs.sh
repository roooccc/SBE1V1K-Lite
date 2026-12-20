#!/bin/sh
# Mock regression tests for the Wi-Fi / WAN watchdog recovery helpers.
set -u

TOP=$(cd "$(dirname "$0")/../.." && pwd)
WIFI_WD="$TOP/target/linux/feeds/ipq95xx/base-files/usr/sbin/sbe-wifi-watchdog"
WAN_WD="$TOP/target/linux/feeds/ipq95xx/base-files/usr/sbin/sbe-wan-txwatch"
export SBE_COMMON_SH="$TOP/package/sbe1v1k-lite-defaults/files/lib/functions/sbe-common.sh"
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT

BIN=$W/bin
NET=$W/net/eth1
mkdir -p "$BIN" "$NET/statistics"

cat > "$BIN/logger" <<'EOF'
#!/bin/sh
echo "$*" >> "$MOCK_LOGGER_LOG"
exit 0
EOF
cat > "$BIN/date" <<'EOF'
#!/bin/sh
if [ "$1" = "+%s" ]; then
	echo "$MOCK_NOW"
	exit 0
fi
/bin/date "$@"
EOF
cat > "$BIN/sync" <<'EOF'
#!/bin/sh
exit 0
EOF
cat > "$BIN/dmesg" <<'EOF'
#!/bin/sh
echo "mock dmesg"
EOF
cat > "$BIN/ifstatus" <<'EOF'
#!/bin/sh
case "${MOCK_IFSTATUS_MODE:-up}" in
	up) echo '{"up": true}' ;;
	down) echo '{"up": false}' ;;
	fail) exit 1 ;;
esac
EOF
cat > "$BIN/ethtool" <<'EOF'
#!/bin/sh
if [ "${MOCK_ETHTOOL_MODE:-ok}" = "ok" ]; then
	echo "tx_dropped: ${MOCK_DROPS:-0}"
fi
exit 0
EOF
cat > "$BIN/reboot-rec" <<'EOF'
#!/bin/sh
echo reboot >> "$MOCK_REBOOT_LOG"
exit 0
EOF
chmod +x "$BIN"/*
PATH="$BIN:$PATH"
export PATH
MOCK_NOW=1705000000
MOCK_LOGGER_LOG=$W/logger.log
MOCK_REBOOT_LOG=$W/reboot.log
MOCK_IFSTATUS_MODE=up
MOCK_ETHTOOL_MODE=ok
MOCK_DROPS=5
: > "$MOCK_LOGGER_LOG"
: > "$MOCK_REBOOT_LOG"
export MOCK_NOW MOCK_LOGGER_LOG MOCK_REBOOT_LOG MOCK_IFSTATUS_MODE MOCK_ETHTOOL_MODE MOCK_DROPS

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

# --- sbe-wifi-watchdog reboot policy ---------------------------------------
export SBE_WIFI_WATCHDOG_LIB_ONLY=1
export SBE_WIFI_WATCHDOG_MARKER="$W/wifi.marker"
. "$WIFI_WD"
wifi_marker=$W/wifi.marker

check "wifi first trigger allowed" reboot_allowed
check "wifi marker persisted" test "$(cat "$wifi_marker")" = "1705000000"
if reboot_allowed; then
	check "wifi retrigger within 6h suppressed" false
else
	check "wifi retrigger within 6h suppressed" true
fi

MOCK_NOW=1705021601
export MOCK_NOW
check "wifi trigger after 6h allowed" reboot_allowed
check "wifi marker updated" test "$(cat "$wifi_marker")" = "1705021601"

MOCK_NOW=1705000000
export MOCK_NOW
printf '1705000100\n' > "$wifi_marker"
if reboot_allowed; then check "wifi future marker suppressed" false; else check "wifi future marker suppressed" true; fi
printf 'not-a-time\n' > "$wifi_marker"
if reboot_allowed; then check "wifi malformed marker suppressed" false; else check "wifi malformed marker suppressed" true; fi
printf '1705000000\n' > "$wifi_marker"
MOCK_NOW=100
export MOCK_NOW
if reboot_allowed; then check "wifi unset clock suppressed" false; else check "wifi unset clock suppressed" true; fi
MOCK_NOW=1705000000
export MOCK_NOW

# --- sbe-wan-txwatch helpers -----------------------------------------------
echo 1 > "$NET/carrier"
echo up > "$NET/operstate"
echo 100 > "$NET/statistics/tx_packets"
export SBE_TXWATCH_LIB_ONLY=1
export SBE_TXWATCH_NET_DIR="$W/net"
export SBE_TXWATCH_MARKER="$W/tx.marker"
export SBE_TXWATCH_DMESG_LOG="$W/tx-dmesg.log"
export SBE_TXWATCH_REBOOT="$BIN/reboot-rec"
set -- eth1 wan
. "$WAN_WD"

check "sample ok" sample
check "sample tx value" test "$tx" = "100"
check "sample drops value" test "$drops" = "5"
echo 0 > "$NET/carrier"
if sample; then check "sample carrier down rejected" false; else check "sample carrier down rejected" true; fi
echo 1 > "$NET/carrier"
echo abc > "$NET/statistics/tx_packets"
if sample; then check "sample bad tx rejected" false; else check "sample bad tx rejected" true; fi
echo 100 > "$NET/statistics/tx_packets"
MOCK_ETHTOOL_MODE=fail
export MOCK_ETHTOOL_MODE
if sample; then check "sample missing drops rejected" false; else check "sample missing drops rejected" true; fi
MOCK_ETHTOOL_MODE=ok
export MOCK_ETHTOOL_MODE

MOCK_IFSTATUS_MODE=up; export MOCK_IFSTATUS_MODE
check "wan_up true" wan_up
MOCK_IFSTATUS_MODE=down; export MOCK_IFSTATUS_MODE
if wan_up; then check "wan_up false" false; else check "wan_up false" true; fi
MOCK_IFSTATUS_MODE=fail; export MOCK_IFSTATUS_MODE
check "wan_up unknown counts as up" wan_up

rm -f "$W/tx.marker" "$MOCK_REBOOT_LOG"
MOCK_NOW=1705000000
export MOCK_NOW
tx=100
drops=5
reboot_if_allowed
check "txwatch reboot allowed on first stall" test "$(wc -l < "$MOCK_REBOOT_LOG")" -eq 1
check "txwatch marker persisted" test "$(cat "$W/tx.marker")" = "1705000000"
check "txwatch dmesg saved" test -s "$W/tx-dmesg.log"
reboot_if_allowed
check "txwatch second stall rate-limited" test "$(wc -l < "$MOCK_REBOOT_LOG")" -eq 1
MOCK_NOW=1705021601
export MOCK_NOW
reboot_if_allowed
check "txwatch stall after 6h reboots" test "$(wc -l < "$MOCK_REBOOT_LOG")" -eq 2

if [ "$fails" -eq 0 ]; then
	echo "watchdog mock tests: $total PASS"
	exit 0
fi
echo "watchdog mock tests: $((total - fails)) PASS / $fails FAIL"
exit 1
