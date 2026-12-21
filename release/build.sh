#!/bin/bash
# Copyright (c) 2026 Orangeyoo <Orangeyoo@50848>
# SBE1V1K release build: clean-tree gate -> pinned feeds -> seed config -> world
# -> image verification -> release artifacts (mainline OpenWrt sysupgrade tar .bin).
#
# Usage: release/build.sh [--allow-dirty] [-j N]
#   Version = git tag on HEAD (v1.0, v1.0-rc1, ...). Untagged/dirty trees are
#   refused unless --allow-dirty (development builds, version gets a -dev-<sha>
#   suffix and the result can never pass release/gate.sh).
# Env: SOURCE_DATE_EPOCH defaults to the HEAD commit time.
set -euo pipefail
cd "$(dirname "$0")/.."
TOP=$PWD
# Non-login build sessions do not always include the user-local bin directory.
PATH="${HOME:-/root}/.local/bin:$PATH"
export PATH
ALLOW_DIRTY=0; JOBS=$(nproc)
while [ $# -gt 0 ]; do
	case "$1" in
		--allow-dirty) ALLOW_DIRTY=1; shift ;;
		-j) JOBS=$2; shift 2 ;;
		*) echo "unknown arg $1" >&2; exit 2 ;;
	esac
done
LOG=$TOP/logs/release; mkdir -p "$LOG"
say() { echo "[build] $*"; }
die() { echo "[build] FAIL: $*" >&2; exit 1; }

# ---- 1. source state -------------------------------------------------------
HEAD=$(git rev-parse HEAD)
dirty=$(git status --porcelain --untracked-files=normal)
tag=$(git describe --exact-match --tags --match 'v*' HEAD 2>/dev/null || true)
if [ -n "$dirty" ] || [ -z "$tag" ]; then
	[ "$ALLOW_DIRTY" = 1 ] || die "tree not releasable (dirty=$( [ -n "$dirty" ] && echo yes || echo no ) tag=${tag:-none}); commit + tag, or pass --allow-dirty"
	VERSION="${tag:-v1.0}"; VERSION="${VERSION#v}-dev-$(git rev-parse --short=9 HEAD)"
	[ -n "$dirty" ] && VERSION="$VERSION-dirty"
else
	VERSION="${tag#v}"
fi
export SOURCE_DATE_EPOCH=${SOURCE_DATE_EPOCH:-$(git log -1 --format=%ct HEAD)}
say "version=$VERSION head=$HEAD epoch=$SOURCE_DATE_EPOCH"

# ---- 2. pinned inputs ------------------------------------------------------
sha256sum -c --quiet release/pins/binaries.sha256 || die "vendored binary differs from release/pins/binaries.sha256"
release/feeds.sh > "$LOG/feeds.log" 2>&1 || die "feeds (see $LOG/feeds.log)"
release/check-feeds.sh || die "feeds not at pinned commits"

# ---- 3. config -------------------------------------------------------------
# Target/package metadata caches do not notice every Makefile change (a
# modified target.mk kept its old DEFAULT_PACKAGES); rebuild them each time.
rm -f tmp/.targetinfo tmp/.config-target.in tmp/info/.targetinfo-*
make prepare-tmpinfo > "$LOG/tmpinfo.log" 2>&1 || die "prepare-tmpinfo"
cp release/config/sbe1v1k.seed .config
printf 'CONFIG_VERSION_NUMBER="%s"\nCONFIG_VERSION_CODE="%s"\n' "$VERSION" "$(git rev-parse --short=9 HEAD)" >> .config
make defconfig > "$LOG/defconfig.log" 2>&1 || die defconfig
release/check-config.sh .config || die "config drift after defconfig"

# ---- 3b. host-side tests ----------------------------------------------------
# Shell/ucode/JS syntax, static UI/config guards, shellcheck, sbelite unit
# tests and mock API contract tests. shellcheck is mandatory so the release
# test record never silently skips it.
say "running host-side tests"
command -v shellcheck >/dev/null 2>&1 || die "shellcheck is required for host-side tests"
release/tests/run.sh > "$LOG/tests.log" 2>&1 || die "tests failed (see $LOG/tests.log)"

