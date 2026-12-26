#!/usr/bin/ucode
'use strict';

// AUDIT-F7: toolbox Mesh/Roaming status via ubus iwinfo JSON.
// Run with (from repo root):
//   PATH="$PWD/release/tests/mock/bin:$PATH" TEST_UBUS_FIXTURE_DIR="$W" \
//   ucode -L release/tests/mock -L package/sbe1v1k-lite-defaults/files/usr/share/ucode \
//     -L package/luci-app-sbe-hardware/root/usr/share/ucode \
//     -L package/luci-app-sbe-toolbox/root/usr/share/ucode \
//     release/tests/test_sbetoolbox_mesh.uc

import { get_mesh_status, get_roaming_status } from 'sbetoolbox_mesh';
import { cursor, __reset } from 'uci';
import { writefile } from 'fs';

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

function rate_eq(name, got, want) {
	eq(name + ' type', type(got), 'object');
	if (type(got) != 'object') {
		total += 7;
		fails += 7;
		return;
	}
	for (let k in [ 'rate', 'mhz', 'mcs', 'nss', 'ht', 'vht', 'he', 'eht' ])
		eq(name + '.' + k, got[k], want[k]);
}

const work = getenv('TEST_UBUS_FIXTURE_DIR') || '';
if (work == '') {
	print('FAIL TEST_UBUS_FIXTURE_DIR is not set\n');
	exit(1);
}

function put(name, data) {
	let txt = (type(data) == 'string') ? data : sprintf('%J', data);
	writefile(work + '/' + name, txt);
}

function write_main_fixtures() {
	put('ubus-devices.json', { devices: [
		'phy0-ap0', 'phy1-ap0', 'phy2-ap0', 'phy0-mesh0', 'phy0-mld0',
		'phy0-ap0', 'phy0-ap-unsafe', 'phy0-ap-missing', 'bad;name', ''
	] });
	put('ubus-info-phy0-ap0.json', { mode: 'Master', ssid: 'SBE-2.4G', channel: 6, frequency: 2437, htmode: 'HE20' });
	put('ubus-info-phy1-ap0.json', { mode: 'Master', ssid: 'SBE-5G', channel: 36, frequency: 5180, htmode: 'HE80' });
	put('ubus-info-phy2-ap0.json', { mode: 'Master', ssid: 'SBE-6G', channel: 37, frequency: 6135, htmode: 'EHT320' });
	put('ubus-info-phy0-mesh0.json', { mode: 'Mesh Point', ssid: 'sbe1v1k-bh', channel: 37, frequency: 6135, htmode: 'EHT320' });
	put('ubus-info-phy0-mld0.json', { mode: 'Master', ssid: 'SBE1V1K_MLO', channel: 37, frequency: 5955, htmode: 'EHT160' });
	put('ubus-info-phy0-ap-unsafe.json', '{not-json');

	put('ubus-assoclist-phy0-mesh0.json', '{"results":[' +
		'{"mac":"AA:BB:CC:DD:EE:01","signal":-58,"noise":-95,"inactive":1200,"mesh plink":"ESTAB",' +
		'"rx":{"rate":2401900,"mhz":320,"mcs":13,"nss":2,"ht":0,"vht":0,"he":0,"eht":1},' +
		'"tx":{"rate":5764000,"mhz":320,"mcs":15,"nss":4,"ht":0,"vht":0,"he":0,"eht":1}},' +
		'{"mac":"BB:CC:DD:EE:FF:02","signal":-65,"inactive":300,"mesh plink":"HOLDING",' +
		'"rx":{"rate":1201000,"mhz":160,"mcs":11,"nss":2,"ht":0,"vht":0,"he":1,"eht":0},' +
		'"tx":{"rate":2402000,"mhz":160,"mcs":13,"nss":2,"ht":0,"vht":0,"he":1,"eht":0}},' +
		'{"mac":"not-a-mac","signal":-9},' +
		'null]}');
	put('ubus-assoclist-phy0-ap0.json', '{"results":[' +
		'{"mac":"02:AA:BB:CC:DD:01","signal":-42,"inactive":300,' +
		'"tx":{"rate":286800,"mhz":40,"mcs":15,"nss":2,"ht":1,"vht":0,"he":0,"eht":0},' +
		'"rx":{"rate":68800,"mhz":20,"mcs":7,"nss":1,"ht":1,"vht":0,"he":0,"eht":0}}]}');
	put('ubus-assoclist-phy1-ap0.json', '{"results":[' +
		'{"mac":"02:AA:BB:CC:DD:02","signal":-55,"inactive":900,' +
		'"tx":{"rate":1201000,"mhz":80,"mcs":11,"nss":2,"ht":0,"vht":0,"he":1,"eht":0},' +
		'"rx":{"rate":866700,"mhz":80,"mcs":9,"nss":2,"ht":0,"vht":1,"he":0,"eht":0}}]}');
	put('ubus-assoclist-phy2-ap0.json', '{"results":[' +
		'{"mac":"02:AA:BB:CC:DD:03","signal":-50,"inactive":0,' +
		'"tx":{"rate":5764000,"mhz":320,"mcs":15,"nss":4,"ht":0,"vht":0,"he":0,"eht":1},' +
		'"rx":{"rate":2882000,"mhz":160,"mcs":13,"nss":2,"ht":0,"vht":0,"he":0,"eht":1}}]}');
	put('ubus-assoclist-phy0-mld0.json', '{"results":[' +
		'{"mac":"02:AA:BB:CC:DD:04","signal":-48,"inactive":150,' +
		'"tx":{"rate":4324000,"mhz":320,"mcs":14,"nss":3,"ht":0,"vht":0,"he":0,"eht":1},' +
		'"rx":{"rate":2401000,"mhz":160,"mcs":11,"nss":2,"ht":0,"vht":0,"he":1,"eht":0}}]}');
}

