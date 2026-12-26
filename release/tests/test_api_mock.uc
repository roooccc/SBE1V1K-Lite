#!/usr/bin/ucode
'use strict';

// Mock-based API contract tests. Run via release/tests/run.sh.
import { cursor, __reset } from 'uci';
import { popen, readfile, writefile } from 'fs';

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
	let cmd = `PATH="$TEST_MOCK/bin:$PATH" TEST_UBUS_FIXTURE_DIR="$TEST_WORK_DIR" UCODE_TEST_LIB=1 "$TEST_UCODE" -L "$TEST_MOCK" -L "$TEST_LIB" -L "$TEST_HWLIB" "$TEST_HOME" ${args}${payload}`;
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

function call_home_keep(args, body) {
	let payload = '';
	if (body != null) payload = ` '${replace(sprintf('%J', body), /'/g, "'\\''")}'`;
	let cmd = `PATH="$TEST_MOCK/bin:$PATH" TEST_UBUS_FIXTURE_DIR="$TEST_WORK_DIR" UCODE_TEST_LIB=1 "$TEST_UCODE" -L "$TEST_MOCK" -L "$TEST_LIB" -L "$TEST_HWLIB" "$TEST_HOME" ${args}${payload}`;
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

function call_lan(ep, body) {
	let payload = '';
	if (body != null) payload = ` '${replace(sprintf('%J', body), /'/g, "'\\''")}'`;
	let cmd = `TEST_UCODE_LIB=1 "$TEST_UCODE" -L "$TEST_MOCK" -L "$TEST_LIB" -L "$TEST_HWLIB" "$TEST_LAN" ${ep}${payload}`;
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

// lan-pool preview (reuses sbelite_core pool_bounds)
r = call_home('lan-pool', { lanIp: '192.168.30.1', netMask: '255.255.255.0', startOffset: 100, limit: 150 });
eq('lan-pool default success', r.success, 0);
eq('lan-pool default start', r.result.dhcpStart, '192.168.30.100');
eq('lan-pool default end', r.result.dhcpEnd, '192.168.30.249');
r = call_home('lan-pool', { lanIp: '192.168.30.1', netMask: '255.255.255.0' });
eq('lan-pool omitted bounds start', r.result.dhcpStart, '192.168.30.100');
eq('lan-pool omitted bounds end', r.result.dhcpEnd, '192.168.30.249');
r = call_home('lan-pool', { lanIp: '192.168.30.1', netMask: '255.255.255.0', startOffset: 10, limit: 5 });
eq('lan-pool custom success', r.success, 0);
eq('lan-pool custom start', r.result.dhcpStart, '192.168.30.10');
eq('lan-pool custom end', r.result.dhcpEnd, '192.168.30.14');
r = call_home('lan-pool', { lanIp: '999.1.1.1', netMask: '255.255.255.0' });
eq('lan-pool rejects bad ip', r.success, 1);
r = call_home('lan-pool', { lanIp: '192.168.30.1', netMask: '255.0.255.0' });
eq('lan-pool rejects non-contiguous mask', r.success, 1);
r = call_home('lan-pool', { lanIp: '192.168.30.1', netMask: '0.0.0.0' });
eq('lan-pool rejects zero mask', r.success, 1);
r = call_home('lan-pool', { lanIp: '192.168.30.1', netMask: '255.255.255.255' });
eq('lan-pool rejects host mask', r.success, 1);
r = call_home('lan-pool', { lanIp: '192.168.30.1', netMask: '255.255.255.0', startOffset: 1000, limit: 10 });
eq('lan-pool out of range success', r.success, 0);
eq('lan-pool out of range start', r.result.dhcpStart, '');
eq('lan-pool out of range end', r.result.dhcpEnd, '');

// lan-set validation
r = call_home('lan-set', { lanIp: '999.1.1.1', netMask: '255.255.255.0', enableDhcp: true });
eq('lan-set rejects bad ip', r.success, 1);
r = call_home('lan-set', { lanIp: '192.168.30.1', netMask: '255.0.255.0', enableDhcp: true });
eq('lan-set rejects bad mask', r.success, 1);
r = call_home('lan-set', { lanIp: '192.168.30.1', netMask: '255.255.255.0', enableDhcp: true, dhcpStart: '192.168.30.10', dhcpEnd: '192.168.30.5' });
eq('lan-set rejects inverted pool', r.success, 1);

// lan-set DHCP semantics: omitted enableDhcp keeps current state, explicit
// true/false enables/disables DHCP consistently.
r = call_home('lan-set', { lanIp: '192.168.30.1', netMask: '255.255.255.0' });
eq('lan-set omitted dhcp succeeds', r.success, 0);
eq('lan-set omitted dhcp keeps enabled', r.result.enableDhcp, true);
eq('lan-set omitted dhcp not updated', r.result.dhcpUpdated, false);
let st = json(readfile(getenv('TEST_UCI_STATE')) || '{}');
eq('lan-set omitted dhcp leaves ignore 0', st.dhcp.lan.ignore, '0');
r = call_home('lan-set', { lanIp: '192.168.30.1', netMask: '255.255.255.0', enableDhcp: false });
eq('lan-set disable dhcp succeeds', r.success, 0);
eq('lan-set disable dhcp result', r.result.enableDhcp, false);
st = json(readfile(getenv('TEST_UCI_STATE')) || '{}');
eq('lan-set disable dhcp writes ignore 1', st.dhcp.lan.ignore, '1');
r = call_home('lan-set', { lanIp: '192.168.30.1', netMask: '255.255.255.0', enableDhcp: true, dhcpStart: '192.168.30.100', dhcpEnd: '192.168.30.200' });
eq('lan-set enable dhcp succeeds', r.success, 0);
eq('lan-set enable dhcp result', r.result.enableDhcp, true);
eq('lan-set enable dhcp offset', r.result.startOffset, 100);
eq('lan-set enable dhcp limit', r.result.limit, 101);
st = json(readfile(getenv('TEST_UCI_STATE')) || '{}');
eq('lan-set enable dhcp clears ignore', st.dhcp.lan.ignore, null);
eq('lan-set enable dhcp start saved', st.dhcp.lan.start, '100');
eq('lan-set enable dhcp limit saved', st.dhcp.lan.limit, '101');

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

// portcfg-get / portcfg-set
r = call_home('portcfg-get');
eq('portcfg-get success', r.success, 0);
eq('portcfg-get lan ports', join(',', r.result.lanPorts), 'eth0,eth2,eth3');
eq('portcfg-get wan port', r.result.wanPort, 'eth1');
ok('portcfg-get devices', type(r.result.devices) == 'array' && length(r.result.devices) >= 4);
r = call_home('portcfg-set', { lanPorts: [], wanPort: 'eth1' });
eq('portcfg-set rejects empty lan', r.success, 1);
r = call_home('portcfg-set', { lanPorts: [ 'eth0', 'eth2' ], wanPort: '' });
eq('portcfg-set rejects empty wan', r.success, 1);
r = call_home('portcfg-set', { lanPorts: [ 'eth0' ], wanPort: 'eth0' });
eq('portcfg-set rejects overlap', r.success, 1);
r = call_home('portcfg-set', { lanPorts: [ 'eth9' ], wanPort: 'eth1' });
eq('portcfg-set rejects unknown port', r.success, 1);
r = call_home('portcfg-set', { lanPorts: [ 'eth0', 'eth2', 'eth3' ], wanPort: 'eth1' });
eq('portcfg-set unchanged ok', r.success, 0);
eq('portcfg-set unchanged flag', r.result.unchanged, true);
r = call_home('portcfg-set', { lanPorts: [ 'eth1', 'eth2', 'eth3' ], wanPort: 'eth0' });
eq('portcfg-set swap ok', r.success, 0);
eq('portcfg-set swap wan', r.result.wanPort, 'eth0');

// portcfg persistence across commands (no __reset between set and get)
call_home('portcfg-get');
r = call_home_keep('portcfg-set', { lanPorts: [ 'eth1', 'eth2', 'eth3' ], wanPort: 'eth0' });
eq('portcfg-set persisted swap ok', r.success, 0);
r = call_home_keep('portcfg-get');
eq('portcfg-get persisted lan after swap', join(',', r.result.lanPorts), 'eth1,eth2,eth3');
eq('portcfg-get persisted wan after swap', r.result.wanPort, 'eth0');
let pst = json(readfile(getenv('TEST_UCI_STATE')) || '{}');
eq('portcfg state br-lan ports', join(',', pst.network.br_lan.ports), 'eth1,eth2,eth3');
eq('portcfg state wan device', pst.network.wan.device, 'eth0');
eq('portcfg state wan6 device', pst.network.wan6.device, 'eth0');
eq('portcfg state txwatch device', pst['sbe-wan-txwatch'].wan.device, 'eth0');

// net-confirm
r = call_home('net-confirm');
eq('net-confirm success', r.success, 0);
eq('net-confirm ack', r.result.confirmed, true);

// unknown command
r = call_home('no-such-command');
eq('unknown command fails', r.success, 1);

// relay-scan: ubus iwinfo JSON fixtures (AUDIT-F6)
let work = getenv('TEST_WORK_DIR') || '';
let scan0 = '{"results":['
	+ '{"ssid":"OpenCafe","bssid":"AA:00:00:00:00:01","mode":"Master","channel":1,"mhz":2412,"signal":-50,"encryption":{"enabled":false}},'
	+ '{"ssid":"Home24","bssid":"AA:00:00:00:00:02","mode":"Master","channel":6,"mhz":2437,"signal":-40,"encryption":{"enabled":true,"wpa":[2],"authentication":["psk"],"ciphers":["ccmp"]}},'
	+ '{"ssid":"Home5G","bssid":"AA:00:00:00:00:03","mode":"Master","channel":36,"mhz":5180,"signal":-55,"encryption":{"enabled":true,"wpa":[3],"authentication":["sae"],"ciphers":["ccmp"]}},'
	+ '{"ssid":"HomeMix","bssid":"AA:00:00:00:00:04","mode":"Master","channel":149,"mhz":5745,"signal":-62,"encryption":{"enabled":true,"wpa":[2,3],"authentication":["psk","sae"],"ciphers":["ccmp"]}},'
	+ '{"ssid":"CorpEAP","bssid":"AA:00:00:00:00:07","mode":"Master","channel":1,"mhz":2412,"signal":-30,"encryption":{"enabled":true,"wpa":[2],"authentication":["802.1x"],"ciphers":["ccmp"]}},'
	+ '{"ssid":"OldWEP","bssid":"AA:00:00:00:00:08","mode":"Master","channel":1,"mhz":2412,"signal":-70,"encryption":{"enabled":true,"wep":["open"],"ciphers":["wep-104"]}},'
	+ '{"bssid":"AA:00:00:00:00:09","mode":"Master","channel":1,"mhz":2412,"signal":-20,"encryption":{"enabled":true,"wpa":[2],"authentication":["psk"]}},'
	+ '{"ssid":"SixG","bssid":"AA:00:00:00:00:0a","mode":"Master","channel":5,"mhz":5955,"signal":-45,"encryption":{"enabled":true,"wpa":[3],"authentication":["sae"],"ciphers":["ccmp"]}},'
	+ '{"ssid":"Chan5","bssid":"AA:00:00:00:00:05","mode":"Master","channel":36,"signal":-65,"encryption":{"enabled":true,"wpa":[2],"authentication":["psk"],"ciphers":["ccmp"]}}'
	+ ']}';
let scan1 = '{"results":['
	+ '{"ssid":"Home24","bssid":"BB:00:00:00:00:02","mode":"Master","channel":11,"mhz":2462,"signal":-35,"encryption":{"enabled":true,"wpa":[2],"authentication":["psk"],"ciphers":["ccmp"]}},'
	+ '{"ssid":"FiveOnly","bssid":"BB:00:00:00:00:06","mode":"Master","channel":165,"mhz":5825,"signal":-58,"encryption":{"enabled":true,"wpa":[2],"authentication":["psk"],"ciphers":["ccmp"]}}'
	+ ']}';
writefile(work + '/ubus-devices.json', '{"devices":["phy0-ap0","phy1-ap0"]}');
writefile(work + '/ubus-scan-phy0-ap0.json', scan0);
writefile(work + '/ubus-scan-phy1-ap0.json', scan1);
let tmp_before = trim(run_cmd('ls -d /tmp/sbe-relay-scan.* 2>/dev/null || true'));
r = call_home('relay-scan');
let tmp_after = trim(run_cmd('ls -d /tmp/sbe-relay-scan.* 2>/dev/null || true'));
eq('relay-scan cleans temp dirs', tmp_after, tmp_before);
eq('relay-scan success', r.success, 0);
let sr = (r.result && r.result.results) || [];
eq('relay-scan results count', length(sr), 6);
let rj = sprintf('%J', sr);
eq('relay-scan order 0 ssid', sr[0].ssid, 'Home24');
eq('relay-scan order 0 band', sr[0].band, 0);
eq('relay-scan order 0 bandLabel', sr[0].bandLabel, '2.4G');
eq('relay-scan order 0 enc', sr[0].enc, 'psk2');
eq('relay-scan order 0 signal', sr[0].signal, -35);
eq('relay-scan order 0 bssid', sr[0].bssid, 'BB:00:00:00:00:02');
eq('relay-scan order 0 key', sr[0].key, '0|psk2|Home24');
eq('relay-scan order 1 ssid', sr[1].ssid, 'OpenCafe');
eq('relay-scan order 1 enc', sr[1].enc, 'none');
eq('relay-scan order 1 bandLabel', sr[1].bandLabel, '2.4G');
eq('relay-scan order 1 key', sr[1].key, '0|none|OpenCafe');
eq('relay-scan order 2 ssid', sr[2].ssid, 'Home5G');
eq('relay-scan order 2 enc', sr[2].enc, 'sae');
eq('relay-scan order 2 band', sr[2].band, 1);
eq('relay-scan order 2 key', sr[2].key, '1|sae|Home5G');
eq('relay-scan order 3 ssid', sr[3].ssid, 'FiveOnly');
eq('relay-scan order 3 enc', sr[3].enc, 'psk2');
eq('relay-scan order 3 signal', sr[3].signal, -58);
eq('relay-scan order 3 key', sr[3].key, '1|psk2|FiveOnly');
eq('relay-scan order 4 ssid', sr[4].ssid, 'HomeMix');
eq('relay-scan order 4 enc', sr[4].enc, 'sae-mixed');
eq('relay-scan order 4 signal', sr[4].signal, -62);
eq('relay-scan order 4 key', sr[4].key, '1|sae-mixed|HomeMix');
eq('relay-scan order 5 ssid', sr[5].ssid, 'Chan5');
eq('relay-scan order 5 enc', sr[5].enc, 'psk2');
eq('relay-scan order 5 band', sr[5].band, 1);
eq('relay-scan order 5 key', sr[5].key, '1|psk2|Chan5');
ok('relay-scan drops EAP', !match(rj, /CorpEAP/));
ok('relay-scan drops WEP', !match(rj, /OldWEP/));
ok('relay-scan drops 6GHz', !match(rj, /SixG/));
ok('relay-scan drops hidden ssid', !match(rj, /AA:00:00:00:00:09/));

// single interface fixture
writefile(work + '/ubus-devices.json', '{"devices":["phy0-ap0"]}');
r = call_home('relay-scan');
sr = (r.result && r.result.results) || [];
eq('relay-scan single iface count', length(sr), 5);
eq('relay-scan single iface strongest stored', sr[0].ssid, 'Home24');
eq('relay-scan single iface signal', sr[0].signal, -40);
eq('relay-scan single iface bssid', sr[0].bssid, 'AA:00:00:00:00:02');

// duplicate and malicious device names are ignored
writefile(work + '/ubus-devices.json', '{"devices":["phy0-ap0","phy1-ap0","phy0-ap0","phy0;rm -rf /","bad/name"]}');
r = call_home('relay-scan');
eq('relay-scan filters device names success', r.success, 0);
eq('relay-scan filters device names count', length((r.result && r.result.results) || []), 6);

// corrupt scan JSON from one interface does not break the others
writefile(work + '/ubus-scan-phy1-ap0.json', '{not json');
r = call_home('relay-scan');
eq('relay-scan corrupt json success', r.success, 0);
eq('relay-scan corrupt json keeps good iface', length((r.result && r.result.results) || []), 5);

// unparseable or empty devices response returns empty results
writefile(work + '/ubus-devices.json', 'not-json');
r = call_home('relay-scan');
eq('relay-scan invalid devices json success', r.success, 0);
eq('relay-scan invalid devices json empty', length((r.result && r.result.results) || []), 0);
writefile(work + '/ubus-devices.json', '{"devices":[]}');
r = call_home('relay-scan');
eq('relay-scan empty devices success', r.success, 0);
eq('relay-scan empty devices results', length((r.result && r.result.results) || []), 0);
tmp_after = trim(run_cmd('ls -d /tmp/sbe-relay-scan.* 2>/dev/null || true'));
eq('relay-scan negative cases clean temp dirs', tmp_after, tmp_before);

// sbe-lanctrl: speed limit without time schedule must not create default slots
let leaseFile = getenv('SBE_LANCTRL_LEASES_FILE') || '/tmp/dhcp.leases';
let arpFile = getenv('SBE_LANCTRL_ARP_FILE') || '/proc/net/arp';
let speedFile = getenv('SBE_LANCTRL_SPEED_FILE') || '/var/run/sbe/lanctrl_speeds';
writefile(leaseFile, '0 aa:bb:cc:dd:ee:01 192.168.30.50 phone *\n');
writefile(arpFile, '192.168.30.50 0x1 0x2 aa:bb:cc:dd:ee:01 * br-lan\n');
writefile(speedFile, '{"ts":1,"rates":{"192.168.30.50":{"up":2048,"down":1572864}}}\n');

// listDevices exposes live conntrack rates and formatted speed strings
r = call_lan('listDevices');
let devs = (r.result && r.result.devices) || [];
let dev0 = {};
for (let d in devs)
	if (d.mac == 'aa:bb:cc:dd:ee:01')
		dev0 = d;
eq('listDevices speed ip', dev0.ip, '192.168.30.50');
eq('listDevices uploadSpeedStr', dev0.uploadSpeedStr, '2.0 KB/s');
eq('listDevices downloadSpeedStr', dev0.downloadSpeedStr, '1.5 MB/s');

// stale stored IP must not override the live DHCP lease
let dev = {
	mac: 'AA:BB:CC:DD:EE:01', ip: '192.168.30.99',
	action: 'add', enabled: true, uploadSpeed: 100, downloadSpeed: 1000,
	networkAccess: true, timeEnabled: false, days: [ 1, 2, 3 ], slots: [], comment: ''
};
r = call_lan('speedLimitConfig', dev);
ok('speedLimitConfig no-slot save succeeds', r.error == null);
r = call_lan('listSpeedLimitedDevices');
let lim = (r.result && r.result[0]) || {};
eq('speedLimit live ip', lim.ip, '192.168.30.50');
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
