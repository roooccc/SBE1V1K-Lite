'use strict';

// Homepage network commands: port overview, LAN/DNS settings and software sources.
import { readfile, writefile, access, rename, unlink } from 'fs';
import {
	trim, as_list, arr_has, valid_ipv4, int_ip4, mask_prefix, prefix_mask,
	parse_json_body, pool_bounds, pool_range, bool_true, net_rollback_arm, reload_bg
} from 'sbelite_core';
import { soft_sources, soft_current_from_raw, rewrite_feed_content } from 'sbelite_soft';
import {
	DISTFEEDS, APK_DISTFEEDS, ok, fail, uci_cursor, find_wan_iface,
	dhcp_lan_enabled, set_lan_dhcp, read_auto_dns, read_port_status,
	clean_dns_list, parse_dns_list
} from 'sbehome_common';

export function cmd_ports() {
	let c = uci_cursor('network');
	let devmap = {};
	c.foreach('network', 'device', (s) => {
		let name = trim(s.name || '');
		if (name == '')
			return;
		let ports = [];
		for (let p in as_list(s.ports)) {
			for (let q in split(trim(p || ''), /\s+/)) {
				let qq = trim(q);
				if (qq != '' && !arr_has(ports, qq))
					push(ports, qq);
			}
		}
		devmap[name] = ports;
	});
	let ifmap = {};
	c.foreach('network', 'interface', (s) => {
		let name = s['.name'];
		if (!name || name == 'loopback')
			return;
		let dev = trim(s.device || s.ifname || '');
		if (dev == '')
			return;
		let phys = [];
		if (devmap[dev]) {
			for (let p in devmap[dev]) {
				let pp = trim(p);
				if (pp != '')
					push(phys, pp);
			}
		}
		else if (match(dev, /^eth\d+$/)) {
			push(phys, dev);
		}
		for (let p in phys) {
			if (!ifmap[p])
				ifmap[p] = [];
			if (!arr_has(ifmap[p], name))
				push(ifmap[p], name);
		}
	});
	let ports = [];
	for (let i = 0; i < 16; i++) {
		let dev = sprintf('eth%d', i);
		let st = read_port_status(dev);
		if (!st.present)
			continue;
		let rx = trim(readfile('/sys/class/net/' + dev + '/statistics/rx_packets') || '0');
		let tx = trim(readfile('/sys/class/net/' + dev + '/statistics/tx_packets') || '0');
		push(ports, {
			name: dev,
			interfaceNames: ifmap[dev] || [],
			linkState: st.linkState,
			linkSpeed: st.linkSpeed,
			macAddress: st.macAddress,
			rx_packets: rx,
			tx_packets: tx,
			master: ''
		});
	}
	return ok({ ports: ports });
};

/* ---------------- LAN (内网配置) ---------------- */

export function cmd_lan_get() {
	let c = uci_cursor('network');
	let d = uci_cursor('dhcp');
	let ipraw = trim(c.get('network', 'lan', 'ipaddr') || '');
	let ip = ipraw;
	let mask = trim(c.get('network', 'lan', 'netmask') || '');
	if (ipraw != '' && match(ipraw, /\/\d+$/)) {
		let p = split(ipraw, '/');
		ip = p[0];
		if (mask == '')
			mask = prefix_mask(p[1]);
	}
	if (ip == '')
		ip = '192.168.30.1';
	if (mask == '')
		mask = '255.255.255.0';
	let start_off = int(d.get('dhcp', 'lan', 'start') || 100);
	let limit = int(d.get('dhcp', 'lan', 'limit') || 150);
	if (start_off <= 0)
		start_off = 100;
	if (limit <= 0)
		limit = 150;
	let b = pool_bounds(ip, mask, start_off, limit);
	let res = {
		lanIp: ip,
		netMask: mask,
		enableDhcp: dhcp_lan_enabled(d),
		dhcpStart: '',
		dhcpEnd: '',
		startOffset: start_off,
		limit: limit
	};
	if (b) {
		res.dhcpStart = int_ip4(b.start);
		res.dhcpEnd = int_ip4(b.end);
	}
	return ok(res);
};

export function cmd_lan_pool(body) {
	let data = parse_json_body(body);
	if (!data)
		return fail('invalid request');
	let ip = trim(data.lanIp || '');
	let mask = trim(data.netMask || '');
	if (!valid_ipv4(ip))
		return fail('IPv4地址格式错误');
	let pfx = mask_prefix(mask);
	if (pfx <= 0 || pfx > 30)
		return fail('IPv4子网掩码格式错误');
	let start_off = int(data.startOffset || 100);
	let limit = int(data.limit || 150);
	if (start_off <= 0)
		start_off = 100;
	if (limit <= 0)
		limit = 150;
	let b = pool_bounds(ip, mask, start_off, limit);
	if (!b)
		return ok({ dhcpStart: '', dhcpEnd: '' });
	return ok({ dhcpStart: int_ip4(b.start), dhcpEnd: int_ip4(b.end) });
};

