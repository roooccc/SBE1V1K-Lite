#!/usr/bin/ucode
'use strict';

// SBE1V1K-Lite native homepage / network-wizard backend.
// Replaces the QuickStart daemon HTTP API used by the old homepage and wizard.
// Invoked through rpcd fs.exec: sbe-home.uc <command> [json-body]

import { readfile, writefile, access } from 'fs';
import { cursor } from 'uci';
import {
	trim, as_list, arr_has, valid_ipv4, ip4_int, int_ip4,
	mask_prefix, prefix_mask, pool_bounds, parse_json_body,
	run_cmd, reload_bg,
	soft_sources, soft_find_by_url, soft_current_from_raw, rewrite_feed_content,
	net_rollback_arm, net_rollback_confirm
} from 'sbelite';

const DISTFEEDS = '/etc/opkg/distfeeds.conf';
const APK_DISTFEEDS = '/etc/apk/repositories.d/distfeeds.list';

function ok(result) {
	return { success: 0, result: (result != null) ? result : {} };
}

function fail(msg) {
	return { success: 1, error: msg };
}

function uci_cursor(cfg) {
	let c = cursor();
	if (access('/etc/config/' + cfg))
		c.load(cfg);
	return c;
}

function reload_bg(cmd) {
	system(sprintf('(sleep 1; %s) >/dev/null 2>&1 &', cmd));
}

function find_wan_iface(c) {
	if (c.get('network', 'wan') != null)
		return 'wan';
	let found = '';
	c.foreach('network', 'interface', (s) => {
		if (found != '')
			return;
		let name = s['.name'];
		if (name == 'lan' || name == 'loopback' || name == 'wan6')
			return;
		let dev = trim(s.device || s.ifname || '');
		if (dev == 'eth1' || s.proto == 'pppoe' || match(name, /^wan/))
			found = name;
	});
	return found != '' ? found : 'wan';
}

function wan_device(c, iface) {
	let dev = '';
	if (iface != null && c.get('network', iface) != null)
		dev = trim(c.get('network', iface, 'device') || c.get('network', iface, 'ifname') || '');
	if (dev == '')
		dev = trim(c.get('network', 'wan', 'device') || c.get('network', 'wan', 'ifname') || '');
	if (dev == '')
		return 'eth1';
	let parts = split(dev, ' ');
	return parts[0];
}

function ensure_iface(c, iface, dev) {
	if (c.get('network', iface) == null) {
		c.set('network', iface, 'interface');
		if (dev != '')
			c.set('network', iface, 'device', dev);
	}
}

function dhcp_lan_enabled(c) {
	let ig = c.get('dhcp', 'lan', 'ignore');
	return !(ig == '1' || ig == 1 || ig == 'true');
}

function enable_lan_dhcp(c) {
	if (c.get('dhcp', 'lan') == null) {
		c.set('dhcp', 'lan', 'dhcp');
		c.set('dhcp', 'lan', 'interface', 'lan');
	}
	c.delete('dhcp', 'lan', 'ignore');
	if (c.get('dhcp', 'lan', 'start') == null)
		c.set('dhcp', 'lan', 'start', '100');
	if (c.get('dhcp', 'lan', 'limit') == null)
		c.set('dhcp', 'lan', 'limit', '150');
	if (c.get('dhcp', 'lan', 'leasetime') == null)
		c.set('dhcp', 'lan', 'leasetime', '12h');
}

/* ---------------- network ports ---------------- */

function cmd_ports() {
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
		if (!access('/sys/class/net/' + dev))
			continue;
		let oper = trim(readfile('/sys/class/net/' + dev + '/operstate') || 'down');
		let carrier = trim(readfile('/sys/class/net/' + dev + '/carrier') || '');
		let up = (oper == 'up' || carrier == '1');
		let speed = 0;
		let sp = trim(readfile('/sys/class/net/' + dev + '/speed') || '');
		if (sp != '' && match(sp, /^[0-9]+$/))
			speed = int(sp);
		let speed_str = '';
		if (up && speed > 0) {
			if (speed >= 1000) {
				let g = int(speed / 1000);
				let frac = int((speed % 1000) / 100);
				if (frac > 0)
					speed_str = sprintf('%d.%dGbps', g, frac);
				else
					speed_str = sprintf('%dGbps', g);
			}
			else {
				speed_str = sprintf('%dMbps', speed);
			}
		}
		let mac = trim(readfile('/sys/class/net/' + dev + '/address') || '');
		let rx = trim(readfile('/sys/class/net/' + dev + '/statistics/rx_packets') || '0');
		let tx = trim(readfile('/sys/class/net/' + dev + '/statistics/tx_packets') || '0');
		push(ports, {
			name: dev,
			interfaceNames: ifmap[dev] || [],
			linkState: up ? 'UP' : 'DOWN',
			linkSpeed: up ? speed_str : '',
			macAddress: mac,
			rx_packets: rx,
			tx_packets: tx,
			master: ''
		});
	}
	return ok({ ports: ports });
}

