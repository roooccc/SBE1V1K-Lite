#!/bin/sh
# SBE1V1K-Lite host-side test suite: shell syntax, ucode syntax, JS syntax,
# pure ucode library unit tests and mock-based API contract tests.
set -u

TOP=$(cd "$(dirname "$0")/../.." && pwd)
cd "$TOP" || exit 1
FAIL=0

say() { echo "[tests] $*"; }
fail() { echo "FAIL $*"; FAIL=$((FAIL + 1)); }

# ---- locate host ucode (build if necessary) --------------------------------
UCODE=${UCODE:-}
if [ -z "$UCODE" ]; then
	for c in staging_dir/hostpkg/bin/ucode staging_dir/host/bin/ucode; do
		if [ -x "$c" ]; then UCODE="$TOP/$c"; break; fi
	done
fi
if [ -z "$UCODE" ] && command -v ucode >/dev/null 2>&1; then
	UCODE=$(command -v ucode)
fi
if [ -z "$UCODE" ] && [ -f Makefile ] && [ -d package/utils/ucode ]; then
	say "building host ucode for tests"
	make package/utils/ucode/host/compile -j"${JOBS:-4}" >/tmp/sbe-ucode-host-build.log 2>&1 || true
	[ -x "$TOP/staging_dir/hostpkg/bin/ucode" ] && UCODE="$TOP/staging_dir/hostpkg/bin/ucode"
fi
if [ -z "$UCODE" ]; then
	echo "FAIL host ucode not available (set UCODE=/path/to/ucode)" >&2
	exit 1
fi
export LD_LIBRARY_PATH="$TOP/staging_dir/hostpkg/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

MOCK="$TOP/release/tests/mock"
LIBDIR="$TOP/package/sbe1v1k-lite-defaults/files/usr/share/ucode"
HWLIB="$TOP/package/luci-app-sbe-hardware/root/usr/share/ucode"
TBOXLIB="$TOP/package/luci-app-sbe-toolbox/root/usr/share/ucode"
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT

# ---- 1. shell syntax (sh -n / bash -n) -------------------------------------
say "shell syntax"
bash -n release/mkrelease.sh release/build.sh release/tests/run.sh || fail "bash -n release scripts"
bash -n feeds/luci/applications/luci-app-package-manager/root/usr/libexec/package-manager-call || fail "bash -n package-manager-call"
for f in release/core-feed.sh release/tests/test_lanctrl_apply.sh \
	 release/tests/test_watchdogs.sh release/tests/test_core_feed.sh \
	 release/tests/test_mesh_fetch.sh release/tests/test_config_guards.sh \
	 release/tests/test_wireless_relay.sh release/tests/test_static_ui.sh \
	 release/tests/test_luci_patch_hygiene.sh \
	 release/tests/test_tmp_private.sh release/tests/test_private_dir.sh \
	 release/tests/test_6g_sanitize.sh release/tests/test_smarthome_pack.sh \
	 release/tests/test_rtl8261n_driver.sh \
	 release/mk-smarthome-pack.sh; do
	sh -n "$f" 2>"$W/sherr" || fail "sh -n $f: $(cat "$W/sherr")"
done
for f in \
	package/luci-app-sbe-hardware/root/usr/sbin/* \
	package/luci-app-sbe-hardware/root/etc/init.d/sbe-lanctrl \
	package/luci-app-sbe-hardware/root/etc/uci-defaults/99-sbe-lanctrl-cron \
	package/sbe1v1k-lite-defaults/files/etc/init.d/* \
	package/sbe1v1k-lite-defaults/files/etc/hotplug.d/iface/* \
	package/sbe1v1k-lite-defaults/files/etc/hotplug.d/ieee80211/* \
	package/sbe1v1k-lite-defaults/files/lib/functions/*.sh \
	package/sbe1v1k-lite-defaults/files/usr/sbin/* \
	package/sbe1v1k-lite-defaults/files/etc/uci-defaults/* \
	package/sbe-pppoe-padt/files/ip-up \
	package/sbe-pppoe-padt/files/ip-down \
	package/sbe-pppoe-padt/files/sbe-pppoe-padt.init \
	target/linux/feeds/ipq95xx/base-files/etc/init.d/* \
	target/linux/feeds/ipq95xx/base-files/etc/hotplug.d/*/* \
	target/linux/feeds/ipq95xx/base-files/etc/uci-defaults/* \
	target/linux/feeds/ipq95xx/base-files/lib/functions/*.sh \
	target/linux/feeds/ipq95xx/base-files/usr/sbin/*; do
	[ -f "$f" ] || continue
	head -n1 "$f" 2>/dev/null | grep -qE '^#!.*/(sh|ash|bash)' || continue
	sh -n "$f" 2>"$W/sherr" || fail "sh -n $f: $(cat "$W/sherr")"
