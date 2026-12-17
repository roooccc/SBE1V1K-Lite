#!/usr/bin/ucode
'use strict';

import { readfile, writefile, access } from 'fs';
import { cursor } from 'uci';
import {
	trim, parse_arp, lookup_vendors, wiro_read_aliases, wiro_main_devices
} from 'sbelite';

// Only write /tmp/dhcp.leases on Mesh/AP nodes where local LAN DHCP is disabled
let c = cursor();
c.load('dhcp');
c.load('network');
if (c.get('dhcp', 'lan', 'ignore') != '1')
	exit(0);

let gw = trim(c.get('network', 'lan', 'gateway') || '');
let devices = wiro_main_devices(c, '/tmp/wiro_main_leases.json', 10);

// Also merge local ARP entries (e.g. gateway itself or wired devices)
let arp = parse_arp(readfile('/proc/net/arp') || '');
for (let mac, a in arp) {
	if (!devices[mac])
		devices[mac] = { ip: a.ip, host: '', alias: '', note: '' };
	else if (!devices[mac].ip)
		devices[mac].ip = a.ip;
	if (a.ip == gw && !devices[mac].host)
		devices[mac].host = '主路由';
}

// Merge local custom aliases (/etc/config/wiro_devices) — highest priority
let aliases = wiro_read_aliases(c);
for (let mac, a in aliases) {
	if (!devices[mac])
		devices[mac] = { ip: '', host: '', alias: '', note: '' };
	if (a.alias)
		devices[mac].alias = a.alias;
	if (a.note)
		devices[mac].note = a.note;
}

let all_macs = [];
for (let mac, info in devices)
	push(all_macs, mac);
let vendors = lookup_vendors(all_macs);

let expiry = time() + 86400;
let lines = [];
for (let mac, info in devices) {
	if (!info.ip || length(info.ip) == 0)
		continue;
	let name = info.alias || info.host || vendors[mac] || '*';
	// DHCP leases format is space-delimited; remove whitespace from name
	name = replace(trim(name), /\s+/g, '');
	if (length(name) == 0)
		name = '*';
	push(lines, `${expiry} ${mac} ${info.ip} ${name} 01:${mac}`);
}

let content = length(lines) > 0 ? (join('\n', lines) + '\n') : '';
writefile('/tmp/dhcp.leases.wiro', content);
system('mv -f /tmp/dhcp.leases.wiro /tmp/dhcp.leases');
