#!/bin/sh
# Mock-host tests for release/mk-smarthome-pack.sh (AUDIT-F13) and no-proxy deployment.
set -u

TOP=$(cd "$(dirname "$0")/../.." && pwd)
SRC="$TOP/release/mk-smarthome-pack.sh"
CTL="$TOP/package/silabs/sbe-smarthome/files/usr/sbin/sbe-smarthome-ctl"
UI="$TOP/package/luci-app-sbe-toolbox/htdocs/luci-static/resources/view/sbetoolbox/smarthome.js"
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT

PASS=0
FAIL=0
TOTAL=0
check() {
	name=$1
	shift
	TOTAL=$((TOTAL + 1))
	if "$@"; then
		PASS=$((PASS + 1))
	else
		FAIL=$((FAIL + 1))
		echo "FAIL: $name"
	fi
}
has() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac; }
lacks() { ! has "$@"; }
eq() { [ "$1" = "$2" ]; }

json_validate() {
	if command -v node >/dev/null 2>&1; then
		node -e 'JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"))' "$1"
	elif command -v python3 >/dev/null 2>&1 && python3 -c 'import json' >/dev/null 2>&1; then
		python3 -c 'import json,sys; json.load(open(sys.argv[1], encoding="utf-8"))' "$1"
	else
		echo "no JSON parser (node/python3)" >&2
		return 1
	fi
}

# ---- static guards ---------------------------------------------------------
check "builder syntax" sh -n "$SRC"
check "ctl syntax" sh -n "$CTL"
check "test syntax" sh -n "$0"
check "builder executable" test -x "$SRC"
check "builder has --with-exm opt-in" grep -q -- '--with-exm' "$SRC"
check "builder pins HA index digest" grep -q 'fa89e5dd48140095bf5294949a4c8fdf5fd1bcf25bd2ef5b94638a68a140bbae' "$SRC"
check "builder pins XH commit archive hash" grep -q '972246fda97a9e8fd772f141beb505941647157fe7282b1dfc64d0ffd407600f' "$SRC"
check "builder pins EXM digest + zip hash + license hash" sh -c 'grep -q "aa4f98cee046b055f277944389b3a6c41e6692bbc0fbd8e465a47be3340f08c5" "$1" && grep -q "d49142d61050e52827e4e0a687bc094621cc21deb976c53d345c006539fb6e3c" "$1" && grep -q "763a9f5fe3d00ef399909a93ff985bef87139e43f78845be53bfcf8f290cd789" "$1"' _ "$SRC"
check "builder has no API/grep JSON parser" sh -c '! grep -q "api.github.com" "$1" && ! grep -q "grep -oE" "$1"' _ "$SRC"
check "builder has no floating refs" sh -c '! grep -q "refs/heads/main" "$1" && ! grep -q ":stable" "$1" && ! grep -q ":ble" "$1"' _ "$SRC"
check "builder verifies sha256 and exits on mismatch" sh -c 'grep -q "sha256 mismatch" "$1" && grep -q "sha256sum" "$1"' _ "$SRC"
check "builder writes NOTICE + manifest + SHA256SUMS" sh -c 'grep -q "NOTICE" "$1" && grep -q "manifest.json" "$1" && grep -q "SHA256SUMS" "$1"' _ "$SRC"
check "builder uses deterministic tar flags and gzip -n" sh -c 'grep -q -- "--sort=name" "$1" && grep -q -- "--mtime" "$1" && grep -q "gzip -n" "$1"' _ "$SRC"
check "builder keeps proxy_image compatibility field" grep -q '"proxy_image": "\$PX_IMG"' "$SRC"
check "ctl probes tar entry for proxy" sh -c 'grep -q "pack_has_entry" "$1" && grep -q "has_proxy" "$1"' _ "$CTL"
check "ctl handles proxy mode without image" grep -q '不含 BLE 代理镜像' "$CTL"
check "UI notes opt-in proxy license boundary" sh -c 'grep -q -- "--with-exm" "$1" && grep -q "许可证" "$1"' _ "$UI"
check "README documents opt-in + license" sh -c 'grep -q -- "--with-exm" "$1" && grep -q "不得再分发" "$1"' _ "$TOP/README.md"
check "ATTRIBUTION documents all three components" sh -c 'grep -q "Home Assistant Core" "$1" && grep -q "Xiaomi Home Integration" "$1" && grep -q "Source-Available Personal Non-Commercial No-Derivatives" "$1"' _ "$TOP/ATTRIBUTION.md"