function uci_set(c, sec, type, opts) {
	c.set('wireless', sec, type);
	for (let k, v in opts)
		c.set('wireless', sec, k, v);
}

// mld0 section + ifname=phy0-mld0 mirrors the verified runtime writeback of the
// image wifi-scripts (mac80211.sh:2118-2123 computes $phy-$mld, :2133-2136
// uci set wireless.${mld}.ifname=$ifname). Empty string => section without ifname.
function setup_main_uci(mld0_ifname) {
	__reset();
	let c = cursor();
	uci_set(c, 'radio0_band2', 'wifi-device', { channel: '37', htmode: 'EHT320' });
	uci_set(c, 'mesh6g', 'wifi-iface', {
		mode: 'mesh', device: 'radio0_band2', mesh_id: 'sbe1v1k-bh',
		encryption: 'sae', key: '12345678', disabled: '0', mesh_gate_announcements: '1'
	});
	if (mld0_ifname != false) {
		let mld = { ssid: 'SBE1V1K_MLO', encryption: 'sae', key: '12345678' };
		if (mld0_ifname != null && mld0_ifname != '')
			mld.ifname = mld0_ifname;
		uci_set(c, 'mld0', 'wifi-mld', mld);
	}
	uci_set(c, 'ap2g', 'wifi-iface', { mode: 'ap', device: 'radio0_band0', disabled: '0', ieee80211r: '0' });
	uci_set(c, 'ap5g', 'wifi-iface', {
		mode: 'ap', device: 'radio0_band1', disabled: '0',
		ieee80211k: '1', bss_transition: '1', ieee80211r: '1',
		mobility_domain: '1234', rssi_reject_assoc_rssi: '-75'
	});
	uci_set(c, 'ap6g', 'wifi-iface', { mode: 'ap', device: 'radio0_band2', disabled: '0' });
	return c;
}

function client_by_mac(list, mac) {
	for (let cl in list)
		if (cl.mac == mac)
			return cl;
	return null;
}

// ---------------------------------------------------------------- main fixture
setup_main_uci('phy0-mld0');
write_main_fixtures();

let ms = get_mesh_status();
eq('mesh role main', ms.role, 'main');
eq('mesh lan_ip', ms.lan_ip, '192.168.30.1');
eq('mesh config section', ms.config.section, 'mesh6g');
eq('mesh config mesh_id', ms.config.mesh_id, 'sbe1v1k-bh');
eq('mesh config channel', ms.config.channel, '37');
eq('mesh config htmode', ms.config.htmode, 'EHT320');
eq('mesh config enabled', ms.config.enabled, true);
eq('mesh config has_key', ms.config.has_key, true);
eq('mesh config gate_announce', ms.config.gate_announce, true);

