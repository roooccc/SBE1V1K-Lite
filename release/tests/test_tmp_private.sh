#!/bin/sh
# AUDIT-F9: root-private runtime directory helper tests.
# Default (real) mode requires a POSIX filesystem (0700 + real symlinks) and
# runs on the build host. On non-POSIX Git Bash use TEST_PRIVATE_MOCK=1: it
# injects a mock ls for sbe_private_dir and skips the real symlink/0700 checks.
set -u

TOP=$(cd "$(dirname "$0")/../.." && pwd)
COMMON="$TOP/package/sbe1v1k-lite-defaults/files/lib/functions/sbe-common.sh"
. "$COMMON"

W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT

fails=0
total=0
skipped=0
check() {
	name=$1
	shift
	total=$((total + 1))
	if ! "$@"; then
		fails=$((fails + 1))
		echo "FAIL: $name"
	fi
}
skip() {
	skipped=$((skipped + 1))
	echo "SKIP: $1 (non-POSIX filesystem; verify on build host in real mode)"
}

MOCK=0
if [ "${TEST_PRIVATE_MOCK:-0}" = "1" ]; then
	MOCK=1
else
	( umask 077; mkdir "$W/probe" ) 2>/dev/null || true
	[ "$(ls -ldn "$W/probe" 2>/dev/null | awk '{print $1}')" = "drwx------" ] || {
		echo "FAIL: real mode requires POSIX 0700; use TEST_PRIVATE_MOCK=1 on Git Bash" >&2
		exit 1
	}
fi

if [ "$MOCK" = "1" ]; then
	mkdir -p "$W/mockbin"
	cat > "$W/mockbin/ls" <<'EOF'
#!/bin/sh
case "$*" in
	"-ldn "*)
		echo "${MOCK_LS_MODE:-drwx------} 2 ${MOCK_OWNER_UID:-$(id -u)} $(id -g) 0 Jan  1 00:00 $2"
		exit 0
		;;
esac
exec /usr/bin/ls "$@" 2>/dev/null || exec /bin/ls "$@"
EOF
	chmod +x "$W/mockbin/ls"
	PATH="$W/mockbin:$PATH"
	export PATH
fi

# sbe_run_dir default and override.
unset SBE_RUN_DIR
check "default run dir is /var/run/sbe" test "$(sbe_run_dir)" = "/var/run/sbe"
SBE_RUN_DIR="$W/custom-run"
check "run dir honors SBE_RUN_DIR" test "$(sbe_run_dir)" = "$W/custom-run"
unset SBE_RUN_DIR

not_private_dir() { ! sbe_private_dir "$1"; }

# Missing dir is created with umask 077 and accepted.
D="$W/new-private"
check "missing private dir created" sbe_private_dir "$D"
check "created dir exists" test -d "$D"
if [ "$MOCK" = "1" ]; then
	skip "created dir mode 0700"
else
	check "created dir is 0700" test "$(ls -ldn "$D" | awk '{print $1}')" = "drwx------"
fi
check "existing private dir accepted" sbe_private_dir "$D"

# Regular file must never be followed/replaced.
F="$W/plainfile"
printf 'keep-me\n' > "$F"
check "pre-planted file rejected" not_private_dir "$F"
check "pre-planted file content intact" test "$(cat "$F")" = "keep-me"

# Pre-planted symlink to a directory with a marker must be rejected untouched.
if [ "$MOCK" = "1" ]; then
	skip "pre-planted symlink rejected"
else
	T="$W/symlink-target"
	L="$W/symlink-dir"
	mkdir "$T"
	printf 'marker\n' > "$T/marker"
	ln -s "$T" "$L"
	check "pre-planted symlink rejected" not_private_dir "$L"
	check "symlink target marker intact" test "$(cat "$T/marker")" = "marker"
fi

# Wrong mode 0755 rejected.
D755="$W/dir-755"
mkdir "$D755"
chmod 755 "$D755"
if [ "$MOCK" = "1" ]; then
	MOCK_LS_MODE=drwxr-xr-x
	export MOCK_LS_MODE
	check "0755 dir rejected" not_private_dir "$D755"
	unset MOCK_LS_MODE
else
	check "0755 dir rejected" not_private_dir "$D755"
fi