# ---- build fixtures --------------------------------------------------------
WF=$(mktemp -d)
trap 'rm -rf "$W" "$WF"' EXIT
# Git-for-Windows curl is a native binary and cannot open MSYS /tmp file:// URLs.
case "$(uname -s)" in
	MINGW*|MSYS*|CYGWIN*)
		WURL=$(cygpath -m "$W" 2>/dev/null || printf '%s' "$W")
		case "$WURL" in [A-Za-z]:*) WURL="/$WURL" ;; esac
		;;
	*) WURL=$W ;;
esac
URI_BASE="file://$WURL"

mkdir -p "$W/bin" "$W/failbin" "$W/out" "$W/fixture/xh-src/ha_xiaomi_home-75b3acb6325a3a8d295688b13904737d6738a6a5/custom_components/xiaomi_home" "$W/fixture/exm-contents"

cat > "$W/bin/docker" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> "$DOCKER_LOG"
case "${1:-}" in
	save) printf 'FAKE-IMAGE:%s\n' "${2:-}" ;;
	load) cat >/dev/null ;;
	*) : ;;
esac
exit 0
EOF

cat > "$W/bin/unzip" <<'EOF'
#!/bin/sh
dir=""
while [ $# -gt 0 ]; do
	case "$1" in
		-d) dir=${2:-}; shift 2 ;;
		*) shift ;;
	esac
done
[ -n "$dir" ] || exit 1
mkdir -p "$dir"
cp -a "$EXM_FIXTURE_SRC/." "$dir/"
EOF

cat > "$W/failbin/mv" <<'EOF'
#!/bin/sh
echo "injected mv failure" >&2
exit 1
EOF
chmod +x "$W/bin/docker" "$W/bin/unzip" "$W/failbin/mv"

XH_DIR="$W/fixture/xh-src/ha_xiaomi_home-75b3acb6325a3a8d295688b13904737d6738a6a5"
printf '{\n  "domain": "xiaomi_home",\n  "version": "v0.5.0"\n}\n' > "$XH_DIR/custom_components/xiaomi_home/manifest.json"
printf '"""fixture xiaomi_home"""\n' > "$XH_DIR/custom_components/xiaomi_home/__init__.py"
printf 'Xiaomi Home fixture license\n' > "$XH_DIR/LICENSE.md"
printf 'Xiaomi Home fixture legal notice\n' > "$XH_DIR/LegalNotice.md"
tar -C "$W/fixture/xh-src" -czf "$W/fixture/xh.tar.gz" .
printf 'EXM fixture archive bytes\n' > "$W/fixture/exm.zip"
printf 'EXM fixture license\n' > "$W/fixture/exm-LICENSE"
printf '"""fixture exm plugin"""\n' > "$W/fixture/exm-contents/__init__.py"
printf 'EXM plugin data\n' > "$W/fixture/exm-contents/const.py"
XH_SHA=$(sha256sum "$W/fixture/xh.tar.gz")
XH_SHA=${XH_SHA%% *}
EXM_SHA=$(sha256sum "$W/fixture/exm.zip")
EXM_SHA=${EXM_SHA%% *}
EXM_LIC_SHA=$(sha256sum "$W/fixture/exm-LICENSE")
EXM_LIC_SHA=${EXM_LIC_SHA%% *}

# Preflight self-check that the fixture URL is readable by this host's curl.
check "fixture file URL readable by curl" curl -fsSL -o /dev/null "$URI_BASE/fixture/xh.tar.gz"

sed -e "s#^XH_URL=.*#XH_URL=\"$URI_BASE/fixture/xh.tar.gz\"#" \
    -e "s#^XH_SHA256=.*#XH_SHA256=\"$XH_SHA\"#" \
    -e "s#^EXM_URL=.*#EXM_URL=\"$URI_BASE/fixture/exm.zip\"#" \
    -e "s#^EXM_SHA256=.*#EXM_SHA256=\"$EXM_SHA\"#" \
    -e "s#^EXM_LICENSE_URL=.*#EXM_LICENSE_URL=\"$URI_BASE/fixture/exm-LICENSE\"#" \
    -e "s#^EXM_LICENSE_SHA256=.*#EXM_LICENSE_SHA256=\"$EXM_LIC_SHA\"#" \
    "$SRC" > "$W/build-test.sh"
