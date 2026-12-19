#!/bin/sh
# Mock regression tests for sbe-lanctrl-apply (tc/htb + nft priority rules).
set -u

TOP=$(cd "$(dirname "$0")/../.." && pwd)
APPLY="$TOP/package/luci-app-sbe-hardware/root/usr/sbin/sbe-lanctrl-apply"
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT

MOCK=$W/mock
STATE=$W/state
ETC=$W/etc
BIN=$W/bin
mkdir -p "$MOCK" "$STATE" "$ETC/config" "$BIN"

# --- mock commands ----------------------------------------------------------
cat > "$BIN/uci" <<'EOF'
#!/bin/sh
case "$*" in
	"-q get network.lan.device") echo "${MOCK_LAN_DEV:-br-lan}" ;;
	"-q get network.wan.device") echo "${MOCK_WAN_DEV:-eth1}" ;;
	*) exit 1 ;;
esac
EOF

cat > "$BIN/ip" <<'EOF'
#!/bin/sh
case "$1 $2" in
	"route show") echo "default via 192.168.30.1 dev ${MOCK_WAN_DEV:-eth1} proto static" ;;
	"link show") exit 0 ;;
esac
exit 0
EOF

cat > "$BIN/tc" <<'EOF'
#!/bin/sh
echo "$*" >> "$MOCK_DIR/tc.log"
case "$1 $2" in
	"qdisc show")
		[ -f "$MOCK_DIR/qdisc.$4" ] && echo "qdisc htb 1: root"
		;;
	"qdisc add")
		: > "$MOCK_DIR/qdisc.$4"
		;;
	"qdisc del")
		rm -f "$MOCK_DIR/qdisc.$4"
		;;
esac
exit 0
EOF

cat > "$BIN/nft" <<'EOF'
#!/bin/sh
echo "$*" >> "$MOCK_DIR/nft.log"
if [ "$1" = "-f" ]; then
	f=$2
	if grep -q 'sbe_lanctrl_prio' "$f" 2>/dev/null; then
		cp "$f" "$MOCK_DIR/prio.nft"
		: > "$MOCK_DIR/table.sbe_lanctrl_prio"
	fi
	if grep -q 'table inet sbe_lanctrl {' "$f" 2>/dev/null; then
		: > "$MOCK_DIR/table.sbe_lanctrl"
	fi
	exit 0
fi
if [ "$1" = "delete" ] && [ "$2" = "table" ] && [ "$3" = "inet" ]; then
	rm -f "$MOCK_DIR/table.$4"
	exit 0
fi
if [ "$1" = "list" ] && [ "$2" = "table" ] && [ "$3" = "inet" ]; then
	[ -f "$MOCK_DIR/table.$4" ]
	exit $?
fi
if [ "$1" = "list" ] && [ "$2" = "chain" ] && [ "$3" = "inet" ]; then
	[ -f "$MOCK_DIR/table.$4" ]
	exit $?
fi
exit 0
EOF

cat > "$BIN/conntrack" <<'EOF'
#!/bin/sh
echo "$*" >> "$MOCK_DIR/conntrack.log"
exit 0
EOF

chmod +x "$BIN/uci" "$BIN/ip" "$BIN/tc" "$BIN/nft" "$BIN/conntrack"