/* ---------------- LAN (内网配置) ---------------- */

function cmd_lan_get() {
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
}

function cmd_lan_set(body) {
	let data = parse_json_body(body);
	if (!data)
		return fail('invalid request');
	let ip = trim(data.lanIp || '');
	let mask = trim(data.netMask || '');
	let enable_dhcp = (data.enableDhcp == true || data.enableDhcp == 1 || data.enableDhcp == '1' || data.enableDhcp == 'true');
	if (!valid_ipv4(ip))
		return fail('IPv4地址格式错误');
	let pfx = mask_prefix(mask);
	if (pfx <= 0 || pfx > 30)
		return fail('IPv4子网掩码格式错误');
	let start_off = 100;
	let limit = 150;
	if (enable_dhcp) {
		let st = trim(data.dhcpStart || '');
		let en = trim(data.dhcpEnd || '');
		if (!valid_ipv4(st) || !valid_ipv4(en))
			return fail('DHCP的IP池格式错误或超出子网范围');
		let block = 4294967296 - ip4_int(mask);
		let ipn = ip4_int(ip);
		let net = ipn - (ipn % block);
		let last = net + block - 2;
		let stn = ip4_int(st);
		let enn = ip4_int(en);
		if (stn <= net || enn >= last + 1 || stn > enn)
			return fail('DHCP的IP池格式错误或超出子网范围');
		start_off = stn - net;
		limit = enn - stn + 1;
	}
	let c = uci_cursor('network');
	let d = uci_cursor('dhcp');
	let old_ip = trim(c.get('network', 'lan', 'ipaddr') || '');
	let old_mask = trim(c.get('network', 'lan', 'netmask') || '');
	let need_rb = (old_ip != ip || old_mask != mask);
	let rb = need_rb ? net_rollback_arm([ 'network', 'dhcp' ], 90) : false;
	if (c.get('network', 'lan') == null)
		c.set('network', 'lan', 'interface');
	c.set('network', 'lan', 'proto', 'static');
	c.set('network', 'lan', 'ipaddr', ip);
	c.set('network', 'lan', 'netmask', mask);
	if (enable_dhcp) {
		if (d.get('dhcp', 'lan') == null) {
			d.set('dhcp', 'lan', 'dhcp');
			d.set('dhcp', 'lan', 'interface', 'lan');
		}
		d.delete('dhcp', 'lan', 'ignore');
		d.set('dhcp', 'lan', 'start', '' + start_off);
		d.set('dhcp', 'lan', 'limit', '' + limit);
		if (d.get('dhcp', 'lan', 'leasetime') == null)
			d.set('dhcp', 'lan', 'leasetime', '12h');
		d.commit('dhcp');
	}
	c.commit('network');
	reload_bg('/etc/init.d/network reload; /etc/init.d/dnsmasq restart');
	return ok({ lanIp: ip, netMask: mask, enableDhcp: enable_dhcp, startOffset: start_off, limit: limit, rollback: rb });
}

/* ---------------- DNS ---------------- */

function read_auto_dns() {
	let raw = readfile('/tmp/resolv.conf.d/resolv.conf.auto') || '';
	let out = [];
	for (let line in split(raw, '\n')) {
		let m = match(trim(line), /^nameserver\s+(\S+)/);
		if (m && valid_ipv4(m[1]) && !match(m[1], /^127\./) && !arr_has(out, m[1])) {
			push(out, m[1]);
			if (length(out) >= 2)
				break;
		}
	}
	return out;
}

