#!/bin/sh
# Mock tests for sbe-wifi-performance clear and sbe-wifi-guard channel lock.
set -u

TOP=$(cd "$(dirname "$0")/../.." && pwd)
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
BIN=$W/bin
mkdir -p "$BIN"

cat > "$BIN/uci" <<'EOF'
#!/bin/sh
echo "$*" >> "$MOCK_UCI_LOG"
if [ "$1" = "-q" ] && [ "$2" = "get" ]; then
	case "$3" in
		wireless.radio0_band1.channels) echo "${MOCK_CH5:-36-165}"; exit 0 ;;
		wireless.owe_radio0_band0|wireless.owe_radio0_band1) exit 1 ;;
		*owe_transition_ifname) exit 1 ;;
		*) exit 1 ;;
	esac
fi
if [ "$1" = "-q" ] && [ "$2" = "changes" ]; then
	exit 0
fi
exit 0
EOF
cat > "$BIN/logger" <<'EOF'
#!/bin/sh
echo "$*" >> "$MOCK_LOG_LOG"
exit 0
EOF
chmod +x "$BIN/uci" "$BIN/logger"
export PATH="$BIN:$PATH"
export MOCK_UCI_LOG="$W/uci.log" MOCK_LOG_LOG="$W/logger.log"
printf "config wifi-device 'radio0_band1'\n" > "$W/wireless"
export SBE_WIRELESS_CONFIG="$W/wireless"
export SBE_WIFI_FIX_SH="$TOP/package/sbe1v1k-lite-defaults/files/lib/functions/sbe-wifi-fix.sh"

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

# sbe-wifi-performance clear must also turn off wifi_2g_he40 (HE20 restore).
: > "$MOCK_UCI_LOG"; : > "$MOCK_LOG_LOG"
(
	. "$TOP/package/sbe1v1k-lite-defaults/files/etc/init.d/sbe-wifi-performance"
	apply() { echo applied >> "$MOCK_LOG_LOG"; }
	clear
)
check "perf clear disables wifi_performance" has "$MOCK_UCI_LOG" 'sbe_tuning.tuning.wifi_performance=0'
check "perf clear resets wifi_2g_he40" has "$MOCK_UCI_LOG" 'sbe_tuning.tuning.wifi_2g_he40=0'
check "perf clear commits sbe_tuning" has "$MOCK_UCI_LOG" 'commit sbe_tuning'
check "perf clear calls apply" has "$MOCK_LOG_LOG" 'applied'

# sbe-wifi-guard locks 36-165 to the CN-compatible whitelist.
: > "$MOCK_UCI_LOG"; : > "$MOCK_LOG_LOG"
export MOCK_CH5=36-165
(
	. "$TOP/package/sbe1v1k-lite-defaults/files/etc/init.d/sbe-wifi-guard"
	sync_companions
)
check "wifi guard sets 5GHz whitelist" has "$MOCK_UCI_LOG" 'set wireless.radio0_band1.channels=36-64 149-165'
check "wifi guard commits wireless" has "$MOCK_UCI_LOG" 'commit wireless'
check "wifi guard logs channel lock" has "$MOCK_LOG_LOG" 'locked 5GHz channel list'

# A custom channel whitelist is left untouched.
: > "$MOCK_UCI_LOG"; : > "$MOCK_LOG_LOG"
export MOCK_CH5='36-64 149-165'
(
	. "$TOP/package/sbe1v1k-lite-defaults/files/etc/init.d/sbe-wifi-guard"
	sync_companions
)
check "wifi guard keeps custom channel list" lacks "$MOCK_UCI_LOG" 'set wireless.radio0_band1.channels'

if [ "$fails" -eq 0 ]; then
	echo "config guard mock tests: $total PASS"
	exit 0
fi
echo "config guard mock tests: $((total - fails)) PASS / $fails FAIL"
exit 1
