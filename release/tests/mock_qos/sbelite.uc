// Test-only sbelite shim for sbetoolbox_qos get_qos_status() integration.
'use strict';

import { readfile, writefile } from 'fs';

export function trim(s) {
	return replace(s || '', /^\s+|\s+$/g, '');
};

export function run_cmd(cmd) {
	try {
		let log = getenv('TEST_QOS_CMD_LOG') || '';
		if (log != '') {
			let prev = readfile(log) || '';
			writefile(log, prev + cmd + '\n');
		}
	} catch (e) {}
	try {
		let f = getenv('TEST_QOS_TC_JSON_FILE') || '';
		if (f != '')
			return readfile(f) || '';
	} catch (e) {}
	return '';
};

export function find_wan_iface(c) {
	return 'wan';
};

export function wan_device(c, iface) {
	return 'eth1';
};

export function is_random_mac(m) {
	return false;
};

export function lookup_vendors(macs) {
	return {};
};