function cmd_dns_get() {
	let c = uci_cursor('network');
	let iface = find_wan_iface(c);
	let proto = trim(c.get('network', iface, 'proto') || 'dhcp');
	let peerdns = c.get('network', iface, 'peerdns');
	let manual = (peerdns == '0' || peerdns == 0) || (proto == 'static');
	let dns = as_list(c.get('network', iface, 'dns'));
	let list = [];
	for (let x in dns) {
		let t = trim(x || '');
		if (t != '' && valid_ipv4(t) && !arr_has(list, t))
			push(list, t);
	}
	if (length(list) == 0 && manual)
		list = read_auto_dns();
	return ok({
		interfaceName: iface,
		proto: proto,
		dnsProto: manual ? 'manual' : 'auto',
		dnsList: list
	});
}

function cmd_dns_set(body) {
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
		let clean = [];
		for (let x in as_list(data.manualDnsIp)) {
			let t = trim(x || '');
			if (t == '')
				continue;
			if (!valid_ipv4(t))
				return fail('DNS服务器地址格式错误');
			if (!arr_has(clean, t))
				push(clean, t);
		}
		if (length(clean) == 0)
			return fail('至少需要填写一个DNS');
		c.set('network', iface, 'peerdns', '0');
		c.set('network', iface, 'dns', clean);
	}
	else {
		c.set('network', iface, 'peerdns', '1');
		c.delete('network', iface, 'dns');
	}
	net_rollback_arm([ 'network' ], 90);
	c.commit('network');
	reload_bg('/etc/init.d/network reload');
	return ok({});
}

/* ---------------- software sources ---------------- */

function soft_url(req) {
	for (let s in soft_sources())
		if (s.identity == req)
			return s.url;
	return '';
}

function soft_current() {
	let raw = readfile(DISTFEEDS) || '';
	return soft_current_from_raw(raw);
}

function rewrite_feed_file(path, newbase) {
	if (!access(path))
		return;
	let raw = readfile(path);
	if (raw == null)
		return;
	let next = rewrite_feed_content(raw, newbase);
	let tmp = path + '.sbe-new';
	if (!writefile(tmp, next))
		return;
	system('mv -f ' + tmp + ' ' + path);
}

function cmd_softsource_list() {
	let list = [];
	for (let s in soft_sources())
		push(list, { identity: s.identity, name: s.name, url: s.url });
	return ok({ softSourceList: list });
}

function cmd_softsource_get() {
	let s = soft_current();
	if (!s)
		return fail('没有获取到对应的软件源');
	return ok({ softSource: { identity: s.identity, name: s.name, url: s.url } });
}

function cmd_softsource_set(body) {
	let data = parse_json_body(body);
	if (!data)
		return fail('invalid request');
	let identity = trim(data.softSourceIdentity || '');
	let base = soft_url(identity);
	if (base == '')
		return fail('没有获取到对应的软件源');
	if (!access(DISTFEEDS))
		return fail('opkg feed not found');
	rewrite_feed_file(DISTFEEDS, base);
	if (access(APK_DISTFEEDS))
		rewrite_feed_file(APK_DISTFEEDS, base);
	return ok({});
}

/* ---------------- network wizard ---------------- */

function cmd_pppoe_get() {
	let c = uci_cursor('network');
	let d = uci_cursor('dhcp');
	let iface = find_wan_iface(c);
	return ok({
		account: trim(c.get('network', iface, 'username') || ''),
		password: trim(c.get('network', iface, 'password') || ''),
		enableLanDhcp: dhcp_lan_enabled(d)
	});
}

function cmd_pppoe_set(body) {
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
	let enable_dhcp = (data.enableLanDhcp == true || data.enableLanDhcp == 1 || data.enableLanDhcp == '1' || data.enableLanDhcp == 'true');
	net_rollback_arm([ 'network', 'dhcp' ], 90);
	if (enable_dhcp) {
		enable_lan_dhcp(d);
		d.commit('dhcp');
	}
	c.commit('network');
	reload_bg('/etc/init.d/network reload; /etc/init.d/dnsmasq restart');
	return ok({ rollback: true });
}

function read_client_config(c) {
	let iface = find_wan_iface(c);
	let wan_proto = trim(c.get('network', iface, 'proto') || 'dhcp');
	if (wan_proto != 'static')
		wan_proto = 'dhcp';
	let peerdns = c.get('network', iface, 'peerdns');
	let manual = (peerdns == '0' || peerdns == 0);
	let list = [];
	for (let x in as_list(c.get('network', iface, 'dns'))) {
		let t = trim(x || '');
		if (t != '' && valid_ipv4(t) && !arr_has(list, t))
			push(list, t);
	}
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
}

