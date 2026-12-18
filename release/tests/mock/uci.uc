// Minimal in-memory/file-backed uci mock for host-side syntax and API tests.

import { readfile, writefile } from 'fs';

function state_path() {
	let p = '';
	try { p = getenv('TEST_UCI_STATE') || ''; } catch (e) {}
	return p;
}

function default_data() {
	return {
		network: {
			lan: { '.type': 'interface', proto: 'static', ipaddr: '192.168.30.1', netmask: '255.255.255.0', device: 'br-lan' },
			wan: { '.type': 'interface', proto: 'dhcp', device: 'eth1', peerdns: '1', dns: [ '1.1.1.1', '8.8.8.8' ] },
			wan6: { '.type': 'interface', proto: 'dhcpv6', device: 'eth1' },
			br_lan: { '.type': 'device', name: 'br-lan', type: 'bridge', ports: [ 'eth0', 'eth2', 'eth3' ] }
		},
		dhcp: {
			lan: { '.type': 'dhcp', interface: 'lan', start: '100', limit: '150', ignore: '0', leasetime: '12h' }
		},
		firewall: {
			zlan: { '.type': 'zone', name: 'lan', network: [ 'lan' ] },
			zwan: { '.type': 'zone', name: 'wan', network: [ 'wan', 'wan6' ] }
		},
		'sbe-wan-txwatch': { wan: { '.type': 'watchdog', enabled: '1', device: 'eth1' } },
		wireless: {},
		wiro_devices: {}
	};
}

function load_state() {
	let p = state_path();
	if (p != '') {
		try {
			let raw = readfile(p);
			if (raw && trim(raw) != '') {
				let d = json(raw);
				if (type(d) == 'object' && length(d) > 0)
					return d;
			}
		} catch (e) {}
	}
	return default_data();
}

function save_state(d) {
	let p = state_path();
	if (p != '') {
		try { writefile(p, sprintf('%J', d)); } catch (e) {}
	}
}

let DATA = load_state();

export function __reset() {
	DATA = default_data();
	save_state(DATA);
};

export function __data() {
	return DATA;
};

export function cursor() {
	let obj = {
		load: function(cfg) { return DATA[cfg] || {}; },
		get: function(cfg, sec, opt) {
			let c = DATA[cfg];
			if (!c) return null;
			let s = c[sec];
			if (!s) return null;
			if (opt == null) return s;
			return (s[opt] != null) ? s[opt] : null;
		},
		set: function(cfg, sec, opt, val) {
			if (!DATA[cfg]) DATA[cfg] = {};
			if (!DATA[cfg][sec]) DATA[cfg][sec] = {};
			if (val == null)
				DATA[cfg][sec]['.type'] = opt;
			else
				DATA[cfg][sec][opt] = val;
			save_state(DATA);
		},
		delete: function(cfg, sec, opt) {
			if (!DATA[cfg] || !DATA[cfg][sec]) return;
			if (opt == null) delete DATA[cfg][sec];
			else delete DATA[cfg][sec][opt];
			save_state(DATA);
		},
		commit: function(cfg) { save_state(DATA); return true; },
		foreach: function(cfg, type, fn) {
			let c = DATA[cfg] || {};
			for (let name, sec in c) {
				if (type && sec['.type'] && sec['.type'] != type) continue;
				let s = { '.name': name };
				for (let k, v in sec) s[k] = v;
				fn(s);
			}
		}
	};
	return obj;
};
