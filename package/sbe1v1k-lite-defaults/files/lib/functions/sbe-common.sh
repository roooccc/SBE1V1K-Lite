#!/bin/sh
# Shared shell helpers for SBE1V1K-Lite boot/network scripts.
# Installed to /lib/functions/sbe-common.sh.

# Resolve the configured WAN physical device (defaults to eth1).
sbe_wan_device() {
	local dev
	dev=$(uci -q get network.wan.device 2>/dev/null || true)
	[ -n "$dev" ] || dev=$(uci -q get network.wan.ifname 2>/dev/null || true)
	dev=${dev%% *}
	case "$dev" in
		eth[0-9]*) ;;
		*) dev=eth1 ;;
	esac
	printf '%s\n' "$dev"
}

# Resolve the WAN L3 device (e.g. pppoe-wan) when netifd reports it.
sbe_wan_l3_device() {
	local dev=""
	if command -v ubus >/dev/null 2>&1 && command -v jsonfilter >/dev/null 2>&1; then
		dev=$(ubus call network.interface.wan status 2>/dev/null | jsonfilter -e '@.l3_device' 2>/dev/null || true)
	fi
	[ -n "$dev" ] || dev=$(sbe_wan_device)
	printf '%s\n' "$dev"
}

# List existing physical Ethernet netdevs (eth0, eth1, ...).
sbe_eth_devices() {
	local d
	for d in /sys/class/net/eth*; do
		[ -e "$d" ] && printf '%s\n' "${d##*/}"
	done
}

# Root-private runtime directory (per boot, on tmpfs); SBE_RUN_DIR is a test
# override only.
sbe_run_dir() {
	printf '%s\n' "${SBE_RUN_DIR:-/var/run/sbe}"
}

# sbe_private_dir <dir>: succeed only when <dir> is a real directory (not a
# symlink), owned by the current uid, with mode 0700. Create a missing dir
# with umask 077; refuse pre-planted files/symlinks/wrong owners instead of
# following them.
sbe_private_dir() {
	local d=${1:-} st mode owner owner_check
	case "$d" in
		/*) ;;
		*) return 1 ;;
	esac
	case "$d" in
		*[!A-Za-z0-9_./-]*|*/../*|*/..|../*) return 1 ;;
	esac
	if [ -L "$d" ]; then
		return 1
	fi
	if [ ! -e "$d" ]; then
		( umask 077; mkdir "$d" ) 2>/dev/null || return 1
	fi
	[ -L "$d" ] && return 1
	[ -d "$d" ] || return 1
	st=$(ls -ldn "$d" 2>/dev/null) || return 1
	mode=${st%% *}
	owner=$(printf '%s\n' "$st" | awk '{print $3}')
	owner_check=$(id -u 2>/dev/null) || return 1
	[ -n "$owner_check" ] || return 1
	[ "$mode" = "drwx------" ] || return 1
	[ "$owner" = "$owner_check" ] || return 1
	return 0
}

# sbe_reboot_allowed <marker> <log-tag>
# Rate-limited (6h) durable reboot guard shared by the WAN/Wi-Fi watchdogs.
# Returns 0 when a reboot may proceed (and persists the timestamp), 1 otherwise.
sbe_reboot_allowed() {
	local marker=$1 tag=$2 now last tmp
	now=$(date +%s)
	last=0
	if [ -e "$marker" ] && ! read -r last < "$marker"; then
		logger -t "$tag" -p daemon.err "reboot suppressed: cannot read $marker"
		return 1
	fi
	# Fail closed if the wall clock looks unset, went backwards, or the marker
	# is malformed. Never reboot unless the new timestamp is durable.
	case "$now:$last" in
		*[!0-9:]*|:*|*:|0*|*:0?*)
			logger -t "$tag" -p daemon.err "reboot suppressed: invalid clock or marker"
			return 1 ;;
	esac
	if [ "${#now}" -gt 12 ] || [ "${#last}" -gt 12 ] ||
		[ "$now" -lt 1704067200 ] || [ "$last" -gt "$now" ]; then
		logger -t "$tag" -p daemon.err "reboot suppressed: clock unset or behind $marker"
		return 1
	fi
	if [ "$((now - last))" -lt 21600 ]; then
		logger -t "$tag" -p daemon.err "reboot suppressed: rate-limited (6 h)"
		return 1
	fi
	if ! tmp=$(mktemp "$marker.XXXXXX"); then
		logger -t "$tag" -p daemon.err "reboot suppressed: cannot create $marker"
		return 1
	fi
	if ! (printf '%s\n' "$now" > "$tmp" && mv -f "$tmp" "$marker" && sync); then
		rm -f "$tmp"
		logger -t "$tag" -p daemon.err "reboot suppressed: cannot persist $marker"
		return 1
	fi
	return 0
}
