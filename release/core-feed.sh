#!/bin/sh
# Stage the signed target package feed for the image's file:// opkg source.
# Payloads for packages already installed in the image are omitted: the
# signed Packages index still advertises them, and the opkg status database
# already satisfies dependencies on those packages. This removes ~5.6 MB of
# already-compressed ipks from the read-only rootfs.
set -eu

if [ "$#" -ne 3 ]; then
	echo "usage: $0 CORE_SRC TARGET_DIR CORE_DST" >&2
	exit 2
fi
CORE_SRC=$1
TARGET_DIR=$2
CORE_DST=$3
STATUS=$TARGET_DIR/usr/lib/opkg/status

[ -f "$CORE_SRC/Packages.sig" ] || { echo "missing signed package index in $CORE_SRC" >&2; exit 1; }
[ -f "$STATUS" ] || { echo "missing opkg status in $TARGET_DIR" >&2; exit 1; }

installed=$(mktemp "${TMPDIR:-/tmp}/sbe-core-installed.XXXXXX")
trap 'rm -f "$installed"' EXIT
awk '/^Package: /{print $2}' "$STATUS" | sort -u > "$installed"

rm -rf "$CORE_DST"
mkdir -p "$CORE_DST"
cp "$CORE_SRC"/Packages "$CORE_SRC"/Packages.gz "$CORE_SRC"/Packages.sig "$CORE_DST"/

kept=0
pruned=0
kept_bytes=0
pruned_bytes=0
for f in "$CORE_SRC"/*.ipk; do
	[ -f "$f" ] || continue
	b=${f##*/}
	p=${b%%_*}
	sz=$(wc -c < "$f")
	if grep -qxF -- "$p" "$installed"; then
		pruned=$((pruned + 1))
		pruned_bytes=$((pruned_bytes + sz))
	else
		cp "$f" "$CORE_DST"/
		kept=$((kept + 1))
		kept_bytes=$((kept_bytes + sz))
	fi
done
printf 'offline core feed: %d packages kept (%d KiB), %d installed packages pruned (%d KiB)\n' \
	"$kept" "$((kept_bytes / 1024))" "$pruned" "$((pruned_bytes / 1024))"