chmod +x "$W/build-test.sh"

export DOCKER_LOG="$W/docker.log"
export EXM_FIXTURE_SRC="$W/fixture/exm-contents"
: > "$DOCKER_LOG"

# B1. Default build.
if PATH="$W/bin:$PATH" sh "$W/build-test.sh" "$W/out/default.tar" > "$W/out/default.out" 2> "$W/out/default.err"; then
	check "default build exits 0" true
else
	check "default build exits 0" false
	sed 's/^/  default.err: /' "$W/out/default.err" 2>/dev/null | head -n 10
fi
check "default output tar exists" test -s "$W/out/default.tar"
mkdir -p "$W/x-default"
tar -xf "$W/out/default.tar" -C "$W/x-default" 2>/dev/null || true
check "default tar entries" sh -c 'for f in manifest.json NOTICE SHA256SUMS homeassistant.tar.gz plugins.tar.gz; do [ -s "$1/$f" ] || exit 1; done' _ "$W/x-default"
check "default tar has no ble-proxy.tar.gz" test ! -e "$W/x-default/ble-proxy.tar.gz"
check "default manifest valid JSON" json_validate "$W/x-default/manifest.json"
MF="$W/x-default/manifest.json"
check "default manifest keeps proxy_image" grep -q '"proxy_image": "sbe-smarthome/ble-proxy:latest"' "$MF"
check "default manifest has base fields" sh -c 'grep -q "\"marker\": \"sbe-smarthome\"" "$1" && grep -q "\"ha_image\": \"sbe-smarthome/homeassistant:latest\"" "$1" && grep -q "\"name\": \"sbe-smarthome-offline\"" "$1" && grep -q "\"version\": \"1.0\"" "$1"' _ "$MF"
check "default manifest pins HA + Xiaomi Home" sh -c 'grep -q "2026.12.3" "$1" && grep -q "Apache-2.0" "$1" && grep -q "v0.5.0" "$1" && grep -q "$2" "$1" && grep -q "xiaomi_home" "$1"' _ "$MF" "$XH_SHA"
check "default manifest omits EXM component" sh -c '! grep -q "esphome_xiaomi_mesh" "$1"' _ "$MF"
check "default NOTICE records EXM exclusion + licenses" sh -c 'grep -q "NOT INCLUDED IN THIS DEFAULT PACK" "$1" && grep -q "Apache-2.0" "$1" && grep -q "non-commercial" "$1" && grep -q "No-Derivatives" "$1"' _ "$W/x-default/NOTICE"
check "default SHA256SUMS verifies" sh -c 'cd "$1" && sha256sum -c --quiet SHA256SUMS' _ "$W/x-default"
mkdir -p "$W/p-default"
tar -xzf "$W/x-default/plugins.tar.gz" -C "$W/p-default" 2>/dev/null || true
check "default plugins include Xiaomi Home + license files" sh -c '[ -s "$1/xiaomi_home/__init__.py" ] && [ -s "$1/xiaomi_home/LICENSE.md" ] && [ -s "$1/xiaomi_home/LegalNotice.md" ]' _ "$W/p-default"
check "default plugins exclude EXM" test ! -e "$W/p-default/esphome_xiaomi_mesh"
check "default docker pull uses pinned arm64 digest" grep -q 'pull --platform linux/arm64 ghcr.io/home-assistant/home-assistant@sha256:fa89e5dd48140095bf5294949a4c8fdf5fd1bcf25bd2ef5b94638a68a140bbae' "$DOCKER_LOG"
check "default docker log has no floating tag" sh -c '! grep -q ":stable" "$DOCKER_LOG"' _ 

# B2. Deterministic rebuild.
PATH="$W/bin:$PATH" sh "$W/build-test.sh" "$W/out/default2.tar" >/dev/null 2>&1 || true
H1=$(sha256sum "$W/out/default.tar"); H2=$(sha256sum "$W/out/default2.tar")
H1=${H1%% *}
H2=${H2%% *}
check "two default builds are byte-identical" eq "$H1" "$H2"

