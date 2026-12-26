'use strict';

// Homepage network wizard commands: PPPoE, DHCP/static WAN, gateway mode, status.
import { readfile, access } from 'fs';
import { trim, as_list, arr_has, valid_ipv4, mask_prefix, prefix_mask,
	parse_json_body, run_cmd, reload_bg, bool_true } from 'sbelite_core';
import { net_rollback_arm } from 'sbelite_core';
import {
	ok, fail, uci_cursor, find_wan_iface, wan_device, ensure_iface,
	dhcp_lan_enabled, set_lan_dhcp, read_auto_dns, clean_dns_list, parse_dns_list
} from 'sbehome_common';

export function cmd_pppoe_get() {
	let c = uci_cursor('network');
	let d = uci_cursor('dhcp');
	let iface = find_wan_iface(c);
	return ok({
		account: trim(c.get('network', iface, 'username') || ''),
		password: trim(c.get('network', iface, 'password') || ''),
		enableLanDhcp: dhcp_lan_enabled(d)
	});
};

export function cmd_pppoe_set(body) {
	let data = parse_json_body(body);
	if (!data)
		return fail('invalid request');
	let account = trim(data.account || '');
	let password = trim(data.password || '');
	if (account == '')
		return fail('宽带账号不能为空');
	if (password == '')
		return fail('宽带密码不能为空');
	let c = uci_cursor('network');
	let d = uci_cursor('dhcp');
	let iface = find_wan_iface(c);
	let dev = wan_device(c, iface);
	ensure_iface(c, iface, dev);
	c.set('network', iface, 'proto', 'pppoe');
	c.set('network', iface, 'username', account);
	c.set('network', iface, 'password', password);
	c.delete('network', iface, 'ipaddr');
	c.delete('network', iface, 'netmask');
	c.delete('network', iface, 'gateway');
	c.delete('network', iface, 'dns');
	let has_dhcp = (data.enableLanDhcp != null);
	let enable_dhcp = has_dhcp && bool_true(data.enableLanDhcp);
	net_rollback_arm([ 'network', 'dhcp' ], 90);
	if (has_dhcp) {
		set_lan_dhcp(d, enable_dhcp);
		d.commit('dhcp');
	}
	c.commit('network');
	reload_bg('/etc/init.d/network reload; /etc/init.d/dnsmasq restart');
	return ok({ rollback: true });
};

export function read_client_config(c) {
	let iface = find_wan_iface(c);
	let wan_proto = trim(c.get('network', iface, 'proto') || 'dhcp');
	if (wan_proto != 'static')
		wan_proto = 'dhcp';
	let peerdns = c.get('network', iface, 'peerdns');
	let manual = (peerdns == '0' || peerdns == 0);
	let list = clean_dns_list(c.get('network', iface, 'dns'));
	if (length(list) == 0 && manual)
		list = read_auto_dns();
	return {
		interfaceName: iface,
		wanProto: wan_proto,
		dnsProto: manual ? 'manual' : 'auto',
		staticIp: trim(c.get('network', iface, 'ipaddr') || ''),
		subnetMask: trim(c.get('network', iface, 'netmask') || '255.255.255.0'),
		gateway: trim(c.get('network', iface, 'gateway') || ''),
		manualDnsIp: list
	};
};

export function cmd_client_get() {
	let c = uci_cursor('network');
	return ok(read_client_config(c));
};

