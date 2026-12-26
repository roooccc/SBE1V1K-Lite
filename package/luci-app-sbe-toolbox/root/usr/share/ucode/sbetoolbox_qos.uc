'use strict';

import { writefile, access } from 'fs';
import { cursor } from 'uci';
import {
	trim, run_cmd, find_wan_iface, wan_device, is_random_mac, lookup_vendors
} from 'sbelite';
import { get_neigh_map } from 'sbetoolbox_device';

export function valid_ifname(s) {
	return match(s || '', /^[A-Za-z0-9_.-]+$/) != null;
};

function get_wan_phys_dev() {
	let c = cursor();
	let iface = find_wan_iface(c);
	let dev = wan_device(c, iface);
	return valid_ifname(dev) ? dev : 'eth1';
}

export function parse_qdisc_stats(raw) {
	let out = { active: false, game_bytes: 0, game_pkts: 0, norm_bytes: 0, norm_pkts: 0 };
	let arr = null;
	try { arr = json(raw); } catch (e) { arr = null; }
	if (type(arr) != 'array') return out;
	for (let q in arr) {
		if (type(q) != 'object') continue;
		let kind = '' + (q.kind || '');
		let handle = trim('' + (q.handle || ''));
		/* tc -j -s qdisc prints bytes/packets at the qdisc object top level;
		 * accept a nested stats object only as a fallback. */
		let bytes_raw = q.bytes, pkts_raw = q.packets;
		if (type(q.stats) == 'object') {
			if (bytes_raw == null) bytes_raw = q.stats.bytes;
			if (pkts_raw == null) pkts_raw = q.stats.packets;
		}
		let bytes = int(bytes_raw || 0), pkts = int(pkts_raw || 0);
		if (kind == 'ppehtb' && handle == '1:') out.active = true;
		else if (kind == 'ppepfifo' && handle == '10:') { out.game_bytes = bytes; out.game_pkts = pkts; }
		else if (kind == 'ppepfifo' && handle == '20:') { out.norm_bytes = bytes; out.norm_pkts = pkts; }
	}
	return out;
};

export function get_qos_status() {
	let c = cursor();
	let enabled = (c.get('sbe_qos', 'global', 'enabled') == '1');
	let up_mbps = int(c.get('sbe_qos', 'global', 'up_mbps') || 100);
	let shape_pct = int(c.get('sbe_qos', 'global', 'shape_pct') || 92);
	let small_pkt_prio = (c.get('sbe_qos', 'global', 'small_pkt_prio') != '0');
	let game_udp_prio = (c.get('sbe_qos', 'global', 'game_udp_prio') != '0');
	let wmm_dscp = (c.get('sbe_qos', 'global', 'wmm_dscp') != '0');
	let vip_raw = c.get('sbe_qos', 'global', 'vip_mac');
	let vip_macs = [];
	if (type(vip_raw) == 'array') vip_macs = vip_raw;
	else if (type(vip_raw) == 'string' && length(trim(vip_raw)) > 0) vip_macs = [ trim(vip_raw) ];

	let wan_dev = get_wan_phys_dev();
	let q_out = run_cmd(`tc -j -s qdisc show dev ${wan_dev} 2>/dev/null`);
	let qstat = parse_qdisc_stats(q_out);
	let active = qstat.active;
	let game_bytes = qstat.game_bytes, game_pkts = qstat.game_pkts;
	let norm_bytes = qstat.norm_bytes, norm_pkts = qstat.norm_pkts;

	let neigh = get_neigh_map();
	let macs = [];
	for (let ml, d in neigh) push(macs, ml);
	let vendors = lookup_vendors(macs);
	let devices = [];
	for (let ml, d in neigh) {
		let vendor = vendors[ml] || '';
		let mac = uc(ml);
		let display = d.alias || d.host || vendor || mac;
		push(devices, {
			mac: mac,
			ip: d.ip || '',
			host: d.host || '',
			alias: d.alias || '',
			note: d.note || '',
			vendor: vendor,
			is_random_mac: is_random_mac(ml),
			display_name: display
		});
	}

	return {
		config: {
			enabled: enabled,
			up_mbps: up_mbps,
			shape_pct: shape_pct,
			small_pkt_prio: small_pkt_prio,
			game_udp_prio: game_udp_prio,
			wmm_dscp: wmm_dscp,
			vip_macs: vip_macs
		},
		hw: {
			active: active,
			wan_dev: wan_dev,
			eff_mbps: int(up_mbps * shape_pct / 100),
			game_bytes: game_bytes,
			game_pkts: game_pkts,
			norm_bytes: norm_bytes,
			norm_pkts: norm_pkts
		},
		devices: devices
	};
};

export function apply_qos(args) {
	let enabled = args.enabled ? '1' : '0';
	let up_mbps = int(args.up_mbps || 100);
	if (up_mbps < 2) up_mbps = 2;
	if (up_mbps > 2500) up_mbps = 2500;
	let shape_pct = int(args.shape_pct || 92);
	if (shape_pct < 50) shape_pct = 50;
	if (shape_pct > 100) shape_pct = 100;
	let small_pkt = (args.small_pkt_prio === false) ? '0' : '1';
	let game_udp = (args.game_udp_prio === false) ? '0' : '1';
	let wmm_dscp = (args.wmm_dscp === false) ? '0' : '1';

	if (!access('/etc/config/sbe_qos')) {
		writefile('/etc/config/sbe_qos', "config qos 'global'\n");
	}
	let c = cursor();
	if (!c.get('sbe_qos', 'global')) c.set('sbe_qos', 'global', 'qos');
	c.set('sbe_qos', 'global', 'enabled', enabled);
	c.set('sbe_qos', 'global', 'up_mbps', '' + up_mbps);
	c.set('sbe_qos', 'global', 'shape_pct', '' + shape_pct);
	c.set('sbe_qos', 'global', 'small_pkt_prio', small_pkt);
	c.set('sbe_qos', 'global', 'game_udp_prio', game_udp);
	c.set('sbe_qos', 'global', 'wmm_dscp', wmm_dscp);
	c.delete('sbe_qos', 'global', 'vip_mac');
	let clean_vips = [];
	if (type(args.vip_macs) == 'array') {
		for (let m in args.vip_macs) {
			let s = uc(trim('' + m));
			if (match(s, /^([0-9A-F]{2}:){5}[0-9A-F]{2}$/)) push(clean_vips, s);
		}
	}
	if (length(clean_vips) > 0) c.set('sbe_qos', 'global', 'vip_mac', clean_vips);
	c.commit('sbe_qos');

	run_cmd('/etc/init.d/sbe-qos enable >/dev/null 2>&1; /etc/init.d/sbe-qos restart >/dev/null 2>&1');
	return {
		ok: true,
		enabled: (enabled == '1'),
		message: (enabled == '1')
			? `高通 PPE 硬件 QoS 已开启（WAN 出口上限 ${int(up_mbps * shape_pct / 100)} Mbps，游戏队列已激活）`
			: '游戏低延迟（硬件 QoS）已关闭，已恢复原生直通'
	};
};
