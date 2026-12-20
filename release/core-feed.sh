#!/bin/sh
# Stage the signed target package feed for the image's file:// opkg source.
# Payloads for packages already installed in the image are omitted: the
# signed Packages index still advertises them, and the opkg status database
# already satisfies dependencies on those packages. This removes ~5.6 MB of
# already-compressed ipks from the read-only rootfs.
# Payloads for packages that cannot be used by this Lite build (removed
# hardware/features and removed QCA offload extras) are omitted as well.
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

# Packages intentionally absent from SBE1V1K-Lite: no USB/ATA/storage FS,
# audio, VPN/tunnel stack, or the removed QCA MACsec/telemetry/tunnel
# managers. The signed Packages index stays intact; no kept feed package
# depends on these payloads.
is_unavailable() {
	case "$1" in
		kmod-usb*)
			return 0 ;;
		kmod-fs-btrfs|kmod-fs-ntfs|kmod-fs-vfat|kmod-fs-msdos|kmod-ata-*|kmod-scsi-core|kmod-nls-*|kmod-lib-raid6|kmod-lib-xor)
			return 0 ;;
		kmod-sound-*|kmod-ac97)
			return 0 ;;
		kmod-ipsec*|kmod-ipt-ipsec|kmod-ip6-tunnel|kmod-sit|kmod-gre*|kmod-vxlan|kmod-l2tp*|kmod-pppol2tp|kmod-pptp|kmod-iptunnel*|kmod-udptunnel*|kmod-mppe|kmod-bonding)
			return 0 ;;
		kmod-qca-nss-macsec|kmod-nss-udp-st-drv|kmod-emesh-sp|kmod-qca-nss-ppe-vxlanmgr|kmod-qca-sdc-drv|kmod-qca-sac-drv|kmod-rsrcmgr-netstandby-drv|kmod-qca-nss-ppe-lag-mgr|kmod-qca-nss-ppe-mirror-test|kmod-qca-mmap-telemetry|kmod-qca-nss-ppe-mapt|kmod-qca-nss-ppe-gre-mgr|kmod-qca-nss-ppe-l2tp|kmod-qca-nss-ppe-tunipip6|kmod-telemetry-agent|kmod-bootconfig)
			return 0 ;;
		kmod-nf-ipvs|kmod-zram|kmod-lib-zstd)
			return 0 ;;
	esac
	return 1
}

rm -rf "$CORE_DST"
mkdir -p "$CORE_DST"
cp "$CORE_SRC"/Packages "$CORE_SRC"/Packages.gz "$CORE_SRC"/Packages.sig "$CORE_DST"/

kept=0
pruned=0
dropped=0
kept_bytes=0
pruned_bytes=0
dropped_bytes=0
for f in "$CORE_SRC"/*.ipk; do
	[ -f "$f" ] || continue
	b=${f##*/}
	p=${b%%_*}
	sz=$(wc -c < "$f")
	if grep -qxF -- "$p" "$installed"; then
		pruned=$((pruned + 1))
		pruned_bytes=$((pruned_bytes + sz))
	elif is_unavailable "$p"; then
		dropped=$((dropped + 1))
		dropped_bytes=$((dropped_bytes + sz))
	else
		cp "$f" "$CORE_DST"/
		kept=$((kept + 1))
		kept_bytes=$((kept_bytes + sz))
	fi
done
printf 'offline core feed: %d packages kept (%d KiB), %d installed pruned (%d KiB), %d unavailable pruned (%d KiB)\n' \
	"$kept" "$((kept_bytes / 1024))" "$pruned" "$((pruned_bytes / 1024))" \
	"$dropped" "$((dropped_bytes / 1024))"