function cmd_client_get() {
	let c = uci_cursor('network');
	return ok(read_client_config(c));
}

function cmd_client_set(body) {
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
		let clean = [];
		for (let x in as_list(data.manualDnsIp)) {
			let t = trim(x || '');
			if (t == '')
				continue;
			if (!valid_ipv4(t))
				return fail('请输入合法的 DNS 服务器地址');
			if (!arr_has(clean, t))
				push(clean, t);
		}
		if (length(clean) == 0)
			return fail('请输入合法的 DNS 服务器地址');
		c.set('network', iface, 'peerdns', '0');
		c.set('network', iface, 'dns', clean);
	}
	else {
		c.set('network', iface, 'peerdns', '1');
		c.delete('network', iface, 'dns');
	}
	let enable_dhcp = (data.enableLanDhcp == true || data.enableLanDhcp == 1 || data.enableLanDhcp == '1' || data.enableLanDhcp == 'true');
	net_rollback_arm([ 'network', 'dhcp' ], 90);
	if (enable_dhcp) {
		enable_lan_dhcp(d);
		d.commit('dhcp');
	}
	c.commit('network');
	reload_bg('/etc/init.d/network reload; /etc/init.d/dnsmasq restart');
	return ok({ rollback: true });
}

function cmd_gateway_set(body) {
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
	let enable_dhcp = (data.enableDhcp == true || data.enableDhcp == 1 || data.enableDhcp == '1' || data.enableDhcp == 'true');
	let dhcp6c = (data.dhcp6c == true || data.dhcp6c == 1 || data.dhcp6c == '1' || data.dhcp6c == 'true');
	let enable_nat = (data.enableNat == true || data.enableNat == 1 || data.enableNat == '1' || data.enableNat == 'true');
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
	if (enable_dhcp) {
		enable_lan_dhcp(d);
	}
	else {
		if (d.get('dhcp', 'lan') == null) {
			d.set('dhcp', 'lan', 'dhcp');
			d.set('dhcp', 'lan', 'interface', 'lan');
		}
		d.set('dhcp', 'lan', 'ignore', '1');
	}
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
}

function cmd_wizard_status() {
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
}

/* ---------------- NIC assignment (网口配置) ---------------- */

function eth_port_num(dev) {
	let m = match(dev || '', /^eth([0-9]+)$/);
	return m ? int(m[1]) : -1;
}

function sort_eth_ports(list) {
	let out = [];
	for (let d in list) {
		if (eth_port_num(d) >= 0 && !arr_has(out, d))
			push(out, d);
	}
	for (let i = 0; i < length(out); i++) {
		for (let j = i + 1; j < length(out); j++) {
			if (eth_port_num(out[j]) < eth_port_num(out[i])) {
				let t = out[i];
				out[i] = out[j];
				out[j] = t;
			}
		}
	}
	return out;
}

function parse_eth_ports(value) {
	let out = [];
	for (let p in as_list(value)) {
		for (let q in split(trim(p || ''), /\s+/)) {
			let d = trim(q || '');
			if (eth_port_num(d) >= 0 && !arr_has(out, d))
				push(out, d);
		}
	}
	return sort_eth_ports(out);
}

function collect_phys_devices(c) {
	let out = [];
	function add(dev) {
		dev = trim(dev || '');
		if (eth_port_num(dev) >= 0 && !arr_has(out, dev))
			push(out, dev);
	}
	c.foreach('network', 'device', (s) => {
		for (let p in parse_eth_ports(s.ports))
			add(p);
		add(s.name || '');
	});
	c.foreach('network', 'interface', (s) => {
		let dev = trim(s.device || s.ifname || '');
		for (let q in split(dev, /\s+/))
			add(q);
	});
	for (let i = 0; i < 16; i++) {
		let dev = sprintf('eth%d', i);
		if (access('/sys/class/net/' + dev))
			add(dev);
	}
	return sort_eth_ports(out);
}

