#!/bin/sh
# SBE1V1K-Lite: 6 GHz open-AP sanitize (shared by first-boot and runtime).
#
# Only mode=ap interfaces on band 6g (or band 3) with empty or "none"
# encryption become encryption=owe + ieee80211w=2. hostapd rejects an open
# non-RSN BSS on 6 GHz; OWE is the factory default of this band. SAE, OWE,
# PSK, mesh and other modes/bands are left untouched.
sbe_6g_sanitize_open_aps() {
	local tag="${1:-6g}" s dev band enc
	for s in $(uci show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p'); do
		dev=$(uci get wireless.$s.device 2>/dev/null)
		band=$(uci get wireless.$dev.band 2>/dev/null)
		[ "$band" = "6g" ] || [ "$band" = "3" ] || continue
		[ "$(uci get wireless.$s.mode 2>/dev/null)" = "ap" ] || continue
		enc=$(uci get wireless.$s.encryption 2>/dev/null)
		case "$enc" in
			''|none) ;;
			*) continue ;;
		esac
		# encryption=owe is what wifi-scripts parses (wpa=2, auth_type=owe);
		# ieee80211w=2 because 6 GHz requires PMF.
		uci set wireless.$s.encryption='owe'
		uci set wireless.$s.ieee80211w='2'
		uci -q delete wireless.$s.owe
		uci commit wireless
		logger -t 6g-sanitizer "$tag: band $band $s: open AP -> OWE"
	done
}
