#!/bin/sh
# Build a smart-home offline pack for SBE1V1K-Lite (not shipped in firmware).
# Usage (on a Linux host with Docker + internet): ./release/mk-smarthome-pack.sh [--with-exm] [output.tar]
# The pack is uploaded from LuCI -> 服务 -> 智能家居中枢 and stored on the router P42 data disk.
# Default pack: Home Assistant Core + XiaoMi/ha_xiaomi_home (pinned versions, verified hashes).
# --with-exm opts in to elvin-li/esphome-xiaomi-mesh for personal, non-commercial,
# unmodified use on hardware you own; do not redistribute packs containing it.
set -eu

usage() {
	cat <<'EOF'
Usage: ./release/mk-smarthome-pack.sh [--with-exm] [output.tar]

Default pack contains pinned Home Assistant Core (Apache-2.0) and XiaoMi/ha_xiaomi_home
(Xiaomi Home Integration License, non-commercial Home Assistant use only).

  --with-exm   Also include elvin-li/esphome-xiaomi-mesh v1.1.18 (Source-Available
               Personal Non-Commercial No-Derivatives). Personal, non-commercial,
               unmodified self-use on hardware you own only; redistribution is prohibited.
               See the generated NOTICE and the EXM LICENSE included in the pack.
  -h, --help   Show this help.
EOF
}

WITH_EXM=0
OUT=""
for arg in "$@"; do
	case "$arg" in
		--with-exm) WITH_EXM=1 ;;
		-h|--help) usage; exit 0 ;;
		-*) echo "error: unknown option: $arg" >&2; exit 2 ;;
		*)
			[ -z "$OUT" ] || { echo "error: too many arguments" >&2; exit 2; }
			OUT=$arg
			;;
	esac
done
OUT="${OUT:-sbe-smarthome-offline-v1.0.tar}"
OUT_DIR=$(dirname "$OUT")
[ -d "$OUT_DIR" ] || { echo "error: output directory does not exist: $OUT_DIR" >&2; exit 1; }

# Pinned upstream references (update together with NOTICE/ATTRIBUTION.md and tests).
HA_IMAGE="ghcr.io/home-assistant/home-assistant"
HA_INDEX_SHA256="fa89e5dd48140095bf5294949a4c8fdf5fd1bcf25bd2ef5b94638a68a140bbae"
HA_ARM64_SHA256="59973221d31e6d6f1b59212011a7eb3b35b566806b194378e9900c025b35b010"
HA_REF="$HA_IMAGE@sha256:$HA_INDEX_SHA256"
HA_VERSION="2026.12.3"
HA_IMG="sbe-smarthome/homeassistant:latest"

XH_VERSION="v0.5.0"
XH_COMMIT="75b3acb6325a3a8d295688b13904737d6738a6a5"
XH_URL="https://github.com/XiaoMi/ha_xiaomi_home/archive/$XH_COMMIT.tar.gz"
XH_SHA256="972246fda97a9e8fd772f141beb505941647157fe7282b1dfc64d0ffd407600f"
XH_DIR="ha_xiaomi_home-$XH_COMMIT"

EXM_VERSION="v1.1.18"
EXM_COMMIT="a59e6a0cc76aee7df37f83784276e1203c6d76e0"
EXM_IMAGE="ghcr.io/elvin-li/esphome-xiaomi-mesh"
EXM_INDEX_SHA256="aa4f98cee046b055f277944389b3a6c41e6692bbc0fbd8e465a47be3340f08c5"
EXM_REF="$EXM_IMAGE@sha256:$EXM_INDEX_SHA256"
EXM_URL="https://github.com/elvin-li/esphome-xiaomi-mesh/releases/download/$EXM_VERSION/esphome_xiaomi_mesh-linux-aarch64-musl.zip"
EXM_SHA256="d49142d61050e52827e4e0a687bc094621cc21deb976c53d345c006539fb6e3c"
EXM_LICENSE_URL="https://raw.githubusercontent.com/elvin-li/esphome-xiaomi-mesh/$EXM_COMMIT/LICENSE"
EXM_LICENSE_SHA256="763a9f5fe3d00ef399909a93ff985bef87139e43f78845be53bfcf8f290cd789"
PX_IMG="sbe-smarthome/ble-proxy:latest"