export function cmd_client_set(body) {
	let data = parse_json_body(body);
	if (!data)
		return fail('invalid request');
	let wanProto = trim(data.wanProto || 'dhcp');
	if (wanProto != 'dhcp' && wanProto != 'static')
		return fail('WanProto should be static or dhcp');
	let dnsProto = trim(data.dnsProto || 'auto');
	if (dnsProto != 'auto' && dnsProto != 'manual')
		return fail('invalid dns proto');
	let c = uci_cursor('network');
	let d = uci_cursor('dhcp');
	let iface = find_wan_iface(c);
	let dev = wan_device(c, iface);
	ensure_iface(c, iface, dev);
	c.set('network', iface, 'proto', wanProto);
	if (wanProto == 'static') {
		let sip = trim(data.staticIp || '');
		let mask = trim(data.subnetMask || '');
		let gw = trim(data.gateway || '');
		if (!valid_ipv4(sip))
			return fail('请输入合法的 IP 地址');
		if (mask_prefix(mask) <= 0 || mask_prefix(mask) > 30)
			return fail('请输入合法的子网掩码');
		if (gw != '' && !valid_ipv4(gw))
			return fail('请输入合法的网关地址');
		c.set('network', iface, 'ipaddr', sip);
		c.set('network', iface, 'netmask', mask);
		if (gw != '')
			c.set('network', iface, 'gateway', gw);
		else
			c.delete('network', iface, 'gateway');
		if (dnsProto == 'auto')
			dnsProto = 'manual';
	}
	else {
		c.delete('network', iface, 'ipaddr');
		c.delete('network', iface, 'netmask');
		c.delete('network', iface, 'gateway');
	}
	if (dnsProto == 'manual') {
		let parsed = parse_dns_list(data.manualDnsIp);
		if (parsed.invalid)
			return fail('请输入合法的 DNS 服务器地址');
		if (length(parsed.list) == 0)
			return fail('请输入合法的 DNS 服务器地址');
		c.set('network', iface, 'peerdns', '0');
		c.set('network', iface, 'dns', parsed.list);
	}
	else {
		c.set('network', iface, 'peerdns', '1');
		c.delete('network', iface, 'dns');
	}
	let has_dhcp = (data.enableLanDhcp != null);
	let enable_dhcp = has_dhcp && bool_true(data.enableLanDhcp);
	net_rollback_arm([ 'network', 'dhcp' ], 90);
	if (has_dhcp) {
		set_lan_dhcp(d, enable_dhcp);
		d.commit('dhcp');
	}
	c.commit('network');
	reload_bg('/etc/init.d/network reload; /etc/init.d/dnsmasq restart');
	return ok({ rollback: true });
};

export function cmd_gateway_set(body) {
	let data = parse_json_body(body);
	if (!data)
		return fail('invalid request');
	let sip = trim(data.staticLanIp || '');
	let smask = trim(data.subnetMask || '');
	let sgw = trim(data.gateway || '');
	let sdns = trim(data.staticDnsIp || '');
	if (!valid_ipv4(sip))
		return fail('请输入合法的 IP 地址');
	if (mask_prefix(smask) <= 0 || mask_prefix(smask) > 30)
		return fail('请输入合法的子网掩码');
	if (!valid_ipv4(sgw))
		return fail('请输入合法的网关地址');
	if (!valid_ipv4(sdns))
		return fail('请输入合法的 DNS 服务器地址');
	let enable_dhcp = bool_true(data.enableDhcp);
	let dhcp6c = bool_true(data.dhcp6c);
	let enable_nat = bool_true(data.enableNat);
	let c = uci_cursor('network');
	let d = uci_cursor('dhcp');
	net_rollback_arm([ 'network', 'dhcp', 'firewall' ], 90);
	if (c.get('network', 'lan') == null)
		c.set('network', 'lan', 'interface');
	c.set('network', 'lan', 'proto', 'static');
	c.set('network', 'lan', 'ipaddr', sip);
	c.set('network', 'lan', 'netmask', smask);
	c.set('network', 'lan', 'gateway', sgw);
	c.set('network', 'lan', 'dns', [ sdns ]);
	if (dhcp6c) {
		c.set('network', 'lan6', 'interface');
		c.set('network', 'lan6', 'proto', 'dhcpv6');
		let landev = trim(c.get('network', 'lan', 'device') || 'br-lan');
		c.set('network', 'lan6', 'device', landev);
	}
	else if (c.get('network', 'lan6') != null) {
		let p = trim(c.get('network', 'lan6', 'proto') || '');
		if (p == 'dhcpv6')
			c.delete('network', 'lan6');
	}
	set_lan_dhcp(d, enable_dhcp);
	d.commit('dhcp');
	c.commit('network');
	let fw = uci_cursor('firewall');
	let zone_sec = '';
	fw.foreach('firewall', 'zone', (s) => {
		if (zone_sec == '' && trim(s.name || '') == 'lan')
			zone_sec = s['.name'];
	});
	if (zone_sec != '') {
		if (enable_nat)
			fw.set('firewall', zone_sec, 'masq', '1');
		else
			fw.delete('firewall', zone_sec, 'masq');
		fw.commit('firewall');
	}
	reload_bg('/etc/init.d/network reload; /etc/init.d/dnsmasq restart; /etc/init.d/firewall reload');
	return ok({ rollback: true });
};

