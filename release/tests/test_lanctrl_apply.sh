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
chmod 700 "$STATE"

# --- mock commands ----------------------------------------------------------
cat > "$BIN/uci" <<'EOF'
#!/bin/sh
case "$*" in
	"-q get network.lan.device") echo "${MOCK_LAN_DEV:-br-lan}" ;;
	"-q get network.wan.device") echo "${MOCK_WAN_DEV:-eth1}" ;;
	"-q get sbe_qos.global.enabled")
		if [ -f "$MOCK_CONFIG_DIR/config/sbe_qos" ] &&
		   grep -qE "option[[:space:]]+enabled[[:space:]]+'1'" "$MOCK_CONFIG_DIR/config/sbe_qos"; then
			echo 1
		else
			exit 1
		fi
		;;
	*) exit 1 ;;
esac
EOF

cat > "$BIN/ip" <<'EOF'
#!/bin/sh
case "$1 $2" in
	"-6 neigh")
		[ -n "${MOCK_IP6_NEIGH:-}" ] && [ -f "$MOCK_IP6_NEIGH" ] && cat "$MOCK_IP6_NEIGH"
		exit 0
		;;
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

# Synthetic ls -ldn for sbe_private_dir(): lets both Git Bash (noacl) and the
# POSIX build host exercise accept/reject branches deterministically. Real
# POSIX 0700/symlink semantics are covered by test_tmp_private.sh real mode.
cat > "$BIN/ls" <<'EOF'
#!/bin/sh
case "$*" in
	"-ldn "*)
		echo "${MOCK_LS_MODE:-drwx------} 2 ${MOCK_OWNER_UID:-$(id -u)} $(id -g) 0 Jan  1 00:00 $2"
		exit 0
		;;
esac
exec /usr/bin/ls "$@" 2>/dev/null || exec /bin/ls "$@"
EOF

chmod +x "$BIN/uci" "$BIN/ip" "$BIN/tc" "$BIN/nft" "$BIN/conntrack" "$BIN/ls"

FAILBIN=$W/failbin
mkdir -p "$FAILBIN"
printf '#!/bin/sh\necho "mock mktemp failed" >&2\nexit 1\n' > "$FAILBIN/mktemp"
chmod +x "$FAILBIN/mktemp"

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

write_qos() {
	cat > "$ETC/config/sbe_qos" <<EOF
config qos 'global'
	option enabled '$1'
EOF
}

cat > "$MOCK/ip6-neigh" <<'EOF'
fdb1:dd1a:e8b1:0:be5f:f4ff:fec9:e0b1 lladdr bc:5f:f4:c9:e0:b1 REACHABLE
fe80::be5f:f4ff:fec9:e0b1 lladdr bc:5f:f4:c9:e0:b1 STALE
fdb1:dd1a:e8b1:0:1111:2222:3333:4444 lladdr 00:11:22:33:44:55 STALE
EOF

