#!/bin/sh
# Runner for test_mesh_fetch.uc with mock curl/sha256sum in PATH.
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

REAL_SHA=$(command -v sha256sum) || {
	echo "FAIL sha256sum not available on host" >&2
	exit 1
}

W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
mkdir -p "$W/bin" "$W/shabin" "$W/failbin" "$W/emptybin"

cat > "$W/bin/curl" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> "$MOCK_CURL_ARGS_LOG"
out=
harg=
while [ "$#" -gt 0 ]; do
	case "$1" in
		-o)
			out=$2
			shift 2
			;;
		-H)
			harg=$2
			shift 2
			;;
		*)
			shift
			;;
	esac
done
echo invoked >> "$MOCK_CURL_LOG"
printf '%s\n' "$harg" >> "$MOCK_CURL_HARG_LOG"
case "$harg" in
	@*)
		hp=${harg#@}
		cat "$hp" >> "$MOCK_CURL_HEADER_LOG" 2>/dev/null || :
		;;
esac
if [ -f "$TEST_MESH_DIR/fail-mode" ]; then
	[ -n "$out" ] && : > "$out"
	exit 1
fi
[ -n "$out" ] || exit 1
printf '%s\n' '{"devices":{"aa:bb:cc:dd:ee:ff":{"ip":"192.168.30.5"}}}' > "$out"
exit 0
EOF
chmod +x "$W/bin/curl"

cat > "$W/shabin/sha256sum" <<EOF
#!/bin/sh
printf '%s\\n' "\$*" >> "\$MOCK_SHA_ARGV_LOG"
tee -a "\$MOCK_SHA_STDIN_LOG" | "$REAL_SHA" "\$@"
EOF
chmod +x "$W/shabin/sha256sum"

cat > "$W/failbin/sha256sum" <<'EOF'
#!/bin/sh
exit 1
EOF
chmod +x "$W/failbin/sha256sum"

PATH="$W/shabin:$W/bin:$PATH" \
TEST_MESH_DIR="$W" \
MOCK_CURL_LOG="$W/curl.log" \
MOCK_CURL_ARGS_LOG="$W/curl-args.log" \
MOCK_CURL_HARG_LOG="$W/curl-harg.log" \
MOCK_CURL_HEADER_LOG="$W/curl-header.log" \
MOCK_SHA_ARGV_LOG="$W/sha-argv.log" \
MOCK_SHA_STDIN_LOG="$W/sha-stdin.log" \
	"$UCODE" -L "$LIBDIR" "$TOP/release/tests/test_mesh_fetch.uc" || exit 1

n=0
while [ "$n" -lt 20 ]; do
	PATH="$W/failbin:$PATH" TEST_MESH_DIR="$W" TEST_MESH_SHA_FAIL=1 \
		"$UCODE" -L "$LIBDIR" "$TOP/release/tests/test_mesh_fetch.uc" || exit 1
	PATH="$W/emptybin" TEST_MESH_DIR="$W" TEST_MESH_SHA_FAIL=1 \
		"$UCODE" -L "$LIBDIR" "$TOP/release/tests/test_mesh_fetch.uc" || exit 1
	n=$((n + 1))
done

# Real write failure (RLIMIT_FSIZE=0) must not return the empty-input SHA-256.
n=0
while [ "$n" -lt 5 ]; do
	TEST_MESH_DIR="$W" TEST_MESH_WRITE_FAIL=1 \
		sh -c 'trap "" XFSZ; ulimit -f 0; exec "$0" -L "$1" "$2"' \
		"$UCODE" "$LIBDIR" "$TOP/release/tests/test_mesh_fetch.uc" || exit 1
	n=$((n + 1))
done
