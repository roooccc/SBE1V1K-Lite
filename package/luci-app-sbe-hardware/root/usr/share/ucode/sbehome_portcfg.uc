'use strict';

// Homepage NIC role assignment (LAN bridge ports / WAN device).
import { access } from 'fs';
import { trim, as_list, arr_has, parse_json_body, reload_bg } from 'sbelite_core';
import { net_rollback_arm } from 'sbelite_core';
import {
	ok, fail, uci_cursor, find_wan_iface, wan_device, read_port_status
} from 'sbehome_common';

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
	let st = read_port_status(dev);
	return {
		name: dev,
		present: st.present,
		linkState: st.linkState,
		linkSpeed: st.linkSpeed,
		macAddress: st.macAddress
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

export function cmd_portcfg_get() {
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
};

export function cmd_portcfg_set(body) {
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
};
