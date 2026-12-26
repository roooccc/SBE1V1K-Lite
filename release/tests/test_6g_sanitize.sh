#!/bin/sh
# AUDIT-F16: 6 GHz open-AP sanitize shared rule, script wiring and board.d dedupe.
set -u

TOP=$(cd "$(dirname "$0")/../.." && pwd)
SHARED="$TOP/package/sbe1v1k-lite-defaults/files/lib/functions/sbe-6g-sanitize.sh"
O2="$TOP/target/linux/feeds/ipq95xx/base-files/etc/init.d/o2-wifi-sanitize"
FIRST="$TOP/target/linux/feeds/ipq95xx/base-files/etc/uci-defaults/99-6g-sae-sanitizer"
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
BIN=$W/bin
mkdir -p "$BIN"

cat > "$BIN/uci" <<'EOF'
#!/bin/sh
STATE=${MOCK_UCI_STATE:?}
echo "$*" >> "${MOCK_UCI_LOG:-/dev/null}"
[ "${1:-}" = "-q" ] && shift
cmd=${1:-}
shift || true
case "$cmd" in
	show)
		cfg=${1:-}
		[ "$cfg" = "wireless" ] || exit 1
		awk -F'|' -v cfg="$cfg" '
			$1 == "type" { print cfg "." $2 "=" $3 }
			$1 == "opt" { printf "%s.%s.%s=%c%s%c\n", cfg, $2, $3, 39, $4, 39 }
		' "$STATE"
		;;
	get)
		key=${1:-}
		case "$key" in
			wireless.*) ;;
			*) exit 1 ;;
		esac
		rest=${key#wireless.}
		sec=${rest%%.*}
		opt=${rest#*.}
		awk -F'|' -v s="$sec" -v o="$opt" '
			$1 == "opt" && $2 == s && $3 == o { print $4; found = 1 }
			END { exit (found ? 0 : 1) }
		' "$STATE"
		;;
	set)
		expr=${1:-}
		key=${expr%%=*}
		val=${expr#*=}
		val=${val#\'}
		val=${val%\'}
		case "$key" in
			wireless.*) ;;
			*) exit 1 ;;
		esac
		rest=${key#wireless.}
		sec=${rest%%.*}
		opt=${rest#*.}
		awk -F'|' -v OFS='|' -v s="$sec" -v o="$opt" -v v="$val" '
			$1 == "opt" && $2 == s && $3 == o { print $1, $2, $3, v; done = 1; next }
			{ print }
			END { if (!done) print "opt", s, o, v }
		' "$STATE" > "$STATE.tmp" && mv "$STATE.tmp" "$STATE"
		;;
	delete)
		key=${1:-}
		case "$key" in
			wireless.*) ;;
			*) exit 1 ;;
		esac
		rest=${key#wireless.}
		sec=${rest%%.*}
		opt=${rest#*.}
		awk -F'|' -v OFS='|' -v s="$sec" -v o="$opt" '
			$1 == "opt" && $2 == s && $3 == o { next }
			{ print }
		' "$STATE" > "$STATE.tmp" && mv "$STATE.tmp" "$STATE"
		;;
	commit)
		exit 0
		;;
	*)
		exit 1
		;;
esac
EOF

cat > "$BIN/logger" <<'EOF'
#!/bin/sh
echo "$*" >> "${MOCK_LOG_LOG:-/dev/null}"
EOF
chmod +x "$BIN/uci" "$BIN/logger"

export PATH="$BIN:$PATH"
export MOCK_UCI_LOG="$W/uci.log"
export MOCK_LOG_LOG="$W/logger.log"
export MOCK_UCI_STATE="$W/state"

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

get_opt() {
	awk -F'|' -v s="$2" -v o="$3" '
		$1 == "opt" && $2 == s && $3 == o { print $4; found = 1 }
		END { exit (found ? 0 : 1) }
	' "$1"
}
opt_eq() { [ "$(get_opt "$1" "$2" "$3" 2>/dev/null)" = "$4" ]; }
opt_absent() { ! get_opt "$1" "$2" "$3" >/dev/null 2>&1; }
log_has() { grep -qF -- "$1" "$MOCK_LOG_LOG"; }
no_sae_set() { ! grep -q "set wireless.ap_sae" "$MOCK_UCI_LOG"; }

make_state() {
	cat > "$1" <<'EOF'
type|radio6g|wifi-device
opt|radio6g|band|6g
type|radio5g|wifi-device
opt|radio5g|band|5g
type|radio6g_b3|wifi-device
opt|radio6g_b3|band|3
type|ap_open|wifi-iface
opt|ap_open|device|radio6g
opt|ap_open|mode|ap
opt|ap_open|encryption|
opt|ap_open|owe|1
type|ap_none|wifi-iface
opt|ap_none|device|radio6g
opt|ap_none|mode|ap
opt|ap_none|encryption|none
type|ap_sae|wifi-iface
opt|ap_sae|device|radio6g
opt|ap_sae|mode|ap
opt|ap_sae|encryption|sae
opt|ap_sae|key|secret123
opt|ap_sae|ieee80211w|2
type|ap_owe|wifi-iface
opt|ap_owe|device|radio6g
opt|ap_owe|mode|ap
opt|ap_owe|encryption|owe
type|ap_psk|wifi-iface
opt|ap_psk|device|radio6g
opt|ap_psk|mode|ap
opt|ap_psk|encryption|psk2
opt|ap_psk|key|passphrase
type|ap_5g_open|wifi-iface
opt|ap_5g_open|device|radio5g
opt|ap_5g_open|mode|ap
opt|ap_5g_open|encryption|
type|mesh6g|wifi-iface
opt|mesh6g|device|radio6g
opt|mesh6g|mode|mesh
opt|mesh6g|encryption|sae
type|ap_b3_none|wifi-iface
opt|ap_b3_none|device|radio6g_b3
opt|ap_b3_none|mode|ap
opt|ap_b3_none|encryption|none
type|sta6g|wifi-iface
opt|sta6g|device|radio6g
opt|sta6g|mode|sta
opt|sta6g|encryption|
EOF
}

assert_state() {
	label=$1
	st=$2
	tag=$3
	check "$label ap_open encryption" opt_eq "$st" ap_open encryption owe
	check "$label ap_open ieee80211w" opt_eq "$st" ap_open ieee80211w 2
	check "$label ap_open owe deleted" opt_absent "$st" ap_open owe
	check "$label ap_none encryption" opt_eq "$st" ap_none encryption owe
	check "$label ap_none ieee80211w" opt_eq "$st" ap_none ieee80211w 2
	check "$label ap_b3_none encryption" opt_eq "$st" ap_b3_none encryption owe
	check "$label ap_b3_none ieee80211w" opt_eq "$st" ap_b3_none ieee80211w 2
	check "$label ap_sae encryption kept" opt_eq "$st" ap_sae encryption sae
	check "$label ap_sae key kept" opt_eq "$st" ap_sae key secret123
	check "$label ap_sae pmf kept" opt_eq "$st" ap_sae ieee80211w 2
	check "$label ap_owe unchanged" opt_eq "$st" ap_owe encryption owe
	check "$label ap_psk encryption kept" opt_eq "$st" ap_psk encryption psk2
	check "$label ap_psk key kept" opt_eq "$st" ap_psk key passphrase
	check "$label ap_5g_open kept" opt_eq "$st" ap_5g_open encryption ''
	check "$label ap_5g_open no pmf" opt_absent "$st" ap_5g_open ieee80211w
	check "$label mesh encryption kept" opt_eq "$st" mesh6g encryption sae
	check "$label mesh mode kept" opt_eq "$st" mesh6g mode mesh
	check "$label sta kept" opt_eq "$st" sta6g encryption ''
	check "$label commit count" test "$(grep -c '^commit wireless$' "$MOCK_UCI_LOG")" = 3
	check "$label logger count" test "$(grep -c 'open AP -> OWE' "$MOCK_LOG_LOG")" = 3
	check "$label logger tag" log_has "$tag"
	check "$label no sae rewrite" no_sae_set
}

reset_logs() {
	: > "$MOCK_UCI_LOG"
	: > "$MOCK_LOG_LOG"
}

# 1. shared function rule matrix
make_state "$W/state-shared"
export MOCK_UCI_STATE="$W/state-shared"
reset_logs
sh -c '. "$1"; sbe_6g_sanitize_open_aps test' sh "$SHARED" > "$W/shared.out" 2>&1
rc=$?
check "shared function exit 0" test "$rc" = 0
assert_state "shared" "$W/state-shared" "test:"

# 2. first-boot script (99) whole-script execution
make_state "$W/state-first"
export MOCK_UCI_STATE="$W/state-first"
reset_logs
if SBE_6G_SANITIZE_SH="$SHARED" sh "$FIRST" > "$W/first.out" 2>&1; then
	check "first-boot script exit 0" true
else
	check "first-boot script exit 0" false
fi
assert_state "first-boot" "$W/state-first" "first boot:"

# 3. runtime script (o2) real start() wiring (strip rc.common shebang)
sed '1s|^#!/bin/sh /etc/rc.common$|#!/bin/sh|' "$O2" > "$W/o2-wifi-sanitize"
check "o2 copy has plain sh shebang" has "$W/o2-wifi-sanitize" '#!/bin/sh'
make_state "$W/state-runtime"
export MOCK_UCI_STATE="$W/state-runtime"
reset_logs
printf "config wifi-device 'radio6g'\n" > "$W/wireless"
if SBE_6G_SANITIZE_SH="$SHARED" SBE_WIRELESS_CONFIG="$W/wireless" \
   sh -c '. "$1"; start' sh "$W/o2-wifi-sanitize" > "$W/o2.out" 2>&1; then
	check "runtime script exit 0" true
else
	check "runtime script exit 0" false
fi
assert_state "runtime" "$W/state-runtime" "boot pass:"

# runtime guard: missing or empty wireless config leaves everything untouched
make_state "$W/state-guard"
export MOCK_UCI_STATE="$W/state-guard"
cp "$W/state-guard" "$W/state-guard.orig"
reset_logs
SBE_6G_SANITIZE_SH="$SHARED" SBE_WIRELESS_CONFIG="$W/no-such-wireless" \
	sh -c '. "$1"; start' sh "$W/o2-wifi-sanitize" > "$W/guard1.out" 2>&1
rc=$?
check "runtime missing config exit 0" test "$rc" = 0
check "runtime missing config state unchanged" cmp -s "$W/state-guard" "$W/state-guard.orig"
check "runtime missing config no uci calls" test ! -s "$MOCK_UCI_LOG"
check "runtime missing config no logger" test ! -s "$MOCK_LOG_LOG"
: > "$W/empty-wireless"
SBE_6G_SANITIZE_SH="$SHARED" SBE_WIRELESS_CONFIG="$W/empty-wireless" \
	sh -c '. "$1"; start' sh "$W/o2-wifi-sanitize" > "$W/guard2.out" 2>&1
rc=$?
check "runtime empty config exit 0" test "$rc" = 0
check "runtime empty config state unchanged" cmp -s "$W/state-guard" "$W/state-guard.orig"
check "runtime empty config no uci calls" test ! -s "$MOCK_UCI_LOG"

# 4. static wiring and dedupe guards
MK="$TOP/package/sbe1v1k-lite-defaults/Makefile"
B1="$TOP/target/linux/feeds/ipq95xx/base-files/etc/board.d/01_network"
B2="$TOP/target/linux/feeds/ipq95xx/base-files/etc/board.d/02_ipq_board"
check "shared file installed by defaults package" has "$MK" 'sbe-6g-sanitize.sh $(1)/lib/functions/sbe-6g-sanitize.sh'
for f in "$O2" "$FIRST"; do
	check "$(basename "$f") default shared path" has "$f" 'SBE_6G_SANITIZE_SH=${SBE_6G_SANITIZE_SH:-/lib/functions/sbe-6g-sanitize.sh}'
	check "$(basename "$f") sources shared file" has "$f" '. "$SBE_6G_SANITIZE_SH"'
done
check "o2 calls shared function" has "$O2" 'sbe_6g_sanitize_open_aps "boot pass"'
check "o2 wireless config override" has "$O2" 'WIRELESS_CONF=${SBE_WIRELESS_CONFIG:-/etc/config/wireless}'
check "99 calls shared function" has "$FIRST" 'sbe_6g_sanitize_open_aps "first boot"'
check "99 drops sae wildcard rule" lacks "$FIRST" '*sae*'
check "99 drops sae_pwe delete" lacks "$FIRST" 'sae_pwe'
check "board 01_network single askey,sbe1v1k" test "$(grep -c 'askey,sbe1v1k' "$B1")" = 1
check "board 02_ipq_board single askey,sbe1v1k" test "$(grep -c 'askey,sbe1v1k' "$B2")" = 1

if [ "$fails" = 0 ]; then
	echo "6g sanitize tests: $total PASS"
	exit 0
fi
echo "6g sanitize tests: $fails FAIL / $total"
exit 1
