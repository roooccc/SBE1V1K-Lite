#!/bin/sh
# Mock tests for release/core-feed.sh (prune already-installed ipk payloads).
set -u

TOP=$(cd "$(dirname "$0")/../.." && pwd)
HELPER="$TOP/release/core-feed.sh"
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT

SRC=$W/src
ROOT=$W/root
DST=$W/root/usr/lib/sbe-core-feed
mkdir -p "$SRC" "$ROOT/usr/lib/opkg"

printf 'Package: kmod-a\nVersion: 1\n\nPackage: libc\nVersion: 2\n\n' > "$ROOT/usr/lib/opkg/status"
printf 'Package: kmod-a\n\nPackage: kmod-usb-core\n' > "$SRC/Packages"
printf 'gz-index\n' > "$SRC/Packages.gz"
printf 'sig\n' > "$SRC/Packages.sig"
# Installed packages (must be pruned from payloads).
printf '%0100d' 0 > "$SRC/kmod-a_6.6-r1_aarch64.ipk"
printf '%0050d' 0 > "$SRC/libc_1.2-r1_aarch64.ipk"
# Packages absent from the image (must stay in the feed).
printf '%0070d' 0 > "$SRC/kmod-b_6.6-r1_aarch64.ipk"
printf '%0030d' 0 > "$SRC/libfoo_1.0-r1_aarch64.ipk"
# Unavailable package (must be pruned from payloads).
printf '%0080d' 0 > "$SRC/kmod-usb-core_6.6-r1_aarch64.ipk"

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

out=$(sh "$HELPER" "$SRC" "$ROOT" "$DST") || { echo "FAIL: helper exited nonzero"; exit 1; }
check "signed Packages copied" cmp -s "$SRC/Packages" "$DST/Packages"
check "Packages.gz copied" cmp -s "$SRC/Packages.gz" "$DST/Packages.gz"
check "Packages.sig copied" cmp -s "$SRC/Packages.sig" "$DST/Packages.sig"
check "installed kmod-a ipk pruned" test ! -e "$DST/kmod-a_6.6-r1_aarch64.ipk"
check "installed libc ipk pruned" test ! -e "$DST/libc_1.2-r1_aarch64.ipk"
check "unavailable kmod-usb-core ipk pruned" test ! -e "$DST/kmod-usb-core_6.6-r1_aarch64.ipk"
check "missing kmod-b ipk kept" cmp -s "$SRC/kmod-b_6.6-r1_aarch64.ipk" "$DST/kmod-b_6.6-r1_aarch64.ipk"
check "missing libfoo ipk kept" cmp -s "$SRC/libfoo_1.0-r1_aarch64.ipk" "$DST/libfoo_1.0-r1_aarch64.ipk"
check "summary reports kept count" sh -c 'case "$1" in *"2 packages kept"*) exit 0 ;; *) exit 1 ;; esac' _ "$out"
check "summary reports installed pruned count" sh -c 'case "$1" in *"2 installed pruned"*) exit 0 ;; *) exit 1 ;; esac' _ "$out"
check "summary reports unavailable pruned count" sh -c 'case "$1" in *"1 unavailable pruned"*) exit 0 ;; *) exit 1 ;; esac' _ "$out"
check "stale dst payloads removed" sh -c '! ls "$1"/*.ipk 2>/dev/null | grep -qE "kmod-a|libc_|kmod-usb-core"' _ "$DST"

# Error paths.
empty=$W/empty
mkdir -p "$empty/usr/lib/opkg"
if sh "$HELPER" "$SRC" "$empty" "$W/out1" >/dev/null 2>&1; then
	check "missing status rejected" false
else
	check "missing status rejected" true
fi
mkdir -p "$W/nosig"
if sh "$HELPER" "$W/nosig" "$ROOT" "$W/out2" >/dev/null 2>&1; then
	check "missing Packages.sig rejected" false
else
	check "missing Packages.sig rejected" true
fi

if [ "$fails" -eq 0 ]; then
	echo "core-feed mock tests: $total PASS"
	exit 0
fi
echo "core-feed mock tests: $((total - fails)) PASS / $fails FAIL"
exit 1
