'use strict';

import { readfile, writefile, access } from 'fs';
import { cursor } from 'uci';
import {
	trim, parse_leases, parse_arp, mesh_read_aliases, mesh_main_devices,
	merge_client_sources, spawn_bg
} from 'sbelite';

export function mac_to_sec(mac) {
	return 'd_' + lc(replace(mac, /[^0-9a-fA-F]/g, ''));
};

export function set_device_name(args) {
	let mac = lc(trim(args.mac || ''));
	let alias = trim(args.alias || '');
	let note = trim(args.note || '');
	if (!match(mac, /^([0-9a-f]{2}:){5}[0-9a-f]{2}$/))
		return { ok: false, error: '无效的 MAC 地址格式' };
	if (!access('/etc/config/sbe_devices'))
		writefile('/etc/config/sbe_devices', '');
	let c = cursor();
	c.load('sbe_devices');
	let sec = mac_to_sec(mac);
	if (length(alias) == 0 && length(note) == 0) {
		c.delete('sbe_devices', sec);
	} else {
		c.set('sbe_devices', sec, 'device');
		c.set('sbe_devices', sec, 'mac', mac);
		c.set('sbe_devices', sec, 'alias', alias);
		c.set('sbe_devices', sec, 'note', note);
	}
	c.commit('sbe_devices');
	if (access('/usr/share/sbe/sync_leases.uc'))
		spawn_bg('/usr/share/sbe/sync_leases.uc');
	return { ok: true, mac: mac, alias: alias, note: note, message: alias ? `已将设备名称保存为「${alias}」` : '已清除自定义名称' };
};

export function get_neigh_map() {
	let c = cursor();
	let leases = parse_leases(readfile('/tmp/dhcp.leases') || '');
	let arp = parse_arp(readfile('/proc/net/arp') || '');
	let main_devs = mesh_main_devices(c, '/tmp/sbe_main_leases.json', 10);
	let aliases = mesh_read_aliases(c);
	return merge_client_sources(leases, arp, null, main_devs, aliases);
};