# Minimal /lib/functions.sh equivalents for the UCI fixture in $ETC/config.
cat > "$MOCK/functions.sh" <<'EOF'
config_load() {
	CFG="$MOCK_CONFIG_DIR/config/$1"
}
config_foreach() {
	_cb=$1
	_typ=$2
	[ -f "$CFG" ] || return 0
	for _s in $(awk -v t="$_typ" '$1 == "config" && $2 == t {
		v = $3; gsub(/^['\''"]|['\''"]$/, "", v); print v }' "$CFG"); do
		$_cb "$_s"
	done
}
config_get() {
	_var=$1
	_sec=$2
	_opt=$3
	_val=$(awk -v s="$_sec" -v o="$_opt" '
		$1 == "config" {
			v = $3; gsub(/^['\''"]|['\''"]$/, "", v)
			insec = (v == s)
			next
		}
		insec && $1 == "option" && $2 == o {
			v = $0
			sub(/^[ \t]*option[ \t]+[^ \t]+[ \t]+/, "", v)
			gsub(/^['\''"]|['\''"]$/, "", v)
			print v
			exit
		}' "$CFG")
	eval "$_var=\$_val"
}
EOF

write_conf() {
	cat > "$ETC/config/sbe_lanctrl"
}

run_apply() {
	SBE_LANCTRL_STATE_DIR="$STATE" \
	SBE_LANCTRL_ETC_DIR="$ETC" \
	SBE_LANCTRL_FUNCTIONS_SH="$MOCK/functions.sh" \
	SBE_LANCTRL_TC="$BIN/tc" \
	SBE_LANCTRL_IP="$BIN/ip" \
	SBE_LANCTRL_NFT="$BIN/nft" \
	SBE_LANCTRL_CONNTRACK="$BIN/conntrack" \
	MOCK_DIR="$MOCK" MOCK_CONFIG_DIR="$ETC" MOCK_LAN_DEV=br-lan MOCK_WAN_DEV=eth1 \
	PATH="$BIN:$PATH" "$APPLY"
}
reset_logs() {
	: > "$MOCK/tc.log"
	: > "$MOCK/nft.log"
	: > "$MOCK/conntrack.log"
}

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

# First config: 192.168.2.15 = 1/1, 192.168.30.141 = 10/10.
write_conf <<'EOF'
config speed 's1'
	option mac 'BE:E8:BD:82:90:93'
	option ip '192.168.2.15'
	option enabled '1'
	option download '1'
	option upload '1'
	option blocked '0'
	option time_enabled '0'

config speed 's2'
	option mac 'BC:5F:F4:C9:E0:B1'
	option ip '192.168.30.141'
	option enabled '1'
	option download '10'
	option upload '10'
	option blocked '0'
	option time_enabled '0'
EOF
reset_logs
run_apply

check "first run creates htb on br-lan" has "$MOCK/tc.log" "qdisc add dev br-lan root handle 1: htb default 1"
check "first run creates htb on eth1" has "$MOCK/tc.log" "qdisc add dev eth1 root handle 1: htb default 1"
check "first run class 1:11 download" has "$MOCK/tc.log" "class replace dev br-lan parent 1: classid 1:11 htb rate 1000kbit ceil 1000kbit"
check "first run class 1:12 download" has "$MOCK/tc.log" "class replace dev br-lan parent 1: classid 1:12 htb rate 10000kbit ceil 10000kbit"
check "first run class 1:11 upload" has "$MOCK/tc.log" "class replace dev eth1 parent 1: classid 1:11 htb rate 1000kbit ceil 1000kbit"
check "first run class 1:12 upload" has "$MOCK/tc.log" "class replace dev eth1 parent 1: classid 1:12 htb rate 10000kbit ceil 10000kbit"
check "download u32 filter" has "$MOCK/tc.log" "u32 match ip dst 192.168.30.141/32 flowid 1:12"
check "upload u32 filter kept" has "$MOCK/tc.log" "u32 match ip src 192.168.30.141/32 flowid 1:12"
check "prio table is in forward hook" has "$MOCK/prio.nft" "type filter hook forward priority -150; policy accept;"
check "prio rule daddr 1:11" has "$MOCK/prio.nft" "ip daddr 192.168.2.15 meta priority set 1:11"
check "prio rule saddr 1:11" has "$MOCK/prio.nft" "ip saddr 192.168.2.15 meta priority set 1:11"
check "prio rule daddr 1:12" has "$MOCK/prio.nft" "ip daddr 192.168.30.141 meta priority set 1:12"
check "prio rule saddr 1:12" has "$MOCK/prio.nft" "ip saddr 192.168.30.141 meta priority set 1:12"
check "first run flushes 192.168.2.15 src" has "$MOCK/conntrack.log" "-D -s 192.168.2.15"
check "first run flushes 192.168.2.15 dst" has "$MOCK/conntrack.log" "-D -d 192.168.2.15"
check "first run flushes 192.168.30.141 src" has "$MOCK/conntrack.log" "-D -s 192.168.30.141"
check "first run flushes 192.168.30.141 dst" has "$MOCK/conntrack.log" "-D -d 192.168.30.141"
check "prio_ips written" has "$STATE/sbe_lanctrl_prio_ips" "192.168.30.141"
check "temp files removed" test ! -e "$STATE/sbe_lanctrl_prio.nft"

# Second run must be idempotent: presence checks only, no flush.
reset_logs
run_apply
check "second run no tc add/del" lacks "$MOCK/tc.log" "qdisc add"
check "second run no tc delete" lacks "$MOCK/tc.log" "qdisc del"
check "second run no nft reload" lacks "$MOCK/nft.log" "-f "
check "second run no conntrack flush" test ! -s "$MOCK/conntrack.log"

# Rate-only change: rebuild tc classes but keep prio table and live flows.
write_conf <<'EOF'
config speed 's1'
	option mac 'BE:E8:BD:82:90:93'
	option ip '192.168.2.15'
	option enabled '1'
	option download '1'
	option upload '1'
	option blocked '0'
	option time_enabled '0'

config speed 's2'
	option mac 'BC:5F:F4:C9:E0:B1'
	option ip '192.168.30.141'
	option enabled '1'
	option download '20'
	option upload '5'
	option blocked '0'
	option time_enabled '0'
EOF
reset_logs
run_apply
check "rate change updates download class" has "$MOCK/tc.log" "class replace dev br-lan parent 1: classid 1:12 htb rate 20000kbit ceil 20000kbit"
check "rate change updates upload class" has "$MOCK/tc.log" "class replace dev eth1 parent 1: classid 1:12 htb rate 5000kbit ceil 5000kbit"
check "rate change keeps prio table" lacks "$MOCK/nft.log" "-f "
check "rate change does not flush flows" test ! -s "$MOCK/conntrack.log"

# Removing the first client renumbers the remaining one (1:12 -> 1:11) and
# must reload the priority table and flush both old and new IPs.
write_conf <<'EOF'
config speed 's2'
	option mac 'BC:5F:F4:C9:E0:B1'
	option ip '192.168.30.141'
	option enabled '1'
	option download '10'
	option upload '10'
	option blocked '0'
	option time_enabled '0'
EOF
reset_logs
run_apply
check "renumbered client gets 1:11" has "$MOCK/tc.log" "class replace dev eth1 parent 1: classid 1:11 htb rate 10000kbit ceil 10000kbit"
check "renumbered prio rule uses 1:11" has "$MOCK/prio.nft" "ip saddr 192.168.30.141 meta priority set 1:11"
check "old prio rule removed" lacks "$MOCK/prio.nft" "192.168.2.15"
check "removed client flushed src" has "$MOCK/conntrack.log" "-D -s 192.168.2.15"
check "removed client flushed dst" has "$MOCK/conntrack.log" "-D -d 192.168.2.15"
check "remaining client flushed src" has "$MOCK/conntrack.log" "-D -s 192.168.30.141"
check "prio_ips updated" test "$(cat "$STATE/sbe_lanctrl_prio_ips")" = "192.168.30.141"

# Upload-only limit: only saddr priority rule, no br-lan shaping class.
write_conf <<'EOF'
config speed 's2'
	option mac 'BC:5F:F4:C9:E0:B1'
	option ip '192.168.30.141'
	option enabled '1'
	option download '0'
	option upload '10'
	option blocked '0'
	option time_enabled '0'
EOF
reset_logs
run_apply
check "upload-only keeps saddr prio" has "$MOCK/prio.nft" "ip saddr 192.168.30.141 meta priority set 1:11"
check "upload-only drops daddr prio" lacks "$MOCK/prio.nft" "ip daddr 192.168.30.141"
check "upload-only no download class" lacks "$MOCK/tc.log" "class replace dev br-lan parent 1: classid 1:11"
check "upload-only upload class" has "$MOCK/tc.log" "class replace dev eth1 parent 1: classid 1:11 htb rate 10000kbit ceil 10000kbit"

# Removing all limits cleans tc, prio table, state and flushes old client.
write_conf <<'EOF'
EOF
reset_logs
run_apply
check "empty config deletes br-lan qdisc" has "$MOCK/tc.log" "qdisc del dev br-lan root"
check "empty config deletes eth1 qdisc" has "$MOCK/tc.log" "qdisc del dev eth1 root"
check "empty config deletes prio table" has "$MOCK/nft.log" "delete table inet sbe_lanctrl_prio"
check "empty config flushes old client" has "$MOCK/conntrack.log" "-D -s 192.168.30.141"
check "empty config removes prio state" test ! -e "$STATE/sbe_lanctrl_prio_ips"
check "empty config removes tc state" test ! -e "$STATE/sbe_lanctrl_tc_hash"

if [ "$fails" -eq 0 ]; then
	echo "lanctrl-apply mock tests: $total PASS"
	exit 0
fi
echo "lanctrl-apply mock tests: $((total - fails)) PASS / $fails FAIL"
exit 1