let rt = ms.runtime;
ok('mesh runtime found', rt != null);
if (rt != null) {
	eq('mesh runtime ifname', rt.ifname, 'phy0-mesh0');
	eq('mesh runtime ssid', rt.ssid, 'sbe1v1k-bh');
	eq('mesh runtime type', rt.type, 'mesh point');
	eq('mesh runtime channel', rt.channel, '37');
	eq('mesh runtime width', rt.width, '320 MHz');
	eq('mesh runtime freq', rt.freq, 6135);
	eq('mesh runtime mld', rt.mld, false);
}
eq('mesh peers count', length(ms.peers), 2);
if (length(ms.peers) == 2) {
	let p0 = ms.peers[0];
	eq('mesh peer0 mac lowercased', p0.mac, 'aa:bb:cc:dd:ee:01');
	eq('mesh peer0 signal', p0.signal, -58);
	eq('mesh peer0 inactive_ms', p0.inactive_ms, 1200);
	eq('mesh peer0 plink', p0.plink, 'ESTAB');
	rate_eq('mesh peer0 tx_rate', p0.tx_rate, { rate: 5764000, mhz: 320, mcs: 15, nss: 4, ht: 0, vht: 0, he: 0, eht: 1 });
	rate_eq('mesh peer0 rx_rate', p0.rx_rate, { rate: 2401900, mhz: 320, mcs: 13, nss: 2, ht: 0, vht: 0, he: 0, eht: 1 });

	let p1 = ms.peers[1];
	eq('mesh peer1 mac lowercased', p1.mac, 'bb:cc:dd:ee:ff:02');
	eq('mesh peer1 signal', p1.signal, -65);
	eq('mesh peer1 inactive_ms', p1.inactive_ms, 300);
	eq('mesh peer1 plink', p1.plink, 'HOLDING');
	rate_eq('mesh peer1 tx_rate', p1.tx_rate, { rate: 2402000, mhz: 160, mcs: 13, nss: 2, ht: 0, vht: 0, he: 1, eht: 0 });
	rate_eq('mesh peer1 rx_rate', p1.rx_rate, { rate: 1201000, mhz: 160, mcs: 11, nss: 2, ht: 0, vht: 0, he: 1, eht: 0 });
}

let rs = get_roaming_status();
eq('roaming config ieee80211k', rs.config.ieee80211k, true);
eq('roaming config ieee80211v', rs.config.ieee80211v, true);
eq('roaming config ieee80211r', rs.config.ieee80211r, true);
eq('roaming config mobility_domain', rs.config.mobility_domain, '1234');
eq('roaming config rssi_threshold', rs.config.rssi_threshold, -75);
eq('roaming config protect_2g_iot', rs.config.protect_2g_iot, true);
eq('roaming ap_count', rs.ap_count, 2);
eq('roaming clients count', length(rs.clients), 4);
eq('roaming excludes mesh station', client_by_mac(rs.clients, 'aa:bb:cc:dd:ee:01'), null);

let c24 = client_by_mac(rs.clients, '02:aa:bb:cc:dd:01');
ok('roaming client 2.4G found', c24 != null);
if (c24 != null) {
	eq('client 2.4G ifname', c24.ifname, 'phy0-ap0');
	eq('client 2.4G ssid', c24.ssid, 'SBE-2.4G');
	eq('client 2.4G band', c24.band, '2.4GHz');
	eq('client 2.4G width', c24.width, '20 MHz');
	eq('client 2.4G mld', c24.mld, false);
	eq('client 2.4G signal', c24.signal, -42);
	eq('client 2.4G inactive_ms', c24.inactive_ms, 300);
	eq('client 2.4G is_random_mac', c24.is_random_mac, true);
	eq('client 2.4G tx_rate type', type(c24.tx_rate), 'object');
	rate_eq('client 2.4G tx_rate', c24.tx_rate, { rate: 286800, mhz: 40, mcs: 15, nss: 2, ht: 1, vht: 0, he: 0, eht: 0 });
	rate_eq('client 2.4G rx_rate', c24.rx_rate, { rate: 68800, mhz: 20, mcs: 7, nss: 1, ht: 1, vht: 0, he: 0, eht: 0 });
}