die() {
	echo "error: $*" >&2
	exit 1
}

WORK=$(mktemp -d "${TMPDIR:-/tmp}/sbe-smarthome-pack.XXXXXX")
OUT_TMP="$OUT_DIR/.sbe-smarthome-pack.$$.tmp"
cleanup() {
	rm -rf "$WORK"
	[ -z "${OUT_TMP:-}" ] || rm -f "$OUT_TMP"
}
trap cleanup EXIT

fetch_verify() {
	url=$1
	out=$2
	want=$3
	curl -fsSL --retry 2 -o "$out" "$url" || die "download failed: $url"
	got=$(sha256sum "$out") || die "sha256sum failed: $out"
	got=${got%% *}
	[ "$got" = "$want" ] || die "sha256 mismatch: $url (expected $want, got $got)"
}

pull_save() {
	ref=$1
	tag=$2
	out=$3
	docker pull --platform linux/arm64 "$ref" || die "docker pull failed: $ref"
	docker tag "$ref" "$tag" || die "docker tag failed: $ref -> $tag"
	docker save "$tag" > "$WORK/image.tar" || die "docker save failed: $tag"
	gzip -n -9 -c "$WORK/image.tar" > "$out" || die "gzip failed: $out"
	rm -f "$WORK/image.tar"
}

normalize_tree() {
	find "$1" -exec touch -h -d '1970-01-01 00:00:00 UTC' {} + || die "touch failed: $1"
}

tar_gnu() {
	tar --sort=name --mtime='@0' --owner=0 --group=0 --numeric-owner --format=gnu "$@"
}

write_manifest() {
	{
		cat <<EOF
{
  "name": "sbe-smarthome-offline",
  "marker": "sbe-smarthome",
  "version": "1.0",
  "ha_image": "$HA_IMG",
  "proxy_image": "$PX_IMG",
  "components": [
    {
      "name": "home_assistant",
      "version": "$HA_VERSION",
      "source": "$HA_IMAGE:$HA_VERSION",
      "ref": "$HA_REF",
      "digest": "sha256:$HA_INDEX_SHA256",
      "arm64_digest": "sha256:$HA_ARM64_SHA256",
      "license": "Apache-2.0"
    },
    {
      "name": "xiaomi_home",
      "version": "$XH_VERSION",
      "source": "$XH_URL",
      "commit": "$XH_COMMIT",
      "sha256": "$XH_SHA256",
      "path": "custom_components/xiaomi_home",
      "license": "Xiaomi Home Integration License (non-commercial Home Assistant use only)"
    }
EOF
		if [ "$WITH_EXM" = 1 ]; then
			cat <<EOF
    ,
    {
      "name": "esphome_xiaomi_mesh",
      "version": "$EXM_VERSION",
      "source": "$EXM_URL",
      "ref": "$EXM_REF",
      "digest": "sha256:$EXM_INDEX_SHA256",
      "commit": "$EXM_COMMIT",
      "sha256": "$EXM_SHA256",
      "license": "Source-Available Personal Non-Commercial No-Derivatives (personal non-commercial unmodified self-use only; no redistribution)"
    }
EOF
		fi
		cat <<EOF
  ],
  "built_from": [
    "$HA_REF",
    "$XH_URL"
EOF
		if [ "$WITH_EXM" = 1 ]; then
			cat <<EOF
    ,
    "$EXM_REF",
    "$EXM_URL"
EOF
		fi
		cat <<EOF
  ]
}
EOF
	} > "$WORK/manifest.json"
}