function port_link_info(dev) {
	let path = '/sys/class/net/' + dev;
	let present = access(path);
	let oper = present ? trim(readfile(path + '/operstate') || 'down') : '';
	let carrier = present ? trim(readfile(path + '/carrier') || '') : '';
	let up = (present && (oper == 'up' || carrier == '1'));
	let speed = 0;
	if (present) {
		let sp = trim(readfile(path + '/speed') || '');
		if (sp != '' && match(sp, /^[0-9]+$/))
			speed = int(sp);
	}
	let speed_str = '';
	if (up && speed > 0) {
		if (speed >= 1000) {
			let g = int(speed / 1000);
			let frac = int((speed % 1000) / 100);
			speed_str = frac > 0 ? sprintf('%d.%dGbps', g, frac) : sprintf('%dGbps', g);
		}
		else {
			speed_str = sprintf('%dMbps', speed);
		}
	}
	let mac = present ? trim(readfile(path + '/address') || '') : '';
	return {
		name: dev,
		present: present,
		linkState: up ? 'UP' : 'DOWN',
		linkSpeed: up ? speed_str : '',
		macAddress: mac
	};
}

function firewall_zone_map() {
	let map = {};
	let fw = uci_cursor('firewall');
	fw.foreach('firewall', 'zone', (s) => {
		let zn = trim(s.name || '');
		if (zn == '')
			return;
		for (let n in as_list(s.network)) {
			let nm = trim(n || '');
			if (nm != '')
				map[nm] = zn;
		}
	});
	return map;
}

function lan_bridge_info(c) {
	let lan_dev = trim(c.get('network', 'lan', 'device') || c.get('network', 'lan', 'ifname') || '');
	if (lan_dev == '')
		lan_dev = 'br-lan';
	let sec = '';
	c.foreach('network', 'device', (s) => {
		if (sec != '')
			return;
		let nm = trim(s.name || '');
		if (nm == lan_dev && (trim(s.type || '') == 'bridge' || s.ports != null))
			sec = s['.name'] || '';
	});
	let ports = [];
	if (sec != '')
		ports = parse_eth_ports(c.get('network', sec, 'ports'));
	else if (eth_port_num(lan_dev) >= 0)
		ports = [ lan_dev ];
	return { device: lan_dev, section: sec, ports: ports };
}

function wan_interface_names(c, primary, old_dev) {
	let zones = firewall_zone_map();
	let out = [];
	if (primary != '' && c.get('network', primary) != null)
		push(out, primary);
	c.foreach('network', 'interface', (s) => {
		let name = s['.name'];
		if (!name || name == 'lan' || name == 'loopback' || arr_has(out, name))
			return;
		let dev = trim(s.device || s.ifname || '');
		let first = trim(split(dev, /\s+/)[0] || '');
		let zone = zones[name] || (match(name, /^wan/) ? 'wan' : '');
		if (zone == 'wan' && (first == old_dev || name == primary))
			push(out, name);
	});
	return out;
}

function cmd_portcfg_get() {
	let c = uci_cursor('network');
	let dev_names = collect_phys_devices(c);
	let devices = [];
	for (let d in dev_names)
		push(devices, port_link_info(d));
	let lan = lan_bridge_info(c);
	let wan_iface = find_wan_iface(c);
	let has_wan = (c.get('network', wan_iface) != null);
	let wan_port = has_wan ? wan_device(c, wan_iface) : '';
	if (eth_port_num(wan_port) < 0)
		wan_port = '';
	if (has_wan && wan_port == '' && arr_has(dev_names, 'eth1'))
		wan_port = 'eth1';
	return ok({
		devices: devices,
		lanIface: 'lan',
		lanDevice: lan.device,
		lanPorts: lan.ports,
		wanIface: has_wan ? wan_iface : '',
		wanPort: wan_port,
		hasWan: has_wan
	});
}