# B3. Explicit --with-exm opt-in.
: > "$DOCKER_LOG"
if PATH="$W/bin:$PATH" sh "$W/build-test.sh" --with-exm "$W/out/with-exm.tar" > "$W/out/exm.out" 2> "$W/out/exm.err"; then
	check "--with-exm build exits 0" true
else
	check "--with-exm build exits 0" false
	sed 's/^/  exm.err: /' "$W/out/exm.err" 2>/dev/null | head -n 10
fi
check "--with-exm prints license warning" grep -q 'WARNING: --with-exm' "$W/out/exm.err"
mkdir -p "$W/x-exm"
tar -xf "$W/out/with-exm.tar" -C "$W/x-exm" 2>/dev/null || true
check "--with-exm tar contains ble-proxy.tar.gz" test -s "$W/x-exm/ble-proxy.tar.gz"
check "--with-exm manifest valid JSON" json_validate "$W/x-exm/manifest.json"
MFX="$W/x-exm/manifest.json"
check "--with-exm manifest records EXM pinned data" sh -c 'grep -q "esphome_xiaomi_mesh" "$1" && grep -q "aa4f98cee046b055f277944389b3a6c41e6692bbc0fbd8e465a47be3340f08c5" "$1"' _ "$MFX"
check "--with-exm NOTICE states no redistribution/no modification" sh -c 'grep -q "不得再分发" "$1" && grep -q "DO NOT redistribute" "$1" && grep -q "unmodified" "$1"' _ "$W/x-exm/NOTICE"
check "--with-exm SHA256SUMS verifies" sh -c 'cd "$1" && sha256sum -c --quiet SHA256SUMS' _ "$W/x-exm"
mkdir -p "$W/p-exm"
tar -xzf "$W/x-exm/plugins.tar.gz" -C "$W/p-exm" 2>/dev/null || true
check "--with-exm plugins include EXM + LICENSE" sh -c '[ -s "$1/esphome_xiaomi_mesh/__init__.py" ] && [ -s "$1/esphome_xiaomi_mesh/LICENSE" ] && [ -s "$1/xiaomi_home/LICENSE.md" ]' _ "$W/p-exm"
check "--with-exm LICENSE matches fixture" sh -c 'cmp -s "$1/esphome_xiaomi_mesh/LICENSE" "$2"' _ "$W/p-exm" "$W/fixture/exm-LICENSE"
check "--with-exm pulls pinned EXM digest" grep -q 'pull --platform linux/arm64 ghcr.io/elvin-li/esphome-xiaomi-mesh@sha256:aa4f98cee046b055f277944389b3a6c41e6692bbc0fbd8e465a47be3340f08c5' "$DOCKER_LOG"

# B4. Hash mismatch fails closed and leaves an existing output untouched.
sed -e "s#^XH_SHA256=.*#XH_SHA256=\"0000000000000000000000000000000000000000000000000000000000000000\"#" "$W/build-test.sh" > "$W/build-badhash.sh"
printf 'OLD-SENTINEL\n' > "$W/out/bad.tar"
if PATH="$W/bin:$PATH" sh "$W/build-badhash.sh" "$W/out/bad.tar" > "$W/out/bad.out" 2> "$W/out/bad.err"; then
	check "hash mismatch exits non-zero" false
else
	check "hash mismatch exits non-zero" true
fi
check "hash mismatch reports sha256 mismatch" grep -q 'sha256 mismatch' "$W/out/bad.err"
check "hash mismatch preserves old output" eq "$(cat "$W/out/bad.tar")" OLD-SENTINEL
check "hash mismatch leaves no temp file" sh -c '! ls "$1"/.sbe-smarthome-pack.*.tmp >/dev/null 2>&1' _ "$W/out"
check "hash mismatch creates no new output" sh -c '! PATH="$1/bin:$PATH" sh "$2" "$1/out/bad-new.tar" >/dev/null 2>&1 && [ ! -e "$1/out/bad-new.tar" ]' _ "$W" "$W/build-badhash.sh"