let c5 = client_by_mac(rs.clients, '02:aa:bb:cc:dd:02');
ok('roaming client 5G found', c5 != null);
if (c5 != null) {
	eq('client 5G ifname', c5.ifname, 'phy1-ap0');
	eq('client 5G ssid', c5.ssid, 'SBE-5G');
	eq('client 5G band', c5.band, '5GHz');
	eq('client 5G width', c5.width, '80 MHz');
	eq('client 5G mld', c5.mld, false);
	eq('client 5G signal', c5.signal, -55);
	eq('client 5G inactive_ms', c5.inactive_ms, 900);
	rate_eq('client 5G tx_rate', c5.tx_rate, { rate: 1201000, mhz: 80, mcs: 11, nss: 2, ht: 0, vht: 0, he: 1, eht: 0 });
	rate_eq('client 5G rx_rate', c5.rx_rate, { rate: 866700, mhz: 80, mcs: 9, nss: 2, ht: 0, vht: 1, he: 0, eht: 0 });
}

let c6 = client_by_mac(rs.clients, '02:aa:bb:cc:dd:03');
ok('roaming client 6G found', c6 != null);
if (c6 != null) {
	eq('client 6G ifname', c6.ifname, 'phy2-ap0');
	eq('client 6G ssid', c6.ssid, 'SBE-6G');
	eq('client 6G band', c6.band, '6GHz');
	eq('client 6G width', c6.width, '320 MHz');
	eq('client 6G mld', c6.mld, false);
	eq('client 6G signal', c6.signal, -50);
	eq('client 6G inactive_ms', c6.inactive_ms, 0);
	rate_eq('client 6G tx_rate', c6.tx_rate, { rate: 5764000, mhz: 320, mcs: 15, nss: 4, ht: 0, vht: 0, he: 0, eht: 1 });
	rate_eq('client 6G rx_rate', c6.rx_rate, { rate: 2882000, mhz: 160, mcs: 13, nss: 2, ht: 0, vht: 0, he: 0, eht: 1 });
}

let cmld = client_by_mac(rs.clients, '02:aa:bb:cc:dd:04');
ok('roaming client MLD found', cmld != null);
if (cmld != null) {
	eq('client MLD ifname', cmld.ifname, 'phy0-mld0');
	eq('client MLD ssid', cmld.ssid, 'SBE1V1K_MLO');
	eq('client MLD band', cmld.band, '6GHz');
	eq('client MLD width', cmld.width, '160 MHz');
	eq('client MLD mld', cmld.mld, true);
	eq('client MLD signal', cmld.signal, -48);
	eq('client MLD inactive_ms', cmld.inactive_ms, 150);
	rate_eq('client MLD tx_rate', cmld.tx_rate, { rate: 4324000, mhz: 320, mcs: 14, nss: 3, ht: 0, vht: 0, he: 0, eht: 1 });
	rate_eq('client MLD rx_rate', cmld.rx_rate, { rate: 2401000, mhz: 160, mcs: 11, nss: 2, ht: 0, vht: 0, he: 1, eht: 0 });
}

// ------------------------------------- MLD negative: wifi-mld without ifname
setup_main_uci('');
let rs_noif = get_roaming_status();
eq('no-ifname roaming clients count', length(rs_noif.clients), 4);
let cmld_noif = client_by_mac(rs_noif.clients, '02:aa:bb:cc:dd:04');
ok('no-ifname MLD client found', cmld_noif != null);
if (cmld_noif != null)
	eq('no-ifname MLD client mld false', cmld_noif.mld, false);
let c5_noif = client_by_mac(rs_noif.clients, '02:aa:bb:cc:dd:02');
ok('no-ifname non-MLD client found', c5_noif != null);
if (c5_noif != null) {
	eq('no-ifname non-MLD client mld false', c5_noif.mld, false);
	eq('no-ifname non-MLD client signal intact', c5_noif.signal, -55);
}

// --------------------------- generic MLD mapping: arbitrary section/ifname
__reset();
let gc = cursor();
uci_set(gc, 'mlo9', 'wifi-mld', { ifname: 'phy1-mld9', ssid: 'MLO-ALT', encryption: 'sae', key: '12345678' });
put('ubus-devices.json', { devices: [ 'phy1-mld9' ] });
put('ubus-info-phy1-mld9.json', { mode: 'Master', ssid: 'MLO-ALT', channel: 37, frequency: 5955, htmode: 'EHT160' });
put('ubus-assoclist-phy1-mld9.json', '{"results":[' +
	'{"mac":"02:AA:BB:CC:DD:09","signal":-51,"inactive":77,' +
	'"tx":{"rate":4324000,"mhz":320,"mcs":14,"nss":3,"ht":0,"vht":0,"he":0,"eht":1},' +
	'"rx":{"rate":2401000,"mhz":160,"mcs":11,"nss":2,"ht":0,"vht":0,"he":1,"eht":0}}]}');

