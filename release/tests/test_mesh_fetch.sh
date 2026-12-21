#!/bin/sh
# Runner for test_mesh_fetch.uc with a mock wget in PATH.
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
mkdir -p "$W/bin"

cat > "$W/bin/wget" <<'EOF'
#!/bin/sh
out=
while [ "$#" -gt 0 ]; do
	case "$1" in
		-O)
			out=$2
			shift 2
			;;
		*)
			shift
			;;
	esac
done
echo invoked >> "$MOCK_WGET_LOG"
if [ -f "$TEST_MESH_DIR/fail-mode" ]; then
	[ -n "$out" ] && : > "$out"
	exit 1
fi
[ -n "$out" ] || exit 1
printf '%s\n' '{"devices":{"aa:bb:cc:dd:ee:ff":{"ip":"192.168.30.5"}}}' > "$out"
exit 0
EOF
chmod +x "$W/bin/wget"

PATH="$W/bin:$PATH" TEST_MESH_DIR="$W" MOCK_WGET_LOG="$W/wget.log" \
	"$UCODE" -L "$LIBDIR" "$TOP/release/tests/test_mesh_fetch.uc"
