'use strict';

// Shared helpers for the SBE1V1K-Lite homepage/network-wizard backend.
import { readfile, access } from 'fs';
import { cursor } from 'uci';
import {
	trim, as_list, arr_has, valid_ipv4, int_ip4, mask_prefix, prefix_mask,
	pool_bounds, pool_range, bool_true
} from 'sbelite_core';

export const DISTFEEDS = '/etc/opkg/distfeeds.conf';
export const APK_DISTFEEDS = '/etc/apk/repositories.d/distfeeds.list';

export function ok(result) {
	return { success: 0, result: (result != null) ? result : {} };
};

export function fail(msg) {
	return { success: 1, error: msg };
};

export function uci_cursor(cfg) {
	let c = cursor();
	if (access('/etc/config/' + cfg))
		c.load(cfg);
	return c;
};

export function find_wan_iface(c) {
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
};

export function wan_device(c, iface) {
	let dev = '';
	if (iface != null && c.get('network', iface) != null)
		dev = trim(c.get('network', iface, 'device') || c.get('network', iface, 'ifname') || '');
	if (dev == '')
		dev = trim(c.get('network', 'wan', 'device') || c.get('network', 'wan', 'ifname') || '');
	if (dev == '')
		return 'eth1';
	let parts = split(dev, ' ');
	return parts[0];
};

export function ensure_iface(c, iface, dev) {
	if (c.get('network', iface) == null) {
		c.set('network', iface, 'interface');
		if (dev != '')
			c.set('network', iface, 'device', dev);
	}
};

export function dhcp_lan_enabled(c) {
	return !bool_true(c.get('dhcp', 'lan', 'ignore'));
};

export function enable_lan_dhcp(c, start_off, limit) {
	if (c.get('dhcp', 'lan') == null) {
		c.set('dhcp', 'lan', 'dhcp');
		c.set('dhcp', 'lan', 'interface', 'lan');
	}
	c.delete('dhcp', 'lan', 'ignore');
	if (start_off != null)
		c.set('dhcp', 'lan', 'start', '' + start_off);
	else if (c.get('dhcp', 'lan', 'start') == null)
		c.set('dhcp', 'lan', 'start', '100');
	if (limit != null)
		c.set('dhcp', 'lan', 'limit', '' + limit);
	else if (c.get('dhcp', 'lan', 'limit') == null)
		c.set('dhcp', 'lan', 'limit', '150');
	if (c.get('dhcp', 'lan', 'leasetime') == null)
		c.set('dhcp', 'lan', 'leasetime', '12h');
};

export function disable_lan_dhcp(c) {
	if (c.get('dhcp', 'lan') == null) {
		c.set('dhcp', 'lan', 'dhcp');
		c.set('dhcp', 'lan', 'interface', 'lan');
	}
	c.set('dhcp', 'lan', 'ignore', '1');
};

export function set_lan_dhcp(c, enable, start_off, limit) {
	if (enable)
		enable_lan_dhcp(c, start_off, limit);
	else
		disable_lan_dhcp(c);
};

export function parse_dns_list(raw) {
	let list = [];
	let invalid = false;
	for (let x in as_list(raw)) {
		let t = trim(x || '');
		if (t == '')
			continue;
		if (!valid_ipv4(t)) {
			invalid = true;
			continue;
		}
		if (!arr_has(list, t))
			push(list, t);
	}
	return { list: list, invalid: invalid };
};

export function clean_dns_list(raw) {
	return parse_dns_list(raw).list;
};

export function read_port_status(dev) {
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
	return {
		present: present,
		up: up,
		linkState: up ? 'UP' : 'DOWN',
		linkSpeed: up ? speed_str : '',
		speed: speed,
		macAddress: present ? trim(readfile(path + '/address') || '') : ''
	};
};

export function read_auto_dns() {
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
};