export function cmd_wizard_status() {
	let c = uci_cursor('network');
	let iface = find_wan_iface(c);
	if (!match(iface, /^[A-Za-z0-9_.-]+$/))
		iface = 'wan';
	let st = null;
	let raw = run_cmd(sprintf('ubus call network.interface.%s status 2>/dev/null', iface));
	if (raw != null && trim(raw) != '') {
		try {
			st = json(raw);
		} catch (e) {
			st = null;
		}
	}
	let ip = '';
	let mask = '';
	let gw = '';
	let dns = [];
	if (st) {
		let addrs = st['ipv4-address'];
		if (type(addrs) == 'array' && length(addrs) > 0) {
			let a0 = addrs[0];
			ip = trim(a0.address || '');
			mask = trim(a0.mask || '');
		}
		let routes = st.route;
		if (type(routes) == 'array') {
			for (let r in routes) {
				if (trim(r.target || '') == '0.0.0.0' && trim(r.nexthop || '') != '') {
					gw = trim(r.nexthop);
					break;
				}
			}
		}
		if (gw == '' && st.gateway)
			gw = trim(st.gateway);
		let ds = st['dns-server'];
		if (type(ds) == 'array') {
			for (let x in ds) {
				let t = trim(x || '');
				if (valid_ipv4(t) && !arr_has(dns, t))
					push(dns, t);
			}
		}
	}
	if (ip == '')
		ip = trim(c.get('network', iface, 'ipaddr') || '');
	if (mask == '' || match(mask, /\./)) {
		let m = trim(c.get('network', iface, 'netmask') || '');
		let pfx = mask_prefix(m);
		if (pfx < 0 && mask != '')
			pfx = mask_prefix(prefix_mask(int(mask)));
		mask = (pfx >= 0) ? ('' + pfx) : '';
	}
	if (gw == '')
		gw = trim(c.get('network', iface, 'gateway') || '');
	if (length(dns) == 0)
		for (let x in as_list(c.get('network', iface, 'dns'))) {
			let t = trim(x || '');
			if (valid_ipv4(t) && !arr_has(dns, t))
				push(dns, t);
		}
	if (length(dns) == 0)
		dns = read_auto_dns();
	return ok({
		interfaceName: iface,
		ipv4addr: ip,
		ipv4mask: mask,
		gateway: gw,
		dnsList: dns
	});
};

/* ---------------- wireless relay upstream scan (ubus iwinfo JSON) ---------------- */

function relay_scan_enc(enc) {
	if (type(enc) != 'object' || !enc.enabled)
		return 'none';
	let eap = false, psk = false, sae = false;
	if (type(enc.authentication) == 'array') {
		for (let a in enc.authentication) {
			let v = lc(trim('' + (a || '')));
			if (match(v, /802\.1x|eap/))
				eap = true;
			else if (v == 'psk')
				psk = true;
			else if (v == 'sae')
				sae = true;
		}
	}
	if (eap)
		return null;
	let wpa2 = false;
	if (type(enc.wpa) == 'array')
		for (let w in enc.wpa)
			if (int(w) == 2)
				wpa2 = true;
	if (sae && (psk || wpa2))
		return 'sae-mixed';
	if (sae)
		return 'sae';
	if (psk)
		return 'psk2';
	return null;
};

