#!/usr/bin/ucode
'use strict';

// Mock-based API contract tests. Run via release/tests/run.sh.
import { cursor, __reset } from 'uci';
import { popen } from 'fs';

let fails = 0;
let total = 0;

function eq(name, got, want) {
	total++;
	if (got !== want) {
		fails++;
		print(`FAIL ${name}: got ${got} want ${want}\n`);
	}
}
function ok(name, cond) {
	total++;
	if (!cond) {
		fails++;
		print(`FAIL ${name}\n`);
	}
}

function run_cmd(cmd) {
	let p = popen(cmd, 'r');
	if (!p) return '';
	let out = p.read('all');
	p.close();
	return out;
}

function call_home(args, body) {
	__reset();
	let payload = '';
	if (body != null) payload = ` '${replace(sprintf('%J', body), /'/g, "'\\''")}'`;
	let cmd = `UCODE_TEST_LIB=1 "$TEST_UCODE" -L "$TEST_MOCK" -L "$TEST_LIB" "$TEST_HOME" ${args}${payload}`;
	let out = trim(run_cmd(cmd));
	try {
		return json(out);
	} catch (e) {
		print(`FAIL json for ${args}: ${out}\n`);
		fails++;
		total++;
		return {};
	}
}

function trim(s) {
	return s ? replace(s, /^\s+|\s+$/g, '') : '';
}

function call_lan(ep, body) {
	let payload = '';
	if (body != null) payload = ` '${replace(sprintf('%J', body), /'/g, "'\\''")}'`;
	let cmd = `TEST_UCODE_LIB=1 "$TEST_UCODE" -L "$TEST_MOCK" -L "$TEST_LIB" "$TEST_LAN" ${ep}${payload}`;
	let out = trim(run_cmd(cmd));
	try {
		return json(out);
	} catch (e) {
		print(`FAIL json for lan ${ep}: ${out}\n`);
		fails++;
		total++;
		return {};
	}
}

// softsource-list shape
let r = call_home('softsource-list');
eq('softsource-list success', r.success, 0);
ok('softsource-list has sources', type(r.result.softSourceList) == 'array' && length(r.result.softSourceList) >= 6);
let has_tuna = false;
for (let x in r.result.softSourceList) if (x.identity == 'tuna') has_tuna = true;
ok('softsource-list includes tuna', has_tuna);

// lan-get
r = call_home('lan-get');
eq('lan-get success', r.success, 0);
eq('lan-get ip', r.result.lanIp, '192.168.30.1');
eq('lan-get mask', r.result.netMask, '255.255.255.0');
eq('lan-get pool start', r.result.dhcpStart, '192.168.30.100');
eq('lan-get pool end', r.result.dhcpEnd, '192.168.30.249');

// lan-set validation
r = call_home('lan-set', { lanIp: '999.1.1.1', netMask: '255.255.255.0', enableDhcp: true });
eq('lan-set rejects bad ip', r.success, 1);
r = call_home('lan-set', { lanIp: '192.168.30.1', netMask: '255.0.255.0', enableDhcp: true });
eq('lan-set rejects bad mask', r.success, 1);
r = call_home('lan-set', { lanIp: '192.168.30.1', netMask: '255.255.255.0', enableDhcp: true, dhcpStart: '192.168.30.10', dhcpEnd: '192.168.30.5' });
eq('lan-set rejects inverted pool', r.success, 1);

// dns-get / client-get
r = call_home('dns-get');
eq('dns-get success', r.success, 0);
eq('dns-get iface', r.result.interfaceName, 'wan');
eq('dns-get proto', r.result.proto, 'dhcp');
eq('dns-get manual dns', r.result.dnsList[0], '1.1.1.1');
r = call_home('client-get');
eq('client-get success', r.success, 0);
eq('client-get wanProto', r.result.wanProto, 'dhcp');

// dns-set validation
r = call_home('dns-set', { interfaceName: 'wan', dnsProto: 'manual', manualDnsIp: [ 'not-an-ip' ] });
eq('dns-set rejects bad dns', r.success, 1);

// net-confirm
r = call_home('net-confirm');
eq('net-confirm success', r.success, 0);
eq('net-confirm ack', r.result.confirmed, true);

// unknown command
r = call_home('no-such-command');
eq('unknown command fails', r.success, 1);

// sbe-lanctrl: speed limit without time schedule must not create default slots
let dev = {
	mac: 'AA:BB:CC:DD:EE:01', ip: '192.168.30.50',
	action: 'add', enabled: true, uploadSpeed: 100, downloadSpeed: 1000,
	networkAccess: true, timeEnabled: false, days: [ 1, 2, 3 ], slots: [], comment: ''
};
r = call_lan('speedLimitConfig', dev);
ok('speedLimitConfig no-slot save succeeds', r.error == null);
r = call_lan('listSpeedLimitedDevices');
let lim = (r.result && r.result[0]) || {};
eq('speedLimit timeEnabled false', lim.timeEnabled, false);
eq('speedLimit slots stay empty', type(lim.slots) == 'array' && length(lim.slots), 0);
eq('speedLimit saved upload', lim.uploadSpeed, 100);

// time schedule enabled requires at least one slot
dev.mac = 'AA:BB:CC:DD:EE:02';
dev.timeEnabled = true;
dev.slots = [];
r = call_lan('speedLimitConfig', dev);
ok('timeEnabled without slots rejected', r.error != null);

// blocked-only device does not require speed values
dev.timeEnabled = false;
dev.slots = [];
dev.networkAccess = false;
dev.uploadSpeed = 0;
dev.downloadSpeed = 0;
r = call_lan('speedLimitConfig', dev);
ok('blocked-only save succeeds', r.error == null);

// speed limit without access block requires positive speeds
dev.networkAccess = true;
r = call_lan('speedLimitConfig', dev);
ok('enabled speed limit requires speeds', r.error != null);

print(`API mock: ${total - fails} PASS / ${fails} FAIL (total ${total})\n`);
exit(fails ? 1 : 0);