export function cmd_lan_set(body) {
	let data = parse_json_body(body);
	if (!data)
		return fail('invalid request');
	let ip = trim(data.lanIp || '');
	let mask = trim(data.netMask || '');
	if (!valid_ipv4(ip))
		return fail('IPv4地址格式错误');
	let pfx = mask_prefix(mask);
	if (pfx <= 0 || pfx > 30)
		return fail('IPv4子网掩码格式错误');
	let c = uci_cursor('network');
	let d = uci_cursor('dhcp');
	let has_dhcp = (data.enableDhcp != null);
	let enable_dhcp = has_dhcp && bool_true(data.enableDhcp);
	let start_off = int(d.get('dhcp', 'lan', 'start') || 100);
	let limit = int(d.get('dhcp', 'lan', 'limit') || 150);
	if (start_off <= 0)
		start_off = 100;
	if (limit <= 0)
		limit = 150;
	if (enable_dhcp) {
		let rng = pool_range(ip, mask, data.dhcpStart, data.dhcpEnd);
		if (!rng)
			return fail('DHCP的IP池格式错误或超出子网范围');
		start_off = rng.startOffset;
		limit = rng.limit;
	}
	let old_ip = trim(c.get('network', 'lan', 'ipaddr') || '');
	let old_mask = trim(c.get('network', 'lan', 'netmask') || '');
	let dhcp_state = has_dhcp ? enable_dhcp : dhcp_lan_enabled(d);
	let need_rb = (old_ip != ip || old_mask != mask);
	let rb = need_rb ? net_rollback_arm([ 'network', 'dhcp' ], 90) : false;
	if (c.get('network', 'lan') == null)
		c.set('network', 'lan', 'interface');
	c.set('network', 'lan', 'proto', 'static');
	c.set('network', 'lan', 'ipaddr', ip);
	c.set('network', 'lan', 'netmask', mask);
	if (has_dhcp) {
		set_lan_dhcp(d, enable_dhcp, start_off, limit);
		d.commit('dhcp');
	}
	c.commit('network');
	reload_bg('/etc/init.d/network reload; /etc/init.d/dnsmasq restart');
	return ok({
		lanIp: ip, netMask: mask, enableDhcp: dhcp_state,
		dhcpUpdated: has_dhcp, startOffset: start_off, limit: limit, rollback: rb
	});
};

export function cmd_dns_get() {
	let c = uci_cursor('network');
	let iface = find_wan_iface(c);
	let proto = trim(c.get('network', iface, 'proto') || 'dhcp');
	let peerdns = c.get('network', iface, 'peerdns');
	let manual = (peerdns == '0' || peerdns == 0) || (proto == 'static');
	let list = clean_dns_list(c.get('network', iface, 'dns'));
	if (length(list) == 0 && manual)
		list = read_auto_dns();
	return ok({
		interfaceName: iface,
		proto: proto,
		dnsProto: manual ? 'manual' : 'auto',
		dnsList: list
	});
};

export function cmd_dns_set(body) {
	let data = parse_json_body(body);
	if (!data)
		return fail('invalid request');
	let c = uci_cursor('network');
	let iface = trim(data.interfaceName || '');
	if (iface == '' || !match(iface, /^[A-Za-z0-9_]+$/) || c.get('network', iface) == null)
		iface = find_wan_iface(c);
	let proto = trim(c.get('network', iface, 'proto') || 'dhcp');
	let dnsProto = trim(data.dnsProto || '');
	if (dnsProto != 'auto' && dnsProto != 'manual')
		return fail('invalid dns proto');
	if (dnsProto == 'auto' && proto == 'static')
		return fail('dns must be set when using static proto');
	if (dnsProto == 'manual') {
		let parsed = parse_dns_list(data.manualDnsIp);
		if (parsed.invalid)
			return fail('DNS服务器地址格式错误');
		if (length(parsed.list) == 0)
			return fail('至少需要填写一个DNS');
		c.set('network', iface, 'peerdns', '0');
		c.set('network', iface, 'dns', parsed.list);
	}
	else {
		c.set('network', iface, 'peerdns', '1');
		c.delete('network', iface, 'dns');
	}
	net_rollback_arm([ 'network' ], 90);
	c.commit('network');
	reload_bg('/etc/init.d/network reload');
	return ok({});
};

/* ---------------- software sources ---------------- */

export function soft_url(req) {
	for (let s in soft_sources())
		if (s.identity == req)
			return s.url;
	return '';
};

export function soft_current() {
	let raw = readfile(DISTFEEDS) || '';
	return soft_current_from_raw(raw);
};

export function rewrite_feed_file(path, newbase) {
	if (!access(path))
		return false;
	let raw = readfile(path);
	if (raw == null)
		return false;
	let next = rewrite_feed_content(raw, newbase);
	let tmp = path + '.sbe-new';
	let wrote = false, moved = false;
	try {
		let n = writefile(tmp, next);
		wrote = (n != null);
		if (wrote) {
			let r = rename(tmp, path);
			moved = (r != null && r !== false);
		}
	} catch (e) { moved = false; }
	if (!wrote || !moved) {
		try { unlink(tmp); } catch (e) {}
		return false;
	}
	return true;
};

export function apply_softsource(base, dist_path, apk_path) {
	if (!rewrite_feed_file(dist_path, base))
		return fail('保存软件源失败');
	if (apk_path != '' && access(apk_path) && !rewrite_feed_file(apk_path, base))
		return fail('保存软件源失败');
	return ok({});
};

export function cmd_softsource_list() {
	let list = [];
	for (let s in soft_sources())
		push(list, { identity: s.identity, name: s.name, url: s.url });
	return ok({ softSourceList: list });
};

export function cmd_softsource_get() {
	let s = soft_current();
	if (!s)
		return fail('没有获取到对应的软件源');
	return ok({ softSource: { identity: s.identity, name: s.name, url: s.url } });
};

export function cmd_softsource_set(body) {
	let data = parse_json_body(body);
	if (!data)
		return fail('invalid request');
	let identity = trim(data.softSourceIdentity || '');
	let base = soft_url(identity);
	if (base == '')
		return fail('没有获取到对应的软件源');
	if (!access(DISTFEEDS))
		return fail('opkg feed not found');
	return apply_softsource(base, DISTFEEDS, APK_DISTFEEDS);
};