# Owner mismatch rejected (owner uid != effective uid).
D700="$W/dir-700"
mkdir "$D700"
chmod 700 "$D700"
if [ "$MOCK" = "1" ]; then
	MOCK_OWNER_UID=12345
	export MOCK_OWNER_UID
	check "owner mismatch rejected" not_private_dir "$D700"
	unset MOCK_OWNER_UID
else
	mkdir -p "$W/fakeid"
	REAL_ID=$(command -v id)
	printf '#!/bin/sh\n[ "$1" = "-u" ] && { echo 12345; exit 0; }\nexec "%s" "$@"\n' "$REAL_ID" > "$W/fakeid/id"
	chmod +x "$W/fakeid/id"
	OLD_PATH=$PATH
	PATH="$W/fakeid:$PATH"
	export PATH
	check "owner mismatch rejected" not_private_dir "$D700"
	PATH=$OLD_PATH
	export PATH
fi

# Unsafe paths rejected without creating anything.
check "space path rejected" not_private_dir "$W/bad dir"
check "dotdot path rejected" not_private_dir "$W/a/../b"
check "relative path rejected" not_private_dir "relative/sbe"
check "unsafe paths not created" test ! -e "$W/a"

# Static ordering checks for sbe-qos and sbe-lanctrl-apply fail-closed paths.
line_of() { grep -nF -- "$2" "$1" | head -n 1 | cut -d: -f1; }
QOS="$TOP/package/sbe1v1k-lite-defaults/files/etc/init.d/sbe-qos"
QOS_PRIV=$(line_of "$QOS" 'sbe_private_dir "$base"')
QOS_MKT=$(line_of "$QOS" 'mktemp "$base/sbe_qos.XXXXXX"')
QOS_TRAP=$(line_of "$QOS" "trap 'rm -f")
QOS_NFT=$(line_of "$QOS" 'nft -f "$nft_file"')
check "sbe-qos private dir before mktemp" test -n "$QOS_PRIV" -a -n "$QOS_MKT" -a "$QOS_PRIV" -lt "$QOS_MKT"
check "sbe-qos mktemp fail-closed" sh -c 'sed -n "$1p" "$2" | grep -qF "||"; sed -n "$(( $1 + 1 )),$(( $1 + 3 ))p" "$2" | grep -qF "return 1"' _ "$QOS_MKT" "$QOS"
check "sbe-qos trap after successful mktemp" test -n "$QOS_TRAP" -a "$QOS_MKT" -lt "$QOS_TRAP"
check "sbe-qos nft load after trap" test -n "$QOS_NFT" -a "$QOS_TRAP" -lt "$QOS_NFT"

APPLY="$TOP/package/luci-app-sbe-hardware/root/usr/sbin/sbe-lanctrl-apply"
AP_PRIV=$(line_of "$APPLY" 'sbe_private_dir "$STATE_DIR"')
AP_MKT=$(line_of "$APPLY" 'WORK_DIR=$(mktemp -d "$STATE_DIR/nft.XXXXXX")')
AP_TRAP=$(line_of "$APPLY" "trap '[ -n")
AP_NFT=$(line_of "$APPLY" 'NFT_INIT=$WORK_DIR/')
AP_NFT_F=$(line_of "$APPLY" '$NFT -f "$NFT_INIT"')
check "apply private dir before mktemp" test -n "$AP_PRIV" -a -n "$AP_MKT" -a "$AP_PRIV" -lt "$AP_MKT"
check "apply mktemp fail-closed" sh -c 'sed -n "$1p" "$2" | grep -qF "||"; sed -n "$(( $1 + 1 )),$(( $1 + 4 ))p" "$2" | grep -qF "exit 1"' _ "$AP_MKT" "$APPLY"
check "apply trap after successful mktemp" test -n "$AP_TRAP" -a "$AP_MKT" -lt "$AP_TRAP"
check "apply nft files inside WORK_DIR after trap" test -n "$AP_NFT" -a "$AP_TRAP" -lt "$AP_NFT"
check "apply nft load after WORK_DIR setup" test -n "$AP_NFT_F" -a "$AP_NFT" -lt "$AP_NFT_F"

if [ "$fails" -eq 0 ]; then
	echo "tmp private shell tests: $total PASS, $skipped SKIP"
	exit 0
fi
echo "tmp private shell tests: $((total - fails)) PASS / $fails FAIL, $skipped SKIP"
exit 1