# B5. Failure after OUT_TMP is created (injected mv failure) cleans tmp and keeps old output.
printf 'OLD-SENTINEL-MV\n' > "$W/out/mvfail.tar"
if PATH="$W/failbin:$W/bin:$PATH" sh "$W/build-test.sh" "$W/out/mvfail.tar" > "$W/out/mvfail.out" 2> "$W/out/mvfail.err"; then
	check "post-temp mv failure exits non-zero" false
else
	check "post-temp mv failure exits non-zero" true
fi
check "mv failure preserves old output" eq "$(cat "$W/out/mvfail.tar")" OLD-SENTINEL-MV
check "mv failure cleans same-dir temp file" sh -c '! ls "$1"/.sbe-smarthome-pack.*.tmp >/dev/null 2>&1' _ "$W/out"
if PATH="$W/failbin:$W/bin:$PATH" sh "$W/build-test.sh" "$W/out/mvfail-new.tar" >/dev/null 2>&1; then
	check "mv failure without old output exits non-zero" false
else
	check "mv failure without old output exits non-zero" true
fi
check "mv failure without old output leaves no output" test ! -e "$W/out/mvfail-new.tar"
check "mv failure without old output cleans temp" sh -c '! ls "$1"/.sbe-smarthome-pack.*.tmp >/dev/null 2>&1' _ "$W/out"

# B6. CLI guards.
check "unknown option rejected" sh -c '! sh "$1" --nope >/dev/null 2>&1' _ "$SRC"
check "missing output directory rejected" sh -c '! sh "$1" "$2/no-such-dir/out.tar" >/dev/null 2>&1' _ "$SRC" "$W"
HELP_TEXT=$(sh "$SRC" --help 2>&1) || true
check "help documents opt-in and license" sh -c 'case "$1" in *--with-exm*"redistribution is prohibited"*) exit 0 ;; *) exit 1 ;; esac' _ "$HELP_TEXT"

# ---- ctl deployment branches ----------------------------------------------
cat > "$W/bin/docker-ctl" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> "$DOCKER_LOG"
case "${1:-}" in
	load) cat >/dev/null ;;
	inspect) exit 0 ;;
	info) exit 0 ;;
	*) : ;;
esac
exit 0
EOF
cat > "$W/bin/jsonfilter" <<'EOF'
#!/bin/sh
cat >/dev/null
case "$*" in
	*proxy_image*) echo 'sbe-smarthome/ble-proxy:latest' ;;
	*ha_image*) echo 'sbe-smarthome/homeassistant:latest' ;;
esac
exit 0
EOF
cat > "$W/bin/uci" <<'EOF'
#!/bin/sh
exit 0
EOF
cat > "$W/bin/hciconfig" <<'EOF'
#!/bin/sh
exit 0
EOF
cat > "$W/bin/wget" <<'EOF'
#!/bin/sh
exit 0
EOF
cat > "$W/bin/sleep" <<'EOF'
#!/bin/sh
exit 0
EOF
cat > "$W/bin/sbe-bt-init" <<'EOF'
#!/bin/sh
exit 0
EOF
chmod +x "$W/bin/docker-ctl" "$W/bin/jsonfilter" "$W/bin/uci" "$W/bin/hciconfig" "$W/bin/wget" "$W/bin/sleep" "$W/bin/sbe-bt-init"
# Put the docker stub under the name used by the ctl.
cp "$W/bin/docker-ctl" "$W/bin/docker"

sed -e "s#/srv/sbe-data#$W/data#g" \
    -e "s#/proc/mounts#$W/mounts#g" \
    -e "s#/etc/init.d/sbe-bt#$W/bin/sbe-bt-init#g" \
    -e '/^cmd=/,$d' "$CTL" > "$W/ctl-fn.sh"

reset_ctl() {
	rm -rf "$W/data"
	mkdir -p "$W/data"
	: > "$W/data/.sbe-smarthome"
	printf 'dev %s ext4 rw 0 0\n' "$W/data" > "$W/mounts"
	: > "$DOCKER_LOG"
}
load_ctl() {
	. "$W/ctl-fn.sh"
}
cp "$W/out/default.tar" "$W/pack-default-hub.tar"
cp "$W/out/default.tar" "$W/pack-default-proxy.tar"
cp "$W/out/with-exm.tar" "$W/pack-exm-hub.tar"
cp "$W/out/with-exm.tar" "$W/pack-exm-proxy.tar"

