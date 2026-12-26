'use strict';

import { readfile, writefile, access } from 'fs';
import { cursor } from 'uci';
import {
	trim, valid_ipv4, run_cmd, spawn_bg, is_random_mac, lookup_vendors,
	net_rollback_arm
} from 'sbelite';
import { get_neigh_map } from 'sbetoolbox_device';

const PRE_NET_FILE = '/etc/sbe-mesh-pre-net.json';

function ubus_json(cmd) {
	let raw = trim(run_cmd(cmd + ' 2>/dev/null') || '');
	if (raw == '')
		return null;
	try {
		let doc = json(raw);
		return (type(doc) == 'object') ? doc : null;
	} catch (e) {
		return null;
	}
};

function iwinfo_call(method, payload) {
	if (method != 'devices' && method != 'info' && method != 'assoclist')
		return null;
	let cmd = 'ubus call iwinfo ' + method;
	if (payload != null)
		cmd += " '" + replace(sprintf('%J', payload), /'/g, "'\\''") + "'";
	return ubus_json(cmd);
};

function opmode_type(mode) {
	mode = '' + (mode || '');
	if (mode == 'Master') return 'AP';
	if (mode == 'Mesh Point') return 'mesh point';
	if (mode == 'Client') return 'managed';
	if (mode == 'Ad-Hoc') return 'IBSS';
	if (mode == 'Master (VLAN)') return 'AP/VLAN';
	if (mode == 'Monitor') return 'monitor';
	if (mode == 'WDS') return 'WDS';
	if (mode == 'P2P Client') return 'P2P-client';
	if (mode == 'P2P Go') return 'P2P-GO';
	if (mode == 'Unknown') return '';
	return lc(trim(mode));
};

function htmode_width(htmode) {
	htmode = '' + (htmode || '');
	if (htmode == 'NOHT')
		return '20 MHz';
	let m = match(htmode, /^(HT|VHT|HE|EHT)([0-9]+([+][0-9]+)?)$/);
	return m ? (m[2] + ' MHz') : '';
};

function mld_ifname_map(c) {
	let map = {};
	if (!c)
		return map;
	c.foreach('wireless', 'wifi-mld', (s) => {
		let name = trim('' + (s.ifname || ''));
		if (match(name, /^[A-Za-z0-9_.-]+$/))
			map[name] = true;
	});
	return map;
};

function rate_obj(r) {
	if (type(r) != 'object')
		r = {};
	return {
		rate: int(r.rate || 0),
		mhz: int(r.mhz || 0),
		mcs: int(r.mcs || 0),
		nss: int(r.nss || 0),
		ht: int(r.ht || 0) ? 1 : 0,
		vht: int(r.vht || 0) ? 1 : 0,
		he: int(r.he || 0) ? 1 : 0,
		eht: int(r.eht || 0) ? 1 : 0
	};
};

function list_wireless_ifaces(c) {
	let doc = iwinfo_call('devices');
	if (!doc || type(doc.devices) != 'array')
		return [];
	let mlds = mld_ifname_map(c);
	let ifaces = [];
	let seen = {};
	for (let d in doc.devices) {
		let name = trim('' + (d || ''));
		if (!match(name, /^[A-Za-z0-9_.-]+$/) || seen[name])
			continue;
		seen[name] = true;
		let info = iwinfo_call('info', { device: name });
		if (!info || info.mode == null)
			continue;
		push(ifaces, {
			ifname: name,
			ssid: (info.ssid != null) ? ('' + info.ssid) : '',
			type: opmode_type(info.mode),
			channel: (info.channel != null && int(info.channel) > 0) ? ('' + int(info.channel)) : '',
			width: htmode_width(info.htmode),
			freq: int(info.frequency || 0),
			mld: (mlds[name] == true)
		});
	}
	return ifaces;
};

function parse_stations(ifname) {
	if (!match(ifname, /^[A-Za-z0-9_.-]+$/))
		return [];
	let doc = iwinfo_call('assoclist', { device: ifname });
	if (!doc || type(doc.results) != 'array')
		return [];
	let stas = [];
	for (let s in doc.results) {
		if (type(s) != 'object')
			continue;
		let mac = lc(trim('' + (s.mac || '')));
		if (!match(mac, /^([0-9a-f]{2}:){5}[0-9a-f]{2}$/))
			continue;
		push(stas, {
			mac: mac,
			signal: (s.signal != null) ? int(s.signal) : 0,
			tx_rate: rate_obj(s.tx),
			rx_rate: rate_obj(s.rx),
			inactive_ms: int(s.inactive || 0),
			plink: (s['mesh plink'] != null) ? ('' + s['mesh plink']) : ''
		});
	}
	return stas;
};

function set_or_delete(c, cfg, sec, opt, val) {
	if (val == null || val === '')
		c.delete(cfg, sec, opt);
	else
		c.set(cfg, sec, opt, val);
}

function save_pre_node_net(c) {
	if (access(PRE_NET_FILE))
		return;
	let st = {
		lan_ip: c.get('network', 'lan', 'ipaddr'),
		lan_gw: c.get('network', 'lan', 'gateway'),
		lan_dns: c.get('network', 'lan', 'dns'),
		dhcp_ignore: c.get('dhcp', 'lan', 'ignore'),
		dhcp_dhcpv6: c.get('dhcp', 'lan', 'dhcpv6'),
		dhcp_ra: c.get('dhcp', 'lan', 'ra')
	};
	writefile(PRE_NET_FILE, sprintf('%J\n', st));
}

function node_net_restore_needed() {
	if (access(PRE_NET_FILE))
		return true;
	if (access('/etc/config/dhcp')) {
		let c = cursor();
		c.load('dhcp');
		if (c.get('dhcp', 'lan', 'ignore') == '1')
			return true;
	}
	return false;
}

function restore_pre_node_net(c) {
	if (access(PRE_NET_FILE)) {
		let raw = readfile(PRE_NET_FILE);
		let st = null;
		try { st = json(raw); } catch (e) {}
		if (st) {
			if (access('/etc/config/network'))
				c.load('network');
			if (c.get('network', 'lan') != null) {
				set_or_delete(c, 'network', 'lan', 'ipaddr', st.lan_ip);
				set_or_delete(c, 'network', 'lan', 'gateway', st.lan_gw);
				set_or_delete(c, 'network', 'lan', 'dns', st.lan_dns);
				c.commit('network');
			}
			if (access('/etc/config/dhcp'))
				c.load('dhcp');
			if (c.get('dhcp', 'lan') != null) {
				set_or_delete(c, 'dhcp', 'lan', 'ignore', st.dhcp_ignore);
				set_or_delete(c, 'dhcp', 'lan', 'dhcpv6', st.dhcp_dhcpv6);
				set_or_delete(c, 'dhcp', 'lan', 'ra', st.dhcp_ra);
				c.commit('dhcp');
			}
			system('rm -f ' + PRE_NET_FILE);
			return true;
		}
	}
	// No backup (e.g. configured before this feature): at least re-enable LAN DHCP.
	if (access('/etc/config/dhcp')) {
		c.load('dhcp');
		if (c.get('dhcp', 'lan', 'ignore') == '1') {
			c.delete('dhcp', 'lan', 'ignore');
			c.delete('dhcp', 'lan', 'dhcpv6');
			c.delete('dhcp', 'lan', 'ra');
			c.commit('dhcp');
			return true;
		}
	}
	return false;
}

function mesh_reload_cmd(restored) {
	let parts = [ 'sleep 1' ];
	if (restored)
		push(parts, '/etc/init.d/network reload', '/etc/init.d/dnsmasq restart', '/etc/init.d/odhcpd restart');
	push(parts, 'wifi reload', '/etc/init.d/sbe-mesh-accel restart');
	return join('; ', parts);
}

export function get_mesh_status() {
	let c = cursor();
	c.load('wireless');
	c.load('network');
	c.load('dhcp');

	let mesh_sec = null;
	let mesh_cfg = { enabled: false, section: 'mesh6g', mesh_id: 'sbe1v1k-bh', has_key: false, channel: '37', htmode: 'EHT320', gate_announce: false };
	c.foreach('wireless', 'wifi-iface', (s) => {
		if (s.mode == 'mesh') {
			mesh_sec = s['.name'];
			mesh_cfg.section = mesh_sec;
			mesh_cfg.enabled = (s.disabled != '1');
			mesh_cfg.mesh_id = s.mesh_id || 'sbe1v1k-bh';
			mesh_cfg.has_key = (s.key != null && length(s.key) > 0);
			mesh_cfg.gate_announce = (s.mesh_gate_announcements == '1');
		}
	});
	mesh_cfg.channel = c.get('wireless', 'radio0_band2', 'channel') || '37';
	mesh_cfg.htmode = c.get('wireless', 'radio0_band2', 'htmode') || 'EHT320';

	let lan_ip = c.get('network', 'lan', 'ipaddr') || '';
	let lan_gw = c.get('network', 'lan', 'gateway') || '';
	let dhcp_ignore = (c.get('dhcp', 'lan', 'ignore') == '1');

	let role = 'standalone';
	if (mesh_cfg.enabled) {
		role = dhcp_ignore ? 'node' : 'main';
	}

	let ifaces = list_wireless_ifaces(c);
	let mesh_if = null;
	let peers = [];
	for (let iface in ifaces) {
		if (iface.type == 'mesh point') {
			mesh_if = iface;
			peers = parse_stations(iface.ifname);
			break;
		}
	}

	return {
		role: role,
		lan_ip: lan_ip,
		lan_gw: lan_gw,
		dhcp_disabled: dhcp_ignore,
		config: mesh_cfg,
		runtime: mesh_if,
		peers: peers
	};
};

export function apply_mesh(args) {
	let role = args.role || 'standalone';
	let mesh_id = trim(args.mesh_id || 'sbe1v1k-bh');
	let mesh_key = args.mesh_key || '';
	let channel = '' + (args.channel || '37');
	let htmode = args.htmode || 'EHT320';
	let node_ip = trim(args.node_ip || '');
	let main_gw = trim(args.main_gw || '');
	let node_slot = int(args.node_slot || 1);

	if (role != 'standalone' && role != 'main' && role != 'node')
		return { ok: false, error: '无效的 Mesh 角色' };
	if (role != 'standalone' && length(mesh_id) < 2)
		return { ok: false, error: 'Mesh ID 至少需要 2 个字符' };
	if (!match(channel, /^[0-9]{1,3}$/) || int(channel) < 1 || int(channel) > 233)
		return { ok: false, error: '无效的信道' };
	if (htmode != 'EHT320' && htmode != 'EHT160' && htmode != 'EHT80' &&
	    htmode != 'HE160' && htmode != 'HE80' && htmode != 'VHT80' && htmode != 'VHT160')
		return { ok: false, error: '无效的频宽模式' };
	if (length(mesh_key) > 0 && length(mesh_key) < 8)
		return { ok: false, error: 'Mesh 密码至少需要 8 位' };
	if (node_slot != 1 && node_slot != 2)
		return { ok: false, error: '无效的节点槽位' };
	if (node_ip != '' && !valid_ipv4(node_ip))
		return { ok: false, error: '节点 IP 格式错误' };
	if (main_gw != '' && !valid_ipv4(main_gw))
		return { ok: false, error: '主路由网关格式错误' };
	if (role == 'node') {
		if (!valid_ipv4(node_ip))
			return { ok: false, error: '子路由模式需要填写本机管理 IP' };
		if (!valid_ipv4(main_gw))
			return { ok: false, error: '子路由模式需要填写主路由 IP' };
		if (node_ip == main_gw)
			return { ok: false, error: '本机管理 IP 不能与主路由 IP 相同' };
	}

	let c = cursor();
	c.load('wireless');

	let mesh_sec = null;
	c.foreach('wireless', 'wifi-iface', (s) => {
		if (s.mode == 'mesh') mesh_sec = s['.name'];
	});
	if (!mesh_sec) {
		mesh_sec = 'mesh6g';
		c.set('wireless', mesh_sec, 'wifi-iface');
	}

	if (role == 'standalone') {
		c.set('wireless', mesh_sec, 'disabled', '1');
		let restored = node_net_restore_needed();
		let files = [ 'wireless' ];
		if (restored) push(files, 'network', 'dhcp');
		net_rollback_arm(files, 90);
		if (restored) restore_pre_node_net(c);
		c.commit('wireless');
		spawn_bg(mesh_reload_cmd(restored));
		return { ok: true, message: '已切换为单机模式（6GHz Mesh 已停用），无线正在重载' };
	}

	// Ensure 6G radio is EHT320/EHT160 on chosen channel
	c.set('wireless', 'radio0_band2', 'channel', channel);
	c.set('wireless', 'radio0_band2', 'htmode', htmode);
	c.set('wireless', 'radio0_band2', 'disabled', '0');

	c.set('wireless', mesh_sec, 'device', 'radio0_band2');
	c.set('wireless', mesh_sec, 'network', 'lan');
	c.set('wireless', mesh_sec, 'mode', 'mesh');
	c.set('wireless', mesh_sec, 'mesh_id', mesh_id);
	c.set('wireless', mesh_sec, 'encryption', 'sae');
	if (length(mesh_key) >= 8) {
		c.set('wireless', mesh_sec, 'key', mesh_key);
	} else {
		let cur_key = c.get('wireless', mesh_sec, 'key');
		if (!cur_key || length(cur_key) < 8)
			return { ok: false, error: '首次启用 Mesh 需设置至少 8 位密码' };
	}
	c.set('wireless', mesh_sec, 'mesh_fwding', '1');
	c.set('wireless', mesh_sec, 'mesh_rssi_threshold', '0');
	c.set('wireless', mesh_sec, 'disabled', '0');

	if (role == 'main') {
		c.set('wireless', mesh_sec, 'mesh_gate_announcements', '1');
		let restored = node_net_restore_needed();
		let files = [ 'wireless' ];
		if (restored) push(files, 'network', 'dhcp');
		net_rollback_arm(files, 90);
		if (restored) restore_pre_node_net(c);
		c.commit('wireless');
		spawn_bg(mesh_reload_cmd(restored));
		return { ok: true, message: '已应用 6GHz Mesh 主节点配置，无线与加速规则正在重载' };
	}

	// Node mode
	c.set('wireless', mesh_sec, 'mesh_gate_announcements', '0');
	// Stagger 2.4G and 5G channels to avoid co-channel interference with main (ch1 / ch36)
	let ch2g = (node_slot == 2) ? '11' : '6';
	c.set('wireless', 'radio0_band0', 'channel', ch2g);
	c.set('wireless', 'radio0_band1', 'channel', '149');

	c.load('network');
	c.load('dhcp');
	save_pre_node_net(c);
	net_rollback_arm([ 'wireless', 'dhcp', 'network', 'firewall' ], 90);
	c.commit('wireless');

	c.set('dhcp', 'lan', 'ignore', '1');
	c.set('dhcp', 'lan', 'dhcpv6', 'disabled');
	c.set('dhcp', 'lan', 'ra', 'disabled');
	c.commit('dhcp');

	let old_ip = trim(c.get('network', 'lan', 'ipaddr') || '');
	let old_gw = trim(c.get('network', 'lan', 'gateway') || '');
	c.set('network', 'lan', 'ipaddr', node_ip);
	c.set('network', 'lan', 'gateway', main_gw);
	c.set('network', 'lan', 'dns', main_gw);
	c.commit('network');
	let net_changed = (old_ip != node_ip || old_gw != main_gw);

	if (net_changed) {
		spawn_bg('sleep 1; /etc/init.d/dnsmasq restart; /etc/init.d/odhcpd restart; /etc/init.d/network reload; wifi reload; /etc/init.d/sbe-mesh-accel restart');
		return { ok: true, message: `已应用 Mesh 子节点配置并修改 IP 为 ${node_ip}，请稍后通过新地址访问` };
	}
	return { ok: true, message: '已应用 6GHz Mesh 子节点配置（已关闭子节点 DHCP 并错开 2.4G/5G 信道），无线正在重载' };
};

export function get_roaming_status() {
	let c = cursor();
	c.load('wireless');

	let k = false, v = false, r = false, md = '4f57', rssi_thresh = 0, protect_2g = true;
	let ap_count = 0;

	c.foreach('wireless', 'wifi-iface', (s) => {
		if (s.mode != 'ap' || s.disabled == '1') return;
		let is_2g = (s.device == 'radio0_band0');
		if (!is_2g) {
			ap_count++;
			if (s.ieee80211k == '1') k = true;
			if (s.bss_transition == '1') v = true;
			if (s.ieee80211r == '1') r = true;
			if (s.mobility_domain) md = s.mobility_domain;
			if (s.rssi_reject_assoc_rssi) rssi_thresh = int(s.rssi_reject_assoc_rssi);
		} else {
			if (s.ieee80211r == '1') protect_2g = false;
		}
	});

	let ifaces = list_wireless_ifaces(c);
	let neigh = get_neigh_map();
	let clients = [];
	let all_macs = [];
	for (let iface in ifaces) {
		if (iface.type != 'AP') continue;
		let band = iface.freq >= 5900 ? '6GHz' : (iface.freq >= 5000 ? '5GHz' : '2.4GHz');
		for (let st in parse_stations(iface.ifname)) {
			let n = neigh[st.mac] || { ip: '', host: '', alias: '', note: '' };
			push(all_macs, st.mac);
			push(clients, {
				ifname: iface.ifname,
				ssid: iface.ssid,
				band: band,
				width: iface.width,
				mld: iface.mld,
				mac: st.mac,
				ip: n.ip || '',
				host: n.host || '',
				alias: n.alias || '',
				note: n.note || '',
				vendor: '',
				is_random_mac: is_random_mac(st.mac),
				signal: st.signal,
				tx_rate: st.tx_rate,
				rx_rate: st.rx_rate,
				inactive_ms: st.inactive_ms
			});
		}
	}
	let vendors = lookup_vendors(all_macs);
	for (let cl in clients) {
		cl.vendor = vendors[cl.mac] || '';
		cl.display_name = cl.alias || cl.host || cl.vendor || cl.mac;
	}

	return {
		config: {
			ieee80211k: k,
			ieee80211v: v,
			ieee80211r: r,
			mobility_domain: md,
			rssi_threshold: rssi_thresh,
			protect_2g_iot: protect_2g
		},
		ap_count: ap_count,
		clients: clients
	};
};

export function apply_roaming(args) {
	let k = args.ieee80211k ? '1' : '0';
	let v = args.ieee80211v ? '1' : '0';
	let r = args.ieee80211r ? '1' : '0';
	let md = trim(args.mobility_domain || '4f57');
	let rssi_raw = trim('' + (args.rssi_threshold != null ? args.rssi_threshold : 0));
	let rssi = int(rssi_raw);
	let protect_2g = (args.protect_2g_iot != false);

	if (r == '1' && !match(md, /^[0-9a-fA-F]{4}$/))
		return { ok: false, error: '漫游域 (Mobility Domain) 必须是 4 位十六进制字符，例如 4f57' };
	if (!match(rssi_raw, /^-?[0-9]{1,3}$/) || rssi < -100 || rssi > 0)
		return { ok: false, error: '弱信号阈值必须在 -100 到 0 之间' };

	let c = cursor();
	c.load('wireless');
	let updated = 0;

	c.foreach('wireless', 'wifi-iface', (s) => {
		if (s.mode != 'ap') return;
		let name = s['.name'];
		let is_2g = (s.device == 'radio0_band0');

		c.set('wireless', name, 'ieee80211k', k);
		c.set('wireless', name, 'bss_transition', v);
		if (v == '1') {
			c.set('wireless', name, 'wnm_sleep_mode', '1');
		} else {
			c.delete('wireless', name, 'wnm_sleep_mode');
		}

		if (r == '1' && !(is_2g && protect_2g)) {
			c.set('wireless', name, 'ieee80211r', '1');
			c.set('wireless', name, 'mobility_domain', lc(md));
			c.set('wireless', name, 'ft_over_ds', '0');
			c.set('wireless', name, 'ft_psk_generate_local', '1');
		} else {
			c.set('wireless', name, 'ieee80211r', '0');
			c.delete('wireless', name, 'mobility_domain');
			c.delete('wireless', name, 'ft_over_ds');
			c.delete('wireless', name, 'ft_psk_generate_local');
		}

		if (rssi < 0 && !(is_2g && protect_2g)) {
			c.set('wireless', name, 'rssi_reject_assoc_rssi', '' + rssi);
			c.set('wireless', name, 'disassoc_low_ack', '1');
		} else {
			c.delete('wireless', name, 'rssi_reject_assoc_rssi');
			c.set('wireless', name, 'disassoc_low_ack', '0');
		}
		updated++;
	});

	net_rollback_arm([ 'wireless' ], 90);
	c.commit('wireless');
	spawn_bg('sleep 1; wifi reload');
	return { ok: true, updated: updated, message: `已更新 ${updated} 个 AP 接口的漫游参数，无线正在平滑重载` };
};