# ---- 4. build --------------------------------------------------------------
# Feed packages patched by release/patches/feeds do not notice patch content
# changes in their .prepared/.built stamps (seen 2026-12-20: a new LuCI patch
# for luci-mod-status/luci-app-firewall stayed out of the image until those
# packages were cleaned manually). Clean affected packages whenever a feed's
# patch set or pinned feed commit changes.
say "checking feed patch stamps"
release/clean-feed-patched-packages.sh || die "clean feed packages after release patch change"

# Packages built from a pre-patched tree under qca/src (LOCAL_SRC copied in
# Build/Prepare) are not rebuilt when only that tree changes: a hostapd
# fix in qca/src never reached the image (2026-11-13). Clean them when the
# git tree id of their source dir differs from the last build.
for spec in \
	qca/src/network/services/hostapd:package/feeds/qca_hostapd/hostapd \
	qca/src/mac80211:package/feeds/qca_wlan_open/mac80211 \
	qca/feeds/wlan-open/mac80211/ath.mk:package/feeds/qca_wlan_open/mac80211 \
	qca/feeds/wlan-open/mac80211/wifi-scripts/files:package/feeds/qca_wlan_open/wifi-scripts \
	qca/feeds/nss/clients/qca-nss-ecm/files:package/feeds/qca_nss/qca-nss-ecm \
	package/sbe1v1k-lite-defaults/files:package/sbe1v1k-lite-defaults; do
	src=${spec%%:*}; pkg=${spec#*:}
	id=$(git rev-parse "HEAD:$src")
	stamp="tmp/.sbe-src-$(echo "$src" | tr / _)"
	if [ "$(cat "$stamp" 2>/dev/null)" != "$id" ]; then
		say "$src changed: cleaning $pkg"
		# A clean that fails must stop the build: the stamp below would
		# otherwise stop it from ever being retried, and the stale package
		# would keep shipping.
		make "$pkg/clean" > /dev/null 2>&1 || die "clean $pkg after a change in $src"
		echo "$id" > "$stamp"
	fi
done
# base-files carries the version string; force it so a cached ipk can't lag.
make package/base-files/clean > /dev/null 2>&1 || true
say "bulk download/check-dl skipped; world fetches selected sources on demand"
# BUILD_LOG=1 keeps a per-package log under logs/package/ so a parallel
# failure can be diagnosed afterwards (it does not change the image).
# A parallel world now and then trips over a build race - seen 2026-11-29:
# perl failed in the first pass, ipset in the second, the third went
# through, and every package builds fine. Retry in parallel before falling
# back: the serial retry takes hours.
world=0
for pass in 1 2 3; do
	if make -j"$JOBS" world BUILD_LOG=1 > "$LOG/world.log" 2>&1; then
		world=1
		break
	fi
	say "parallel world failed (pass $pass): $(grep -c 'ERROR: ' "$LOG/world.log") package(s)"
	grep 'ERROR: ' "$LOG/world.log" | sed 's/^ */[build]   /' || true
	cp "$LOG/world.log" "$LOG/world-pass$pass-failed.log"
done
if [ "$world" != 1 ]; then
	say "three parallel passes failed; retrying serially"
	make -j1 world BUILD_LOG=1 > "$LOG/world-j1.log" 2>&1 || die "world (see $LOG/world-j1.log)"
fi

# ---- 4b. offline core feed -------------------------------------------------
# iStore apps depend on target/core packages (block-mount, kmod-*) that exist
# for this build's libc arch (aarch64_cortex-a73_neon-vfpv4) on no public
# server: ipq95xx is not an OpenWrt target and the generated 24.10-SNAPSHOT
# URLs are 404. 96-sbe-environment therefore points opkg at the OpenWrt a53
# generic feeds, which carry no target packages at all, so every such
# dependency failed ("cannot find dependency block-mount", 2026-11-16).
# Ship the target feed this build just produced inside the image and let opkg
# read it over file://; its index is signed with key-build, whose pubkey the
# image already trusts (/etc/opkg/keys/cd23f0494b4f17df).
# The feed only exists once world has built every package, so it is staged
# after the build and the image is re-packed. It goes into TARGET_DIR, which
# Image/mkfs copies verbatim (include/image.mk "$(CP) $(TARGET_DIR_ORIG)
# $(mkfs_cur_target_dir)"), not into $TOPDIR/files: prepare_rootfs is handed
# that directory but its copy never reached the image here (measured
# 2026-11-16, rootfs byte-identical with 318 packages staged). Removing
# root.squashfs is what forces mkfs to run again - target/install alone is a
# no-op because no package changed and make does not track these files.
CORE_SRC=bin/targets/ipq95xx/generic/packages
TARGET_DIR=$(ls -d build_dir/target-*/root-ipq95xx 2>/dev/null | head -1)
KDIR=$(ls -d build_dir/target-*/linux-ipq95xx_generic 2>/dev/null | head -1)
[ -f "$CORE_SRC/Packages.sig" ] || die "no signed target feed in $CORE_SRC"
[ -d "$TARGET_DIR" ] || die "no TARGET_DIR (build_dir/target-*/root-ipq95xx)"
[ -d "$KDIR" ] || die "no KDIR (build_dir/target-*/linux-ipq95xx_generic)"
# Service links: slim defaults keep Tailscale/ZeroTier/Passwall/HAProxy/Docker
# off at boot; Nikki is enabled directly via its package /etc/rc.d link.
# Also scrub files left in build_dir by older local builds / images.
rm -f "$TARGET_DIR"/etc/rc.d/[SK]??tailscale "$TARGET_DIR"/etc/rc.d/[SK]??zerotier \
      "$TARGET_DIR"/etc/rc.d/[SK]??passwall "$TARGET_DIR"/etc/rc.d/[SK]??passwall_server \
      "$TARGET_DIR"/etc/rc.d/[SK]??haproxy "$TARGET_DIR"/etc/rc.d/[SK]??dockerd \
      "$TARGET_DIR"/etc/rc.d/[SK]*sbe-services \
      "$TARGET_DIR"/etc/init.d/sbe-services \
      "$TARGET_DIR"/etc/uci-defaults/99-sbe-services \
      "$TARGET_DIR"/etc/uci-defaults/99-sbe-legacy-cleanup \
      "$TARGET_DIR"/www/luci-static/resources/view/sbe-hardware/services.js
if [ -f "$TARGET_DIR/etc/config/sbe_tuning" ]; then
    sed -i -E '/^[[:space:]]*option (nikki_enabled|openclash_enabled|tailscale_enabled|zerotier_enabled) /d' \
        "$TARGET_DIR/etc/config/sbe_tuning"
fi
CORE_DST=$TARGET_DIR/usr/lib/sbe-core-feed
release/core-feed.sh "$CORE_SRC" "$TARGET_DIR" "$CORE_DST" > "$LOG/core-feed.log" 2>&1 ||
	die "core feed staging (see $LOG/core-feed.log)"
say "$(cat "$LOG/core-feed.log")"
rm -f "$KDIR"/root.squashfs
# Image recipe changes (generic.mk / image/Makefile / scripts/sysupgrade-tar.sh)
# are not tracked by package stamps: drop previous image outputs so the final
# target/install regenerates the mainline sysupgrade tar and FIT artifacts.
rm -f bin/targets/ipq95xx/generic/*-sbe1v1k_lite-squashfs-sysupgrade.bin \
      bin/targets/ipq95xx/generic/*-sbe1v1k_lite-fit-uImage.itb \
      bin/targets/ipq95xx/generic/*-sbe1v1k_lite-initramfs-fit-uImage.itb \
      bin/targets/ipq95xx/generic/*-sbe1v1k_lite.manifest \
      bin/targets/ipq95xx/generic/sha256sums
make -j"$JOBS" target/install > "$LOG/image-refresh.log" 2>&1 ||
	die "image re-assembly (see $LOG/image-refresh.log)"

# ---- 5. artifacts ----------------------------------------------------------
release/mkrelease.sh "$VERSION" || die "artifact verification"
say "OK $VERSION -> $TOP/bin/release/$VERSION"
