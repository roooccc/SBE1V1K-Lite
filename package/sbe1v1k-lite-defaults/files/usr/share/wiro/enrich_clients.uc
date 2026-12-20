#!/usr/bin/ucode
'use strict';

import { readfile, access } from 'fs';
import { cursor } from 'uci';
import {
	trim, lookup_vendors, wiro_read_aliases, wiro_main_devices,
	enrich_client_record, enrich_device_list
} from 'sbelite';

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
	enrich_client_record(obj, aliases, main_devs, vendors, '', { fill_meta: true, unknown_hostname: true });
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
		enrich_client_record(item, aliases, main_devs, vendors, '', { fill_meta: true, unknown_hostname: true });
	data.clients = list;
	print(sprintf('%J\n', data));
}
