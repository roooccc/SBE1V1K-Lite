#!/usr/bin/ucode
'use strict';

import { readfile, access } from 'fs';
import { cursor } from 'uci';
import {
	trim, is_random_mac, lookup_vendors, wiro_read_aliases,
	wiro_main_devices, enrich_device_list
} from 'sbelite';

function enrich_one(item, aliases, main_devs, vendors) {
	if (!item || !item.mac)
		return item;
	let ml = lc(item.mac);
	let a = aliases[ml] || { alias: '', note: '' };
	let md = main_devs[ml] || { ip: '', host: '', alias: '', note: '' };
	let v = vendors[ml] || '';

	// Merge IP from main router if missing on mesh node
	if ((!item.ip || length(trim(item.ip)) == 0) && md.ip)
		item.ip = md.ip;

	let eff_alias = a.alias || md.alias || '';
	let eff_note = a.note || md.note || '';
	let real_host = (item.hostname && length(trim(item.hostname)) > 0 && item.hostname != '*') ? trim(item.hostname) : (md.host || '');

	item.alias = eff_alias;
	item.note = eff_note;
	item.vendor = v;
	item.device_name = real_host;
	item.is_random_mac = is_random_mac(ml);

	// Priority: custom alias > concrete device hostname > OUI brand > unknown
	if (eff_alias && length(eff_alias) > 0)
		item.hostname = eff_alias;
	else if (real_host && length(real_host) > 0)
		item.hostname = real_host;
	else if (v && length(v) > 0)
		item.hostname = v;
	else
		item.hostname = '未知设备';
	return item;
}

let raw = readfile('/dev/stdin');
if (!raw || length(trim(raw)) == 0) {
	print(ARGV[0] == '--single' ? '{"client":{}}\n' : '{"clients":[]}\n');
	exit(0);
}

let data;
try {
	data = json(raw);
} catch (e) {
	print(raw);
	exit(0);
}

let aliases = wiro_read_aliases(cursor());
let main_devs = wiro_main_devices(cursor(), '/tmp/wiro_main_leases.json', 10);

if (ARGV[0] == '--single') {
	let obj = data.client ? data.client : data;
	let vendors = obj.mac ? lookup_vendors([ obj.mac ]) : {};
	enrich_one(obj, aliases, main_devs, vendors);
	print(sprintf('%J\n', { client: obj }));
}
else if (ARGV[0] == '--lanctrl') {
	let c_net = cursor();
	let lan_gw = '';
	if (access('/etc/config/network')) {
		c_net.load('network');
		lan_gw = trim(c_net.get('network', 'lan', 'gateway') || '');
	}
	print(sprintf('%J\n', enrich_device_list(data, aliases, main_devs, lan_gw)));
}
else {
	let list = data.clients || [];
	let macs = [];
	for (let item in list) {
		if (item && item.mac)
			push(macs, item.mac);
	}
	let vendors = lookup_vendors(macs);
	for (let item in list)
		enrich_one(item, aliases, main_devs, vendors);
	data.clients = list;
	print(sprintf('%J\n', data));
}
