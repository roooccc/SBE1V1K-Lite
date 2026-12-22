#!/bin/sh
# Build a public-upstream smart-home offline pack for SBE1V1K-Lite (not shipped in firmware).
# Usage (on a Linux host with Docker + internet): ./release/mk-smarthome-pack.sh [output.tar]
# The pack is uploaded from LuCI -> 服务 -> 智能家居中枢 and stored on the router P42 data disk.
set -eu

OUT="${1:-sbe-smarthome-offline-v1.0.tar}"
WORK="$(mktemp -d /tmp/sbe-smarthome-pack.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT

HA_SRC="ghcr.io/home-assistant/home-assistant:stable"
PX_SRC="ghcr.io/elvin-li/esphome-xiaomi-mesh:ble"
HA_IMG="sbe-smarthome/homeassistant:latest"
PX_IMG="sbe-smarthome/ble-proxy:latest"

echo "[1/4] pull/save arm64 images (public upstream)"
docker pull --platform linux/arm64 "$HA_SRC"
docker tag "$HA_SRC" "$HA_IMG"
docker save "$HA_IMG" | gzip -9 > "$WORK/homeassistant.tar.gz"
docker pull --platform linux/arm64 "$PX_SRC"
docker tag "$PX_SRC" "$PX_IMG"
docker save "$PX_IMG" | gzip -9 > "$WORK/ble-proxy.tar.gz"

echo "[2/4] fetch public Home Assistant plugins"
curl -fsSL -o "$WORK/xh.tar.gz" https://github.com/XiaoMi/ha_xiaomi_home/archive/refs/heads/main.tar.gz
mkdir -p "$WORK/plugins"
tar -xzf "$WORK/xh.tar.gz" -C "$WORK"
cp -a "$WORK/ha_xiaomi_home-main/custom_components/xiaomi_home" "$WORK/plugins/"

EXM_URL="$(curl -fsSL https://api.github.com/repos/elvin-li/esphome-xiaomi-mesh/releases/latest 2>/dev/null | grep -oE 'https://[^"]+esphome_xiaomi_mesh-linux-aarch64-musl\.zip' | head -1 || true)"
[ -n "$EXM_URL" ] || EXM_URL="https://github.com/elvin-li/esphome-xiaomi-mesh/releases/download/v1.1.7/esphome_xiaomi_mesh-linux-aarch64-musl.zip"
curl -fsSL -o "$WORK/exm.zip" "$EXM_URL"
mkdir -p "$WORK/exm"
unzip -oq "$WORK/exm.zip" -d "$WORK/exm"
mkdir -p "$WORK/plugins/esphome_xiaomi_mesh"
if [ -d "$WORK/exm/esphome_xiaomi_mesh" ]; then
	cp -a "$WORK/exm/esphome_xiaomi_mesh/." "$WORK/plugins/esphome_xiaomi_mesh/"
else
	cp -a "$WORK/exm/." "$WORK/plugins/esphome_xiaomi_mesh/"
fi
# NOTE: elvin-li/esphome-xiaomi-mesh is source-available, personal non-commercial,
# no-modification (not OSI open source). Confirm its license before redistributing.

echo "[3/4] package plugins + manifest"
tar -C "$WORK/plugins" -czf "$WORK/plugins.tar.gz" .
cat > "$WORK/manifest.json" <<EOF
{
  "name": "sbe-smarthome-offline",
  "marker": "sbe-smarthome",
  "version": "1.0",
  "ha_image": "$HA_IMG",
  "proxy_image": "$PX_IMG",
  "components": ["xiaomi_home", "esphome_xiaomi_mesh"],
  "built_from": ["ghcr.io/home-assistant/home-assistant:stable", "ghcr.io/elvin-li/esphome-xiaomi-mesh:ble", "XiaoMi/ha_xiaomi_home", "elvin-li/esphome-xiaomi-mesh"]
}
EOF

echo "[4/4] create $OUT"
tar -C "$WORK" -cf "$OUT" manifest.json ble-proxy.tar.gz homeassistant.tar.gz plugins.tar.gz
ls -lh "$OUT"
sha256sum "$OUT"
echo "done: upload $OUT from LuCI -> 服务 -> 智能家居中枢"