export PATH="$W/bin:$PATH"
reset_ctl
load_ctl
if run_deploy_worker hub "$W/pack-default-hub.tar" "" 6053 > "$W/ctl1.out" 2>&1; then
	check "ctl default hub exits 0" true
else
	check "ctl default hub exits 0" false
	sed 's/^/  ctl1.out: /' "$W/ctl1.out" | head -n 5
fi
check "ctl default hub state done" eq "$(cat "$W/data/deploy.state" 2>/dev/null || true)" done
check "ctl default hub logs skip proxy" grep -q '跳过代理容器' "$W/data/deploy.log"
check "ctl default hub runs HA only" sh -c 'grep -q -- "--name homeassistant" "$1" && ! grep -q -- "--name sbe-mesh-ble-proxy" "$1"' _ "$DOCKER_LOG"
check "ctl default hub loads one image" eq "$(grep -cx 'load' "$DOCKER_LOG")" 1
check "ctl default hub extracts Xiaomi Home" test -s "$W/data/homeassistant/config/custom_components/xiaomi_home/__init__.py"
check "ctl default hub removes pack" test ! -e "$W/pack-default-hub.tar"

reset_ctl
if run_deploy_worker proxy "$W/pack-default-proxy.tar" "" 6053 > "$W/ctl2.out" 2>&1; then
	check "ctl default proxy-only rejects pack" false
else
	check "ctl default proxy-only rejects pack" true
fi
check "ctl default proxy-only state error" eq "$(cat "$W/data/deploy.state" 2>/dev/null || true)" error
check "ctl default proxy-only logs missing image" grep -q '不含 BLE 代理镜像' "$W/data/deploy.log"
check "ctl default proxy-only avoids docker side effects" test ! -s "$DOCKER_LOG"

reset_ctl
if run_deploy_worker hub "$W/pack-exm-hub.tar" "" 6053 > "$W/ctl3.out" 2>&1; then
	check "ctl opt-in hub exits 0" true
else
	check "ctl opt-in hub exits 0" false
fi
check "ctl opt-in hub state done" eq "$(cat "$W/data/deploy.state" 2>/dev/null || true)" done
check "ctl opt-in hub loads both images" eq "$(grep -cx 'load' "$DOCKER_LOG")" 2
PX_LINE=$(grep -n -- '--name sbe-mesh-ble-proxy' "$DOCKER_LOG" | head -n 1 | cut -d: -f1)
HA_LINE=$(grep -n -- '--name homeassistant' "$DOCKER_LOG" | head -n 1 | cut -d: -f1)
check "ctl opt-in hub starts proxy before HA" test -n "$PX_LINE" -a -n "$HA_LINE" -a "$PX_LINE" -lt "$HA_LINE"
check "ctl opt-in hub extracts EXM plugin" test -s "$W/data/homeassistant/config/custom_components/esphome_xiaomi_mesh/__init__.py"

reset_ctl
if run_deploy_worker proxy "$W/pack-exm-proxy.tar" "" 6053 > "$W/ctl4.out" 2>&1; then
	check "ctl opt-in proxy-only exits 0" true
else
	check "ctl opt-in proxy-only exits 0" false
fi
check "ctl opt-in proxy-only state done" eq "$(cat "$W/data/deploy.state" 2>/dev/null || true)" done
check "ctl opt-in proxy-only loads one image" eq "$(grep -cx 'load' "$DOCKER_LOG")" 1
check "ctl opt-in proxy-only runs proxy only" sh -c 'grep -q -- "--name sbe-mesh-ble-proxy" "$1" && ! grep -q -- "--name homeassistant" "$1"' _ "$DOCKER_LOG"
check "ctl opt-in proxy-only removes pack" test ! -e "$W/pack-exm-proxy.tar"
check "ctl opt-in proxy-only logs done" grep -q '部署完成' "$W/data/deploy.log"

if [ "$FAIL" -eq 0 ]; then
	echo "smarthome pack tests: $TOTAL PASS"
	exit 0
fi
echo "smarthome pack tests: $((TOTAL - FAIL)) PASS / $FAIL FAIL"
exit 1