let rs_alt = get_roaming_status();
eq('alt mld clients count', length(rs_alt.clients), 1);
let calt = client_by_mac(rs_alt.clients, '02:aa:bb:cc:dd:09');
ok('alt mld client found', calt != null);
if (calt != null) {
	eq('alt mld ifname', calt.ifname, 'phy1-mld9');
	eq('alt mld ssid', calt.ssid, 'MLO-ALT');
	eq('alt mld band', calt.band, '6GHz');
	eq('alt mld width', calt.width, '160 MHz');
	eq('alt mld true', calt.mld, true);
	eq('alt mld signal', calt.signal, -51);
	eq('alt mld inactive_ms', calt.inactive_ms, 77);
	rate_eq('alt mld tx_rate', calt.tx_rate, { rate: 4324000, mhz: 320, mcs: 14, nss: 3, ht: 0, vht: 0, he: 0, eht: 1 });
	rate_eq('alt mld rx_rate', calt.rx_rate, { rate: 2401000, mhz: 160, mcs: 11, nss: 2, ht: 0, vht: 0, he: 1, eht: 0 });
}

gc.delete('wireless', 'mlo9', 'ifname');
let rs_alt_noif = get_roaming_status();
eq('alt no-ifname clients count', length(rs_alt_noif.clients), 1);
let calt_noif = client_by_mac(rs_alt_noif.clients, '02:aa:bb:cc:dd:09');
ok('alt no-ifname client found', calt_noif != null);
if (calt_noif != null)
	eq('alt no-ifname mld false', calt_noif.mld, false);

// ------------------------------------------------------------ fault tolerance
setup_main_uci('phy0-mld0');
write_main_fixtures();

put('ubus-devices.json', 'not-json');
let ms_bad = get_mesh_status();
eq('bad devices mesh role intact', ms_bad.role, 'main');
eq('bad devices mesh config intact', ms_bad.config.mesh_id, 'sbe1v1k-bh');
eq('bad devices mesh runtime null', ms_bad.runtime, null);
eq('bad devices mesh peers empty', length(ms_bad.peers), 0);
let rs_bad = get_roaming_status();
eq('bad devices roaming ap_count intact', rs_bad.ap_count, 2);
eq('bad devices roaming config intact', rs_bad.config.ieee80211k, true);
eq('bad devices roaming clients empty', length(rs_bad.clients), 0);

put('ubus-devices.json', '{"devices":"oops"}');
eq('devices non-array runtime null', get_mesh_status().runtime, null);
eq('devices non-array clients empty', length(get_roaming_status().clients), 0);

put('ubus-devices.json', '{"devices":[]}');
eq('devices empty runtime null', get_mesh_status().runtime, null);
eq('devices empty clients empty', length(get_roaming_status().clients), 0);

put('ubus-devices.json', '{"devices":["phy0-ap0"]}');
put('ubus-info-phy0-ap0.json', '{not-json');
put('ubus-assoclist-phy0-ap0.json', '{bad');
eq('corrupt info clients empty', length(get_roaming_status().clients), 0);
eq('corrupt info mesh runtime null', get_mesh_status().runtime, null);

put('ubus-info-phy0-ap0.json', { mode: 'Master', ssid: 'SBE-2.4G', channel: 6, frequency: 2437, htmode: 'HE20' });
eq('corrupt assoclist clients empty', length(get_roaming_status().clients), 0);

put('ubus-assoclist-phy0-ap0.json', '{"results":"oops"}');
eq('assoclist non-array clients empty', length(get_roaming_status().clients), 0);

put('ubus-assoclist-phy0-ap0.json', '{"results":[]}');
eq('assoclist empty clients empty', length(get_roaming_status().clients), 0);

// Restore fixtures: no cross-call state remains.
write_main_fixtures();
let ms_ok = get_mesh_status();
eq('restored mesh runtime found', ms_ok.runtime != null, true);
eq('restored mesh peers count', length(ms_ok.peers), 2);
eq('restored roaming clients count', length(get_roaming_status().clients), 4);

print(`${total - fails} PASS / ${fails} FAIL (total ${total})\n`);
exit(fails ? 1 : 0);