done

# ---- 1b. target base-files scripts must be executable ----------------------
say "target script modes"
for f in \
	target/linux/feeds/ipq95xx/base-files/etc/init.d/* \
	target/linux/feeds/ipq95xx/base-files/etc/hotplug.d/*/* \
	target/linux/feeds/ipq95xx/base-files/usr/sbin/*; do
	[ -f "$f" ] || continue
	head -n1 "$f" 2>/dev/null | grep -q '^#!' || continue
	[ -x "$f" ] || fail "target script not executable: $f"
done

# ---- 2. ucode syntax (compile with mock uci + shared lib) ------------------
say "ucode syntax"
for f in \
	package/luci-app-sbe-hardware/root/usr/libexec/sbe-home.uc \
	package/luci-app-sbe-hardware/root/usr/libexec/sbe-lanctrl.uc \
	package/luci-app-sbe-hardware/root/usr/sbin/sbe-lanctrl-speed \
	package/sbe1v1k-lite-defaults/files/usr/share/sbe/enrich_clients.uc \
	package/sbe1v1k-lite-defaults/files/usr/share/sbe/sync_leases.uc \
	package/luci-app-sbe-toolbox/root/usr/libexec/rpcd/sbe-toolbox \
	package/luci-app-sbe-toolbox/root/www/cgi-bin/sbe-mesh-sync \
	release/tests/test_mesh_fetch.uc release/tests/test_private_dir.uc \
	release/tests/test_sbetoolbox_qos.uc release/tests/test_sbehome_net.uc; do
	[ -f "$f" ] || continue
	if ! "$UCODE" -L "$MOCK" -L "$LIBDIR" -L "$HWLIB" -L "$TBOXLIB" -c -o "$W/out.uc" "$f" >"$W/ucerr" 2>&1; then
		fail "ucode syntax $f: $(head -n 5 "$W/ucerr" | tr '\n' ' ')"
	fi
done

# ---- 3. JS syntax (required: node/nodejs) ----------------------------------
NODE_BIN=${NODE:-}
if [ -z "$NODE_BIN" ]; then
	for c in node nodejs "$HOME/.local/node/bin/node" "$HOME/.local/bin/node"; do
		if command -v "$c" >/dev/null 2>&1; then NODE_BIN=$(command -v "$c"); break; fi
		if [ -x "$c" ]; then NODE_BIN="$c"; break; fi
	done
fi
if [ -n "$NODE_BIN" ] && [ -x "$NODE_BIN" ]; then
	say "JS syntax"
	for f in \
		package/luci-app-sbe-hardware/htdocs/luci-static/resources/view/sbe-hardware/*.js \
		package/luci-app-sbe-hardware/htdocs/luci-static/resources/sbelite/*.js \
		package/luci-app-sbe-toolbox/htdocs/luci-static/resources/view/sbetoolbox/*.js \
		package/luci-app-sbe-toolbox/htdocs/luci-static/resources/sbetoolbox/ui.js; do
		[ -f "$f" ] || continue
		if ! "$NODE_BIN" -e "const fs=require('fs'); const s=fs.readFileSync(process.argv[1],'utf8'); try { new Function(s); } catch (e) { console.error(e.message); process.exit(1); }" "$f" >"$W/jserr" 2>&1; then
			fail "JS syntax $f: $(head -n 3 "$W/jserr" | tr '\n' ' ')"
		fi
	done
	VALIDATION_JS=feeds/luci/modules/luci-base/htdocs/luci-static/resources/validation.js
	NETWORK_JS=feeds/luci/modules/luci-base/htdocs/luci-static/resources/network.js
	if [ -f "$VALIDATION_JS" ] && [ -f "$NETWORK_JS" ]; then
		say "frontend validation behavior"
		if ! "$NODE_BIN" release/tests/test_frontend_validation.js "$VALIDATION_JS" "$NETWORK_JS" \
			package/luci-app-sbe-hardware/htdocs/luci-static/resources/sbelite/common.js >"$W/jsvalid" 2>&1; then
			fail "test_frontend_validation.js: $(head -n 5 "$W/jsvalid" | tr '\n' ' ')"
		fi
	fi
	say "toolbox ui behavior"
	if ! "$NODE_BIN" release/tests/test_toolbox_ui.js \
		package/luci-app-sbe-toolbox/htdocs/luci-static/resources/sbetoolbox/ui.js >"$W/toolboxui" 2>&1; then
		fail "test_toolbox_ui.js: $(head -n 5 "$W/toolboxui" | tr '\n' ' ')"
	fi
	say "luci patch behavior"
	if ! "$NODE_BIN" release/tests/test_luci_patches.js >"$W/lucipatch" 2>&1; then
		fail "test_luci_patches.js: $(head -n 5 "$W/lucipatch" | tr '\n' ' ')"
	fi
else
	fail "JS syntax check requires node (install nodejs or set NODE=/path/to/node)"
fi

# ---- 3b. static UI contract tests ------------------------------------------
say "static UI contract tests"
if ! sh release/tests/test_static_ui.sh; then
	fail "test_static_ui.sh"
fi

# ---- 3b2. luci feed patch hygiene guard (AUDIT-F8) --------------------------
say "luci feed patch hygiene"
if ! sh release/tests/test_luci_patch_hygiene.sh; then
	fail "test_luci_patch_hygiene.sh"
fi

# ---- 3b3. sync_homekit YAML tests (AUDIT-F10) -------------------------------
if command -v python3 >/dev/null 2>&1 && python3 -c 'import yaml' >/dev/null 2>&1; then
	say "sync_homekit yaml tests"
	if ! python3 release/tests/test_sync_homekit.py >"$W/homekitpy" 2>&1; then
		fail "test_sync_homekit.py: $(head -n 5 "$W/homekitpy" | tr '\n' ' ')"
	fi
fi

# ---- 3b4. sbe-bt flash pty tests (AUDIT-F11) --------------------------------
say "sbe-bt flash pty tests"
sbe_bt_hs=${SBE_BT_HANDSHAKE:-}
sbe_bt_sx_bin=$(command -v "${SBE_BT_SX:-sx}" 2>/dev/null || true)
if command -v python3 >/dev/null 2>&1 && python3 -c 'import pty' >/dev/null 2>&1 && \
   [ -n "$sbe_bt_hs" ] && [ -x "$sbe_bt_hs" ] && [ -n "$sbe_bt_sx_bin" ] && [ -x "$sbe_bt_sx_bin" ]; then
	if ! SBE_BT_HANDSHAKE="$sbe_bt_hs" SBE_BT_SX="$sbe_bt_sx_bin" python3 release/tests/test_sbe_bt_flash.py; then
		fail "test_sbe_bt_flash.py"
	fi
else
	say "skip test_sbe_bt_flash.py (needs python3 with pty, SBE_BT_HANDSHAKE, SBE_BT_SX/sx)"
fi

# ---- 3c. shellcheck --------------------------------------------------------
say "shellcheck"
if ! command -v shellcheck >/dev/null 2>&1; then
	fail "shellcheck not installed (install shellcheck for host tests)"
else
	for f in \
		release/clean-feed-patched-packages.sh \
		package/sbe1v1k-lite-defaults/files/lib/functions/sbe-common.sh \
		package/sbe1v1k-lite-defaults/files/lib/functions/sbe-wifi-fix.sh \
		package/sbe1v1k-lite-defaults/files/lib/functions/sbe-6g-sanitize.sh \
		package/sbe1v1k-lite-defaults/files/etc/init.d/sbe-wifi-performance \
		package/sbe1v1k-lite-defaults/files/etc/init.d/sbe-wifi-guard \
		package/luci-app-sbe-hardware/root/usr/sbin/sbe-lanctrl-apply \
		target/linux/feeds/ipq95xx/base-files/usr/sbin/sbe-wan-txwatch \
		target/linux/feeds/ipq95xx/base-files/usr/sbin/sbe-wifi-watchdog \
		target/linux/feeds/ipq95xx/base-files/etc/init.d/sbe-10g-offload \
		target/linux/feeds/ipq95xx/base-files/etc/hotplug.d/iface/30-sbe-offload \
		target/linux/feeds/ipq95xx/base-files/etc/hotplug.d/iface/31-sbe-wan-tso; do
		[ -f "$f" ] || continue
		if ! shellcheck -s dash -x -S warning -e SC1090,SC1091,SC2034 "$f" >"$W/scheck" 2>&1; then
			fail "shellcheck $f: $(grep -m1 'SC[0-9]' "$W/scheck" | tr '\n' ' ')"
		fi
	done
fi

# ---- 4. ucode unit tests ---------------------------------------------------
say "sbelite unit tests"
if ! "$UCODE" -L "$LIBDIR" release/tests/test_sbelite.uc; then
	fail "test_sbelite.uc"
fi

# ---- 4b. lanctrl speed helper tests ---------------------------------------
say "sbelanctrl speed unit tests"
if ! "$UCODE" -L "$HWLIB" release/tests/test_sbelanctrl_speed.uc; then
	fail "test_sbelanctrl_speed.uc"
fi

# ---- 4c. toolbox mesh/roaming status tests (AUDIT-F7) ----------------------
say "sbetoolbox mesh/roaming status tests"
rm -f "$W"/ubus-*.json
if ! PATH="$MOCK/bin:$PATH" TEST_UBUS_FIXTURE_DIR="$W" SBE_RUN_DIR="$W/sbe-run" \
     "$UCODE" -L "$MOCK" -L "$LIBDIR" -L "$HWLIB" -L "$TBOXLIB" release/tests/test_sbetoolbox_mesh.uc; then
	fail "test_sbetoolbox_mesh.uc"
fi

# ---- 4c2. toolbox qos qdisc stats tests (AUDIT-F14) ------------------------
say "sbetoolbox qos stats tests"
rm -f "$W/qos-tc.json" "$W/qos-cmd.log" "$W/qos-uci.json"
if ! TEST_QOS_TC_JSON_FILE="$W/qos-tc.json" TEST_QOS_CMD_LOG="$W/qos-cmd.log" \
     TEST_UCI_STATE="$W/qos-uci.json" SBE_RUN_DIR="$W/sbe-run" \
     PATH="$MOCK/bin:$PATH" \
     "$UCODE" -L "$TOP/release/tests/mock_qos" -L "$MOCK" -L "$LIBDIR" -L "$HWLIB" -L "$TBOXLIB" release/tests/test_sbetoolbox_qos.uc; then
	fail "test_sbetoolbox_qos.uc"
fi

# ---- 4c3. home network feed rewrite tests (AUDIT-F15) ----------------------
say "sbehome net feed tests"
if ! TEST_WORK_DIR="$W" TEST_UCI_STATE="$W/home-net-uci.json" SBE_RUN_DIR="$W/sbe-run" \
     "$UCODE" -L "$MOCK" -L "$LIBDIR" -L "$HWLIB" release/tests/test_sbehome_net.uc; then
	fail "test_sbehome_net.uc"
fi

# ---- 4d. private runtime dir / rollback tests (AUDIT-F9) -------------------
say "tmp private shell tests"
if ! sh release/tests/test_tmp_private.sh; then
	fail "test_tmp_private.sh"
fi

say "ucode private dir tests"
if ! UCODE="$UCODE" LIBDIR="$LIBDIR" sh release/tests/test_private_dir.sh; then
	fail "test_private_dir.sh"
fi

# ---- 5. mock API tests -----------------------------------------------------
say "sbe-home / sbe-lanctrl mock API tests"
rm -f "$W/uci-state.json"
rm -f "$W/dhcp.leases" "$W/arp" "$W/speeds.json"
if ! TEST_UCI_STATE="$W/uci-state.json" \
     TEST_WORK_DIR="$W" \
     SBE_RUN_DIR="$W/sbe-run" \
     SBE_LANCTRL_LEASES_FILE="$W/dhcp.leases" \
     SBE_LANCTRL_ARP_FILE="$W/arp" \
     SBE_LANCTRL_SPEED_FILE="$W/speeds.json" \
     TEST_UCODE="$UCODE" TEST_MOCK="$MOCK" TEST_LIB="$LIBDIR" TEST_HWLIB="$HWLIB" \
     TEST_HOME="$TOP/package/luci-app-sbe-hardware/root/usr/libexec/sbe-home.uc" \
     TEST_LAN="$TOP/package/luci-app-sbe-hardware/root/usr/libexec/sbe-lanctrl.uc" \
     "$UCODE" -L "$MOCK" -L "$LIBDIR" -L "$HWLIB" release/tests/test_api_mock.uc; then
	fail "test_api_mock.uc"
fi

# ---- 5b. shell / sync regression tests -------------------------------------
say "sbe-lanctrl-apply mock tests"
if ! sh release/tests/test_lanctrl_apply.sh; then
	fail "test_lanctrl_apply.sh"
fi

say "watchdog mock tests"
if ! sh release/tests/test_watchdogs.sh; then
	fail "test_watchdogs.sh"
fi

say "config guard mock tests"
if ! sh release/tests/test_config_guards.sh; then
	fail "test_config_guards.sh"
fi

say "RTL8261N PHY driver static tests"
if ! sh release/tests/test_rtl8261n_driver.sh; then
	fail "test_rtl8261n_driver.sh"
fi

say "6G sanitize shared rule tests"
if ! sh release/tests/test_6g_sanitize.sh; then
	fail "test_6g_sanitize.sh"
fi

say "wireless relay mock tests"
if ! sh release/tests/test_wireless_relay.sh; then
	fail "test_wireless_relay.sh"
fi

say "core feed pruning mock tests"
if ! sh release/tests/test_core_feed.sh; then
	fail "test_core_feed.sh"
fi

say "mesh sync fetch mock tests"
if ! UCODE="$UCODE" LIBDIR="$LIBDIR" sh release/tests/test_mesh_fetch.sh; then
	fail "test_mesh_fetch.sh"
fi

say "smart-home upload mock tests"
if ! sh release/tests/test_smarthome_upload.sh; then
	fail "test_smarthome_upload.sh"
fi

say "smart-home offline pack + deployment tests"
if ! sh release/tests/test_smarthome_pack.sh; then
	fail "test_smarthome_pack.sh"
fi

# ---- 6. native package manager IPv4 preference ------------------------------
say "package-manager-call IPv4 preference"
PM="$TOP/feeds/luci/applications/luci-app-package-manager/root/usr/libexec/package-manager-call"
if [ -f "$PM" ]; then
	pmw="$W/pm-ipv4"
	mkdir -p "$pmw/bin" "$pmw/ipv4-bin"
	cat > "$pmw/jshn.sh" <<'EOF'
json_init() { _json="{"; }
json_add_int() { _json="$_json\"$1\":$2,"; }
json_add_string() { _json="$_json\"$1\":\"$2\","; }
json_dump() { printf '%s}\n' "${_json%,}"; }
EOF
	cat > "$pmw/bin/uci" <<'EOF'
#!/bin/sh
[ "${TEST_IPV4:-0}" = 1 ] && echo 1 || echo 0
EOF
	cat > "$pmw/bin/opkg" <<'EOF'
#!/bin/sh
echo "OPKG_PATH=$PATH"
EOF
	printf '#!/bin/sh\nexit 0\n' > "$pmw/bin/flock"
	printf '#!/bin/sh\nexit 0\n' > "$pmw/ipv4-bin/wget"
	chmod +x "$pmw/bin/uci" "$pmw/bin/opkg" "$pmw/bin/flock" "$pmw/ipv4-bin/wget"
	sed -e "s#/usr/share/libubox/jshn.sh#$pmw/jshn.sh#g" \
	    -e "s#/usr/bin/apk#$pmw/no-apk#g" \
	    -e "s#/usr/libexec/istore/ipv4-bin#$pmw/ipv4-bin#g" \
	    -e "s#/tmp/ipkg#$pmw/ipkg#g" "$PM" > "$pmw/pm-call.sh"
	if ! TEST_IPV4=1 PATH="$pmw/bin:$PATH" bash "$pmw/pm-call.sh" update > "$pmw/on.out" 2>&1 ||
	   ! grep -q "OPKG_PATH=$pmw/ipv4-bin:" "$pmw/on.out"; then
		fail "package-manager-call should prepend ipv4-bin when istore.ipv4=1: $(head -c 200 "$pmw/on.out" | tr '\n' ' ')"
	fi
	if ! TEST_IPV4=0 PATH="$pmw/bin:$PATH" bash "$pmw/pm-call.sh" update > "$pmw/off.out" 2>&1 ||
	   grep -q "OPKG_PATH=$pmw/ipv4-bin" "$pmw/off.out"; then
		fail "package-manager-call should keep PATH when istore.ipv4=0: $(head -c 200 "$pmw/off.out" | tr '\n' ' ')"
	fi
else
	fail "missing $PM"
fi

if [ "$FAIL" = 0 ]; then
	say "ALL TESTS PASSED"
	exit 0
fi
say "$FAIL TEST GROUP(S) FAILED"
exit 1
