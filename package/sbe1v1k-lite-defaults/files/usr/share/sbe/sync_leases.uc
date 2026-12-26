#!/usr/bin/ucode
'use strict';

import { readfile, writefile, access } from 'fs';
import { cursor } from 'uci';
import {
	trim, parse_arp, lookup_vendors, mesh_read_aliases, mesh_main_devices,
	merge_client_sources, sbe_run_dir, ensure_private_dir
} from 'sbelite';

// Only write /tmp/dhcp.leases on Mesh/AP nodes where local LAN DHCP is disabled
let c = cursor();
c.load('dhcp');
c.load('network');
if (c.get('dhcp', 'lan', 'ignore') != '1')
	exit(0);

let gw = trim(c.get('network', 'lan', 'gateway') || '');
let main_devs = mesh_main_devices(c, null, 10);
let arp = parse_arp(readfile('/proc/net/arp') || '');
let aliases = mesh_read_aliases(c);
let devices = merge_client_sources({}, arp, {}, main_devs, aliases, { gw: gw, gw_host: '主路由' });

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
let run = sbe_run_dir();
if (!ensure_private_dir(run))
	exit(0);
let tmp_file = run + '/dhcp.leases.sbe';
writefile(tmp_file, content);
system(sprintf("mv -f '%s' /tmp/dhcp.leases", tmp_file));
