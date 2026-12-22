#!/bin/sh
# Shared idempotent wireless config fixups (OWE companions + 5GHz channel list).
# Sourced by factory-wireless-layout, sbe-wifi-guard and 98-sbe-wifi-owe-cleanup.

# Remove legacy hidden OWE-transition companions. Returns 0 if anything changed.
sbe_wifi_fix_owe() {
	local b changed=0
	for b in 0 1; do
		if uci -q get "wireless.owe_radio0_band$b" >/dev/null 2>&1; then
			uci -q delete "wireless.owe_radio0_band$b"
			changed=1
		fi
		if uci -q get "wireless.default_radio0_band$b.owe_transition_ifname" >/dev/null 2>&1; then
			uci -q delete "wireless.default_radio0_band$b.owe_transition_ifname"
			changed=1
		fi
	done
	if [ "$changed" = 1 ]; then
		uci -q commit wireless
		return 0
	fi
	return 1
}

# Lock 5GHz to the CN-compatible whitelist. With "include-empty" (upgrade migration)
# an unset channel list is also initialized. Returns 0 if anything changed.
sbe_wifi_fix_chanlist() {
	local ch
	ch=$(uci -q get wireless.radio0_band1.channels || true)
	if [ "$ch" = "36-165" ] || { [ "${1:-}" = "include-empty" ] && [ -z "$ch" ]; }; then
		uci set wireless.radio0_band1.channels='36-64 149-165'
		uci -q commit wireless
		return 0
	fi
	return 1
}