function relay_scan_band(e) {
	let f = int(e.mhz || e.frequency || 0);
	if (f > 0) {
		if (f >= 2400 && f < 2500)
			return 0;
		if (f >= 4900 && f < 5925)
			return 1;
		return -1;
	}
	let ch = int(e.channel || 0);
	if (ch >= 1 && ch <= 14)
		return 0;
	if (ch >= 32 && ch <= 177)
		return 1;
	return -1;
};

function relay_scan_collect(devs) {
	if (length(devs) == 0)
		return [];
	let cmd = 'umask 077; D=$(mktemp -d /tmp/sbe-relay-scan.XXXXXX) || exit 1; echo "$D";';
	let i = 0;
	for (let dev in devs) {
		cmd += sprintf(" ubus call iwinfo scan '%J' > \"$D/%d.json\" 2>/dev/null &", { device: dev }, i);
		i++;
	}
	cmd += ' wait';
	let dir = trim(run_cmd(cmd) || '');
	if (!match(dir, /^\/tmp\/sbe-relay-scan\.[A-Za-z0-9_-]+$/))
		return [];
	let out = [];
	let n = 0;
	for (let dev in devs) {
		let txt = readfile(sprintf('%s/%d.json', dir, n)) || '';
		n++;
		if (trim(txt) == '')
			continue;
		try {
			let doc = json(txt);
			if (type(doc) == 'object' && type(doc.results) == 'array')
				for (let e in doc.results)
					if (type(e) == 'object')
						push(out, e);
		} catch (e) {}
	}
	run_cmd(sprintf("rm -rf '%s'", dir));
	return out;
};

function relay_scan_cmp(a, b) {
	if (a.band != b.band)
		return a.band - b.band;
	if (a.signal != b.signal)
		return b.signal - a.signal;
	return a.ssid < b.ssid ? -1 : (a.ssid > b.ssid ? 1 : 0);
};

export function cmd_relay_scan() {
	let devs = [];
	try {
		let raw = trim(run_cmd('ubus call iwinfo devices 2>/dev/null') || '');
		let doc = json(raw);
		if (type(doc) == 'object' && type(doc.devices) == 'array')
			for (let d in doc.devices) {
				let name = trim('' + (d || ''));
				if (match(name, /^[A-Za-z0-9_.-]+$/) && !arr_has(devs, name))
					push(devs, name);
			}
	} catch (e) {}
	let entries = relay_scan_collect(devs);
	let seen = {}, results = [];
	for (let e in entries) {
		let ssid = '' + (e.ssid || '');
		if (ssid == '')
			continue;
		let enc = relay_scan_enc(e.encryption);
		if (enc == null)
			continue;
		let band = relay_scan_band(e);
		if (band != 0 && band != 1)
			continue;
		let sig = (e.signal != null) ? int(e.signal) : -999;
		let bssid = '' + (e.bssid || '');
		let k = band + '|' + ssid;
		if (seen[k] == null) {
			seen[k] = length(results);
			push(results, {
				band: band,
				bandLabel: band == 0 ? '2.4G' : '5G',
				ssid: ssid,
				bssid: bssid,
				enc: enc,
				signal: sig,
				key: band + '|' + enc + '|' + ssid
			});
		} else {
			let idx = seen[k];
			if (sig > results[idx].signal) {
				results[idx].signal = sig;
				results[idx].enc = enc;
				results[idx].bssid = bssid;
				results[idx].key = band + '|' + enc + '|' + ssid;
			}
		}
	}
	sort(results, relay_scan_cmp);
	return ok({ results: results });
};
