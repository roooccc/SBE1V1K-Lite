#!/bin/sh
# Runner for test_private_dir.uc (POSIX host, host ucode).
set -u

TOP=$(cd "$(dirname "$0")/../.." && pwd)
UCODE=${UCODE:-}
if [ -z "$UCODE" ]; then
	for c in staging_dir/hostpkg/bin/ucode staging_dir/host/bin/ucode; do
		if [ -x "$TOP/$c" ]; then UCODE="$TOP/$c"; break; fi
	done
fi
if [ -z "$UCODE" ] && command -v ucode >/dev/null 2>&1; then
	UCODE=$(command -v ucode)
fi
if [ -z "$UCODE" ]; then
	echo "FAIL host ucode not available (set UCODE=/path/to/ucode)" >&2
	exit 1
fi
LIBDIR=${LIBDIR:-$TOP/package/sbe1v1k-lite-defaults/files/usr/share/ucode}
export LD_LIBRARY_PATH="$TOP/staging_dir/hostpkg/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
mkdir -p "$W/config"
printf 'test-config\n' > "$W/config/network"
chmod 700 "$W"

# 1. Normal POSIX run (real 0700 dirs and symlinks).
SBE_RUN_DIR="$W/run" TEST_PRIVATE_DIR="$W" \
	"$UCODE" -L "$LIBDIR" "$TOP/release/tests/test_private_dir.uc" || exit 1

# 2. Owner-mismatch run: fake `id -u` returns 12345 while dirs are owned by
# the test user; run dir and net-rollback are pre-created 0700.
mkdir -p "$W/run-owner/net-rollback"
chmod 700 "$W/run-owner" "$W/run-owner/net-rollback"
mkdir -p "$W/fakeid"
REAL_ID=$(command -v id)
printf '#!/bin/sh\n[ "$1" = "-u" ] && { echo 12345; exit 0; }\nexec "%s" "$@"\n' "$REAL_ID" > "$W/fakeid/id"
chmod +x "$W/fakeid/id"
PATH="$W/fakeid:$PATH" SBE_RUN_DIR="$W/run-owner" TEST_PRIVATE_DIR="$W" TEST_OWNER_MISMATCH=1 \
	"$UCODE" -L "$LIBDIR" "$TOP/release/tests/test_private_dir.uc" || exit 1