run_apply_env() {
	_state=$1
	shift
	env SBE_LANCTRL_STATE_DIR="$_state" \
		SBE_LANCTRL_ETC_DIR="$ETC" \
		SBE_LANCTRL_FUNCTIONS_SH="$MOCK/functions.sh" \
		SBE_LANCTRL_LEASES="$ETC/dhcp.leases" \
		SBE_LANCTRL_ARP="$ETC/arp" \
		SBE_LANCTRL_TC="$BIN/tc" \
		SBE_LANCTRL_IP="$BIN/ip" \
		SBE_LANCTRL_NFT="$BIN/nft" \
		SBE_LANCTRL_CONNTRACK="$BIN/conntrack" \
		SBE_COMMON_SH="$TOP/package/sbe1v1k-lite-defaults/files/lib/functions/sbe-common.sh" \
		MOCK_DIR="$MOCK" MOCK_CONFIG_DIR="$ETC" MOCK_LAN_DEV=br-lan MOCK_WAN_DEV=eth1 \
		MOCK_IP6_NEIGH="$MOCK/ip6-neigh" \
		MOCK_LS_MODE="${MOCK_LS_MODE:-drwx------}" \
		MOCK_OWNER_UID="${MOCK_OWNER_UID:-$(id -u)}" \
		PATH="${TEST_PATH_PREFIX:+$TEST_PATH_PREFIX:}$BIN:$PATH" \
		"$@" "$APPLY"
}
run_apply() {
	run_apply_env "$STATE" "$@"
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
check "first run class 1:12 download" has "$MOCK/tc.log" "class replace dev br-lan parent 1: classid 1:12 htb rate 10000kbit ceil 10000kbit burst 5000 cburst 5000"
check "first run small rate burst floor" has "$MOCK/tc.log" "class replace dev br-lan parent 1: classid 1:11 htb rate 1000kbit ceil 1000kbit burst 1600 cburst 1600"
check "first run upload class 1:12 burst" has "$MOCK/tc.log" "class replace dev eth1 parent 1: classid 1:12 htb rate 10000kbit ceil 10000kbit burst 5000 cburst 5000"
check "first run class 1:11 upload" has "$MOCK/tc.log" "class replace dev eth1 parent 1: classid 1:11 htb rate 1000kbit ceil 1000kbit"
check "first run class 1:12 upload" has "$MOCK/tc.log" "class replace dev eth1 parent 1: classid 1:12 htb rate 10000kbit ceil 10000kbit"
check "download u32 filter" has "$MOCK/tc.log" "u32 match ip dst 192.168.30.141/32 flowid 1:12"
check "upload u32 filter kept" has "$MOCK/tc.log" "u32 match ip src 192.168.30.141/32 flowid 1:12"
check "prio table is in forward hook" has "$MOCK/prio.nft" "type filter hook forward priority -150; policy accept;"
check "prio rule daddr 1:11" has "$MOCK/prio.nft" "ip daddr 192.168.2.15 meta priority set 1:11"
check "prio rule saddr 1:11" has "$MOCK/prio.nft" "ip saddr 192.168.2.15 meta priority set 1:11"
check "prio rule daddr 1:12" has "$MOCK/prio.nft" "ip daddr 192.168.30.141 meta priority set 1:12"
check "prio rule saddr 1:12" has "$MOCK/prio.nft" "ip saddr 192.168.30.141 meta priority set 1:12"
check "download ip6 u32 filter" has "$MOCK/tc.log" "protocol ipv6 parent 1: prio 2 u32 match ip6 dst fdb1:dd1a:e8b1:0:be5f:f4ff:fec9:e0b1/128 flowid 1:12"
check "upload ip6 u32 filter" has "$MOCK/tc.log" "protocol ipv6 parent 1: prio 2 u32 match ip6 src fdb1:dd1a:e8b1:0:be5f:f4ff:fec9:e0b1/128 flowid 1:12"
check "prio rule ip6 daddr 1:12" has "$MOCK/prio.nft" "ip6 daddr fdb1:dd1a:e8b1:0:be5f:f4ff:fec9:e0b1 meta priority set 1:12"
check "prio rule ip6 saddr 1:12" has "$MOCK/prio.nft" "ip6 saddr fdb1:dd1a:e8b1:0:be5f:f4ff:fec9:e0b1 meta priority set 1:12"
check "link-local ip6 skipped in prio" lacks "$MOCK/prio.nft" "fe80:"
check "link-local ip6 skipped in tc" lacks "$MOCK/tc.log" "fe80:"
check "other mac ip6 skipped" lacks "$MOCK/prio.nft" "1111:2222:3333:4444"
check "prio_ips includes ipv6" has "$STATE/sbe_lanctrl_prio_ips" "fdb1:dd1a:e8b1:0:be5f:f4ff:fec9:e0b1"
check "first run flushes ipv6 src" has "$MOCK/conntrack.log" "-D -s fdb1:dd1a:e8b1:0:be5f:f4ff:fec9:e0b1"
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
check "prio_ips updated" sh -c 'grep -qx "192.168.30.141" "$1" && ! grep -q "192.168.2.15" "$1"' _ "$STATE/sbe_lanctrl_prio_ips"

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

# A device that got a new DHCP address must be limited at its live IP, not
# the stale IP stored when the limit was originally saved.
cat > "$ETC/dhcp.leases" <<'EOF'
0 de:ad:be:ef:00:01 192.168.30.77 lease-dev *
EOF
write_conf <<'EOF'
config speed 's3'
	option mac 'DE:AD:BE:EF:00:01'
	option ip '192.168.30.50'
	option enabled '1'
	option download '10'
	option upload '10'
	option blocked '0'
	option time_enabled '0'
EOF
reset_logs
run_apply
check "live lease ip wins for tc" has "$MOCK/tc.log" "u32 match ip dst 192.168.30.77/32 flowid 1:11"
check "stale stored ip not used" lacks "$MOCK/tc.log" "192.168.30.50"
check "live lease ip wins for prio" has "$MOCK/prio.nft" "ip daddr 192.168.30.77 meta priority set 1:11"
rm -f "$ETC/dhcp.leases"

# EX-01 guardrail: invalid stored UCI IP / lease / ARP values must never reach
# generated tc/nft rules; invalid live entries fall back to the stored IP.
rm -f "$ETC/arp"
write_conf <<'EOF'
config speed 's_bad1'
	option mac 'DE:AD:BE:EF:00:11'
	option ip '999.1.1.1'
	option enabled '1'
	option download '10'
	option upload '10'
	option blocked '0'
	option time_enabled '0'

config speed 's_bad2'
	option mac 'DE:AD:BE:EF:00:12'
	option ip 'not-an-ip'
	option enabled '1'
	option download '10'
	option upload '10'
	option blocked '0'
	option time_enabled '0'
EOF
reset_logs
rm -f "$MOCK/prio.nft"
run_apply
check "invalid stored ip skipped for tc" lacks "$MOCK/tc.log" "999.1.1.1"
check "invalid stored text ip skipped for tc" lacks "$MOCK/tc.log" "not-an-ip"
check "invalid stored ip creates no tc class" lacks "$MOCK/tc.log" "class replace"
check "invalid stored ip creates no prio table" lacks "$MOCK/nft.log" "-f "

cat > "$ETC/dhcp.leases" <<'EOF'
0 de:ad:be:ef:00:02 999.168.30.77 lease-dev *
EOF
write_conf <<'EOF'
config speed 's_badlease'
	option mac 'DE:AD:BE:EF:00:02'
	option ip '192.168.30.60'
	option enabled '1'
	option download '10'
	option upload '10'
	option blocked '0'
	option time_enabled '0'
EOF
reset_logs
run_apply
check "invalid lease falls back to stored ip for tc" has "$MOCK/tc.log" "u32 match ip dst 192.168.30.60/32 flowid 1:11"
check "invalid lease ip not used" lacks "$MOCK/tc.log" "999.168.30.77"
check "invalid lease falls back to stored ip for prio" has "$MOCK/prio.nft" "ip daddr 192.168.30.60 meta priority set 1:11"
rm -f "$ETC/dhcp.leases"

cat > "$ETC/arp" <<'EOF'
999.1.1.1 0x1 0x2 de:ad:be:ef:00:03 * br-lan
EOF
write_conf <<'EOF'
config speed 's_badarp'
	option mac 'DE:AD:BE:EF:00:03'
	option ip '192.168.30.61'
	option enabled '1'
	option download '10'
	option upload '10'
	option blocked '0'
	option time_enabled '0'
EOF
reset_logs
run_apply
check "invalid arp falls back to stored ip for tc" has "$MOCK/tc.log" "u32 match ip dst 192.168.30.61/32 flowid 1:11"
check "invalid arp ip not used" lacks "$MOCK/tc.log" "999.1.1.1"
check "invalid arp falls back to stored ip for prio" has "$MOCK/prio.nft" "ip daddr 192.168.30.61 meta priority set 1:11"
rm -f "$ETC/arp"

# PPE hardware QoS enabled: LAN download shaping stays, WAN qdisc is owned by
# sbe-qos, and Lite's old 1:11+ priority table is removed so it cannot clash
# with ppehtb classes 1:10/1:20.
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
write_qos 0
reset_logs
run_apply
check "baseline before QoS creates eth1 htb" has "$MOCK/tc.log" "qdisc add dev eth1 root handle 1: htb default 1"
check "baseline before QoS creates prio table" has "$MOCK/prio.nft" "ip saddr 192.168.30.141 meta priority set 1:11"

write_qos 1
rm -f "$MOCK/qdisc.eth1"   # sbe-qos replaced the WAN htb root with ppehtb
reset_logs
run_apply
check "QoS enabled does not touch WAN qdisc" lacks "$MOCK/tc.log" "dev eth1"
check "QoS enabled removes old prio table" has "$MOCK/nft.log" "delete table inet sbe_lanctrl_prio"
check "QoS enabled drops prio state" test ! -e "$STATE/sbe_lanctrl_prio_ips"
check "QoS enabled drops WAN ownership state" test ! -e "$STATE/sbe_lanctrl_tc_wan"
check "QoS enabled keeps LAN ownership state" has "$STATE/sbe_lanctrl_tc_lan" "br-lan"
check "QoS enabled flushes old marked flows" has "$MOCK/conntrack.log" "-D -s 192.168.30.141"

# Rate change while QoS is active: only br-lan is rebuilt; eth1 is untouched.
write_conf <<'EOF'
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
check "QoS active rate change rebuilds br-lan htb" has "$MOCK/tc.log" "class replace dev br-lan parent 1: classid 1:11 htb rate 20000kbit ceil 20000kbit"
check "QoS active rate change leaves eth1 alone" lacks "$MOCK/tc.log" "dev eth1"
check "QoS active rate change creates no prio table" lacks "$MOCK/nft.log" "-f "

# Idempotent follow-up while QoS stays enabled.
reset_logs
run_apply
check "QoS active second run no tc rebuild" lacks "$MOCK/tc.log" "qdisc add"
check "QoS active second run no tc delete" lacks "$MOCK/tc.log" "qdisc del"
check "QoS active second run no nft reload" lacks "$MOCK/nft.log" "-f "
check "QoS active second run no flow flush" test ! -s "$MOCK/conntrack.log"

# Removing all limits while QoS is enabled must not delete the ppehtb root.
write_conf <<'EOF'
EOF
reset_logs
run_apply
check "QoS active empty config deletes br-lan qdisc" has "$MOCK/tc.log" "qdisc del dev br-lan root"
check "QoS active empty config keeps WAN root" lacks "$MOCK/tc.log" "dev eth1"
check "QoS active empty config clears tc state" test ! -e "$STATE/sbe_lanctrl_tc_hash"

# Turning QoS back off restores WAN upload shaping and priority marking.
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
write_qos 0
rm -f "$MOCK/qdisc.eth1"   # sbe-qos clear removed ppehtb
reset_logs
run_apply
check "QoS disabled restores eth1 htb" has "$MOCK/tc.log" "qdisc add dev eth1 root handle 1: htb default 1"
check "QoS disabled restores upload class" has "$MOCK/tc.log" "class replace dev eth1 parent 1: classid 1:11 htb rate 10000kbit ceil 10000kbit"
check "QoS disabled restores prio rule" has "$MOCK/prio.nft" "ip saddr 192.168.30.141 meta priority set 1:11"

# ---- F9 private state dir / mktemp fail-closed negatives -------------------
run_apply_reject() {
	_state=$1
	shift
	if run_apply_env "$_state" "$@" >/dev/null 2>&1; then
		return 1
	fi
	return 0
}
: > "$MOCK/nft.log"
: > "$MOCK/tc.log"
check "bad mode state dir rejected" run_apply_reject "$STATE" MOCK_LS_MODE=drwxr-xr-x
check "bad owner state dir rejected" run_apply_reject "$STATE" MOCK_OWNER_UID=12345
check "rejected state dir does not run nft" test ! -s "$MOCK/nft.log"

SFILE=$W/state-file
printf 'not-a-dir\n' > "$SFILE"
check "file state path rejected" run_apply_reject "$SFILE"
check "file state path intact" test "$(cat "$SFILE")" = "not-a-dir"

if ln -s "$W" "$W/state-link" 2>/dev/null && [ -L "$W/state-link" ]; then
	check "symlink state path rejected" run_apply_reject "$W/state-link"
else
	echo "SKIP: symlink state path (filesystem does not support symlinks)"
fi
check "own work dirs cleaned after normal runs" test -z "$(ls -d "$STATE"/nft.* 2>/dev/null)"

BEFORE=$(ls -A "$STATE" | sort)
: > "$MOCK/nft.log"
if TEST_PATH_PREFIX="$FAILBIN" run_apply >/dev/null 2>&1; then
	check "mktemp failure exits non-zero" false
else
	check "mktemp failure exits non-zero" true
fi
AFTER=$(ls -A "$STATE" | sort)
check "mktemp failure leaves state dir unchanged" test "$BEFORE" = "$AFTER"
check "mktemp failure does not run nft" test ! -s "$MOCK/nft.log"

if [ "$fails" -eq 0 ]; then
	echo "lanctrl-apply mock tests: $total PASS"
	exit 0
fi
echo "lanctrl-apply mock tests: $((total - fails)) PASS / $fails FAIL"
exit 1