write_notice() {
	{
		cat <<EOF
SBE1V1K-Lite smart-home offline pack NOTICE
===========================================
This pack is NOT part of the SBE1V1K-Lite firmware. It is built locally from pinned
upstream artifacts by release/mk-smarthome-pack.sh. Upstream components remain under
their own licenses and copyrights; this repository does not relicense them.

1. Home Assistant Core $HA_VERSION - Apache-2.0
   Source: https://github.com/home-assistant/core (Apache License 2.0)
   Image index: $HA_REF
   Image arm64: sha256:$HA_ARM64_SHA256
   The official unmodified arm64 container image is bundled as homeassistant.tar.gz.

2. Xiaomi Home $XH_VERSION - Xiaomi Home Integration License (non-commercial HA use)
   Source: $XH_URL
   Commit: $XH_COMMIT
   Archive sha256: $XH_SHA256
   License summary: personal, limited, non-exclusive, non-transferable, non-sublicensable,
   royalty-free use to reproduce/use/modify/distribute the integration only for
   non-commercial use of Home Assistant. Redistribution must retain copyright notices,
   disclaimers and a copy of LICENSE.md. Xiaomi trademarks may not be used for promotion.
   The unmodified custom_components/xiaomi_home directory is bundled with its LICENSE.md
   and LegalNotice.md preserved inside custom_components/xiaomi_home/.
   This offline pack is intended for personal non-commercial Home Assistant use only.

3. esphome-xiaomi-mesh $EXM_VERSION - Source-Available Personal Non-Commercial No-Derivatives
   Project: https://github.com/elvin-li/esphome-xiaomi-mesh
   License: https://raw.githubusercontent.com/elvin-li/esphome-xiaomi-mesh/$EXM_COMMIT/LICENSE
   Commit: $EXM_COMMIT
   Image index: $EXM_REF
   Plugin zip: $EXM_URL
   Plugin zip sha256: $EXM_SHA256
   License sha256: $EXM_LICENSE_SHA256
EOF
		if [ "$WITH_EXM" = 1 ]; then
			cat <<EOF
   STATUS: INCLUDED VIA EXPLICIT --with-exm OPT-IN.
   This component is source-available, NOT OSI open source, and its license prohibits
   copying/extracting, modification, repackaging and redistribution without written
   permission. Use this pack only for personal, non-commercial, unmodified self-use on
   hardware you own or control. DO NOT redistribute, publish or commercially use this pack.
   不得再分发、修改或商业使用；仅限个人非商业自有硬件原样自用。
   The official unmodified container image is bundled as ble-proxy.tar.gz; the official
   plugin archive is bundled unmodified under plugins/esphome_xiaomi_mesh/ with its full
   LICENSE text included as plugins/esphome_xiaomi_mesh/LICENSE.
EOF
		else
			cat <<EOF
   STATUS: NOT INCLUDED IN THIS DEFAULT PACK.
   Because of the license restrictions above, the default build excludes both the
   esphome-xiaomi-mesh container image and plugin. Building with --with-exm is an explicit
   opt-in for personal, non-commercial, unmodified self-use on hardware you own; packs
   containing it must not be redistributed.
EOF
		fi
		cat <<'EOF'

This NOTICE and manifest.json record the pinned sources, versions, hashes and license
conclusions. Update release/mk-smarthome-pack.sh constants, ATTRIBUTION.md and tests
together when upgrading upstream components.
EOF
	} > "$WORK/NOTICE"
}

if [ "$WITH_EXM" = 1 ]; then
	echo "WARNING: --with-exm includes elvin-li/esphome-xiaomi-mesh, which is NOT open source and prohibits redistribution/modification/commercial use. Use only for personal, non-commercial, unmodified self-use on hardware you own; see NOTICE and LICENSE in the pack." >&2
fi

echo "[1/5] pull/save pinned arm64 images"
pull_save "$HA_REF" "$HA_IMG" "$WORK/homeassistant.tar.gz"