function cmd_portcfg_set(body) {
	let data = parse_json_body(body);
	if (!data)
		return fail('invalid request');
	let c = uci_cursor('network');
	let all = collect_phys_devices(c);
	let lan_ports = [];
	for (let x in as_list(data.lanPorts)) {
		let d = trim(x || '');
		if (eth_port_num(d) < 0)
			return fail('网口名称无效');
		if (!arr_has(all, d))
			return fail('网口不存在：' + d);
		if (!arr_has(lan_ports, d))
			push(lan_ports, d);
	}
	lan_ports = sort_eth_ports(lan_ports);
	if (length(lan_ports) == 0)
		return fail('至少保留一个 LAN 网口');
	let wan_iface = find_wan_iface(c);
	let has_wan = (c.get('network', wan_iface) != null);
	let wan_port = trim(data.wanPort || '');
	if (has_wan) {
		if (eth_port_num(wan_port) < 0)
			return fail('请选择一个 WAN 网口');
		if (!arr_has(all, wan_port))
			return fail('网口不存在：' + wan_port);
		if (arr_has(lan_ports, wan_port))
			return fail('同一网口不能同时分配给 LAN 和 WAN');
	}
	else {
		wan_port = '';
	}
	let lan = lan_bridge_info(c);
	if (lan.section == '')
		return fail('未找到 LAN 网桥配置');
	let old_wan_dev = has_wan ? wan_device(c, wan_iface) : '';
	let lan_changed = (join(',', lan.ports) != join(',', lan_ports));
	let wan_changed = (has_wan && wan_port != old_wan_dev);
	if (!lan_changed && !wan_changed)
		return ok({ unchanged: true, lanPorts: lan.ports, wanPort: old_wan_dev, rollback: false });
	let wan_ifaces = has_wan ? wan_interface_names(c, wan_iface, old_wan_dev) : [];
	let rb = net_rollback_arm([ 'network', 'sbe-wan-txwatch' ], 90, '/etc/init.d/sbe-wan-txwatch restart; /etc/init.d/sbe-10g-offload apply');
	if (lan_changed) {
		c.delete('network', lan.section, 'ports');
		c.set('network', lan.section, 'ports', lan_ports);
	}
	if (has_wan) {
		for (let name in wan_ifaces) {
			if (c.get('network', name) == null)
				continue;
			let use_ifname = (c.get('network', name, 'device') == null && c.get('network', name, 'ifname') != null);
			c.set('network', name, use_ifname ? 'ifname' : 'device', wan_port);
		}
	}
	c.commit('network');
	if (has_wan && wan_changed) {
		let tw = uci_cursor('sbe-wan-txwatch');
		let tw_changed = false;
		tw.foreach('sbe-wan-txwatch', 'watchdog', (s) => {
			if (trim(s.device || '') != wan_port) {
				tw.set('sbe-wan-txwatch', s['.name'], 'device', wan_port);
				tw_changed = true;
			}
		});
		if (tw_changed)
			tw.commit('sbe-wan-txwatch');
	}
	let cmds = '/etc/init.d/network reload; /etc/init.d/dnsmasq restart; /etc/init.d/firewall reload';
	if (has_wan && wan_changed)
		cmds += '; /etc/init.d/sbe-wan-txwatch restart';
	cmds += '; /etc/init.d/sbe-10g-offload apply';
	reload_bg(cmds);
	return ok({ unchanged: false, lanPorts: lan_ports, wanPort: wan_port, wanIfaces: wan_ifaces, rollback: rb });
}

/* ---------------- dispatch ---------------- */

let cmd = ARGV[0] || '';
let body = ARGV[1] || '';
let out;

if (cmd == 'ports')
	out = cmd_ports();
else if (cmd == 'lan-get')
	out = cmd_lan_get();
else if (cmd == 'lan-set')
	out = cmd_lan_set(body);
else if (cmd == 'dns-get')
	out = cmd_dns_get();
else if (cmd == 'dns-set')
	out = cmd_dns_set(body);
else if (cmd == 'softsource-list')
	out = cmd_softsource_list();
else if (cmd == 'softsource-get')
	out = cmd_softsource_get();
else if (cmd == 'softsource-set')
	out = cmd_softsource_set(body);
else if (cmd == 'pppoe-get')
	out = cmd_pppoe_get();
else if (cmd == 'pppoe-set')
	out = cmd_pppoe_set(body);
else if (cmd == 'client-get')
	out = cmd_client_get();
else if (cmd == 'client-set')
	out = cmd_client_set(body);
else if (cmd == 'gateway-set')
	out = cmd_gateway_set(body);
else if (cmd == 'wizard-status')
	out = cmd_wizard_status();
else if (cmd == 'net-confirm') {
	net_rollback_confirm();
	out = ok({ confirmed: true });
}
else if (cmd == 'portcfg-get')
	out = cmd_portcfg_get();
else if (cmd == 'portcfg-set')
	out = cmd_portcfg_set(body);
else
	out = fail('unknown command');

print(sprintf('%J\n', out));