echo "[2/5] fetch pinned upstream plugin sources"
fetch_verify "$XH_URL" "$WORK/xh.tar.gz" "$XH_SHA256"
mkdir -p "$WORK/xh" "$WORK/plugins"
tar -xzf "$WORK/xh.tar.gz" -C "$WORK/xh" || die "extract failed: $XH_URL"
XH_SRC="$WORK/xh/$XH_DIR"
[ -d "$XH_SRC/custom_components/xiaomi_home" ] || die "missing custom_components/xiaomi_home in $XH_URL"
cp -a "$XH_SRC/custom_components/xiaomi_home" "$WORK/plugins/xiaomi_home" || die "copy xiaomi_home failed"
cp -a "$XH_SRC/LICENSE.md" "$XH_SRC/LegalNotice.md" "$WORK/plugins/xiaomi_home/" || die "copy Xiaomi Home license files failed"

if [ "$WITH_EXM" = 1 ]; then
	echo "[3/5] include EXM image/plugin (explicit opt-in)"
	pull_save "$EXM_REF" "$PX_IMG" "$WORK/ble-proxy.tar.gz"
	fetch_verify "$EXM_URL" "$WORK/exm.zip" "$EXM_SHA256"
	fetch_verify "$EXM_LICENSE_URL" "$WORK/exm-LICENSE" "$EXM_LICENSE_SHA256"
	mkdir -p "$WORK/exm" "$WORK/plugins/esphome_xiaomi_mesh"
	unzip -oq "$WORK/exm.zip" -d "$WORK/exm" || die "unzip failed: $EXM_URL"
	if [ -d "$WORK/exm/esphome_xiaomi_mesh" ]; then
		EXM_SRC="$WORK/exm/esphome_xiaomi_mesh"
	else
		EXM_SRC="$WORK/exm"
	fi
	[ -f "$EXM_SRC/__init__.py" ] || die "missing esphome_xiaomi_mesh/__init__.py in $EXM_URL"
	cp -a "$EXM_SRC/." "$WORK/plugins/esphome_xiaomi_mesh/" || die "copy EXM plugin failed"
	cp "$WORK/exm-LICENSE" "$WORK/plugins/esphome_xiaomi_mesh/LICENSE" || die "copy EXM LICENSE failed"
else
	echo "[3/5] skip EXM image/plugin (default; license-restricted)"
fi

echo "[4/5] package plugins + manifest + NOTICE + SHA256SUMS"
normalize_tree "$WORK/plugins"
tar_gnu -C "$WORK/plugins" -cf "$WORK/plugins.tar" . || die "tar plugins failed"
gzip -n -9 -c "$WORK/plugins.tar" > "$WORK/plugins.tar.gz" || die "gzip plugins failed"
rm -f "$WORK/plugins.tar"
write_manifest
write_notice
(
	cd "$WORK" || exit 1
	if [ "$WITH_EXM" = 1 ]; then
		sha256sum NOTICE manifest.json homeassistant.tar.gz plugins.tar.gz ble-proxy.tar.gz > SHA256SUMS
	else
		sha256sum NOTICE manifest.json homeassistant.tar.gz plugins.tar.gz > SHA256SUMS
	fi
	sha256sum -c --quiet SHA256SUMS
) || die "SHA256SUMS verification failed"

echo "[5/5] create $OUT"
set -- SHA256SUMS NOTICE manifest.json homeassistant.tar.gz plugins.tar.gz
[ "$WITH_EXM" = 1 ] && set -- "$@" ble-proxy.tar.gz
tar_gnu -C "$WORK" -cf "$OUT_TMP" "$@" || die "tar output failed"
tar -tf "$OUT_TMP" >/dev/null 2>&1 || die "output tar self-check failed"
mv -f "$OUT_TMP" "$OUT" || die "move output into place failed"
OUT_TMP=""
sha256sum "$OUT"
size=$(wc -c < "$OUT")
echo "done: $OUT ($size bytes); default pack lacks EXM (license-restricted); upload from LuCI -> 服务 -> 智能家居中枢"
