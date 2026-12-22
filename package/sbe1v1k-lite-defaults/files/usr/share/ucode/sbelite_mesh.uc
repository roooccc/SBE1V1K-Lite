'use strict';

// SBE1V1K-Lite shared ucode Wi-Fi/client/OUI and mesh-sync helpers.
import { readfile, writefile, access, stat } from 'fs';
import { trim, valid_ipv4, run_cmd, spawn_bg } from 'sbelite_core';

/* ---------------- WiFi / client parsing ---------------- */

export function is_random_mac(mac) {
	if (!mac || length(mac) < 2)
		return false;
	let c = lc(substr(mac, 1, 1));
	return (c == '2' || c == '3' || c == '6' || c == '7' || c == 'a' || c == 'b' || c == 'e' || c == 'f');
};

export function parse_leases(raw) {
	let map = {};
	for (let line in split(raw || '', '\n')) {
		let p = split(trim(line), /\s+/);
		if (length(p) >= 4 && match(p[1], /^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$/)) {
			let mac = lc(p[1]);
			map[mac] = {
				ip: p[2] || '',
				hostname: (p[3] && p[3] != '*') ? p[3] : ''
			};
		}
	}
	return map;
};

export function parse_arp(raw) {
	let map = {};
	let lines = split(raw || '', '\n');
	for (let i = 1; i < length(lines); i++) {
		let p = split(trim(lines[i]), /\s+/);
		if (length(p) >= 6 && p[2] != '0x0' && match(p[3], /^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$/)) {
			let mac = lc(p[3]);
			map[mac] = { ip: p[0] || '', intr: p[5] || '' };
		}
	}
	return map;
};

/* ---------------- OUI lookup with cache ---------------- */

export function lookup_vendors(macs) {
	let result = {};
	let prefixes = {};
	let need = [];
	let cache_dir = '/tmp/sbe-oui-cache';
	if (!access(cache_dir))
		system('mkdir -p ' + cache_dir + ' 2>/dev/null');
	let cache_ok = access(cache_dir);

	for (let m in macs) {
		let ml = lc(m);
		if (!match(ml, /^([0-9a-f]{2}:){5}[0-9a-f]{2}$/))
			continue;
		if (is_random_mac(ml)) {
			result[ml] = '随机 MAC（手机隐私地址）';
			continue;
		}
		let p = uc(replace(ml, /:/g, ''));
		if (length(p) < 6)
			continue;
		p = substr(p, 0, 6);
		let cf = cache_dir + '/' + p;
		if (cache_ok && access(cf)) {
			let v = trim(readfile(cf) || '');
			if (v != '')
				result[ml] = v;
			continue;
		}
		if (!prefixes[p]) {
			prefixes[p] = true;
			push(need, p);
		}
	}

	if (length(need) > 0 && access('/usr/share/sbe/oui.txt')) {
		let pat = join('|', need);
		let out = run_cmd(`awk -F'\\t' '$1 ~ /^(${pat})$/ { print $1 "\\t" $2 }' /usr/share/sbe/oui.txt 2>/dev/null`);
		let pmap = {};
		for (let line in split(out, '\n')) {
			let kv = split(line, '\t');
			if (length(kv) >= 2)
				pmap[kv[0]] = trim(kv[1]);
		}
		for (let p in need) {
			let v = pmap[p] || '';
			if (cache_ok)
				writefile(cache_dir + '/' + p, v);
		}
		for (let m in macs) {
			let ml = lc(m);
			if (result[ml])
				continue;
			let p = uc(replace(ml, /:/g, ''));
			if (length(p) >= 6 && pmap[substr(p, 0, 6)])
				result[ml] = pmap[substr(p, 0, 6)];
		}
	}
	return result;
};

/* ---------------- mesh sync ---------------- */

/*
 * Pure-ucode SHA-256 (the target has no ucode digest module; spawning
 * sha256sum + a world-readable /tmp seed file also leaked key material).
 */
let sha_k = [
	0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
	0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
	0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
	0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
	0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
	0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
	0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
	0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2
];
let sha_h0 = [
	0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
	0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19
];

function sha_rotr(x, n) {
	return ((x >> n) | (x << (32 - n))) & 0xffffffff;
}

function sha256_hex(str) {
	let bytes = [];
	for (let i = 0; i < length(str); i++)
		push(bytes, ord(str, i));
	let bitlen = length(bytes) * 8;
	push(bytes, 0x80);
	while ((length(bytes) % 64) != 56)
		push(bytes, 0);
	let hi = int(bitlen / 4294967296);
	let lo = bitlen & 0xffffffff;
	for (let sh in [ 24, 16, 8, 0 ])
		push(bytes, (hi >> sh) & 0xff);
	for (let sh in [ 24, 16, 8, 0 ])
		push(bytes, (lo >> sh) & 0xff);

	let h = [];
	for (let x in sha_h0)
		push(h, x);
	for (let off = 0; off < length(bytes); off += 64) {
		let w = [];
		for (let i = 0; i < 16; i++) {
			let j = off + i * 4;
			push(w, ((bytes[j] << 24) | (bytes[j + 1] << 16) | (bytes[j + 2] << 8) | bytes[j + 3]) & 0xffffffff);
		}
		for (let i = 16; i < 64; i++) {
			let x = w[i - 15];
			let y = w[i - 2];
			let s0 = sha_rotr(x, 7) ^ sha_rotr(x, 18) ^ (x >> 3);
			let s1 = sha_rotr(y, 17) ^ sha_rotr(y, 19) ^ (y >> 10);
			push(w, (w[i - 16] + s0 + w[i - 7] + s1) & 0xffffffff);
		}
		let a = h[0], b = h[1], c = h[2], d = h[3];
		let e = h[4], f = h[5], g = h[6], hh = h[7];
		for (let i = 0; i < 64; i++) {
			let S1 = sha_rotr(e, 6) ^ sha_rotr(e, 11) ^ sha_rotr(e, 25);
			let ch = (e & f) ^ ((~e) & 0xffffffff & g);
			let t1 = (hh + S1 + ch + sha_k[i] + w[i]) & 0xffffffff;
			let S0 = sha_rotr(a, 2) ^ sha_rotr(a, 13) ^ sha_rotr(a, 22);
			let maj = (a & b) ^ (a & c) ^ (b & c);
			let t2 = (S0 + maj) & 0xffffffff;
			hh = g; g = f; f = e;
			e = (d + t1) & 0xffffffff;
			d = c; c = b; b = a;
			a = (t1 + t2) & 0xffffffff;
		}
		h[0] = (h[0] + a) & 0xffffffff;
		h[1] = (h[1] + b) & 0xffffffff;
		h[2] = (h[2] + c) & 0xffffffff;
		h[3] = (h[3] + d) & 0xffffffff;
		h[4] = (h[4] + e) & 0xffffffff;
		h[5] = (h[5] + f) & 0xffffffff;
		h[6] = (h[6] + g) & 0xffffffff;
		h[7] = (h[7] + hh) & 0xffffffff;
	}
	let out = '';
	for (let x in h)
		out += sprintf('%08x', x);
	return out;
}

export function sync_token_from_key(key) {
	key = trim(key || '');
	if (key == '')
		return '';
	return sha256_hex('sbe-mesh-sync:' + key);
};

export function mesh_read_key(c) {
	if (access('/etc/sbe-mesh-sync.key')) {
		let k = trim(readfile('/etc/sbe-mesh-sync.key') || '');
		if (k != '')
			return k;
	}
	if (c) {
		if (access('/etc/config/wireless'))
			c.load('wireless');
		let key = '';
		c.foreach('wireless', 'wifi-iface', (s) => {
			if (key != '')
				return;
			if (s.mode == 'mesh' && s.key && length(trim(s.key)) > 0)
				key = trim(s.key);
		});
		if (key != '')
			return key;
	}
	return '';
};

export function mesh_read_aliases(c) {
	let map = {};
	if (!c || !access('/etc/config/sbe_devices'))
		return map;
	c.load('sbe_devices');
	c.foreach('sbe_devices', 'device', (s) => {
		if (s.mac) {
			map[lc(trim(s.mac))] = {
				alias: trim(s.alias || ''),
				note: trim(s.note || '')
			};
		}
	});
	return map;
};

export function fetch_mesh_main(gw, cache, max_age, token) {
	cache = cache || '/tmp/sbe_main_leases.json';
	if (!valid_ipv4(gw))
		return {};
	if (!match(cache, /^[A-Za-z0-9_.\/-]+$/))
		return {};
	let now = time();
	let st = stat(cache);
	let stale = (!st || !max_age || (now - st.mtime) > max_age);
	if (stale && token && match(token, /^[0-9a-fA-F]{64}$/)) {
		let fail = cache + '.fail';
		let pend = cache + '.pending';
		let fail_st = stat(fail);
		let pend_st = stat(pend);
		// Do not retry a failed upstream every request; wait 60 s. Also avoid
		// spawning a second fetch while one is still in flight.
		let cooling = fail_st && (now - fail_st.mtime) < 60;
		let pending = pend_st && (now - pend_st.mtime) < 15;
		if (!cooling && !pending && writefile(pend, '1')) {
			let tmp = cache + '.tmp';
			spawn_bg(sprintf(
				"if wget -q -T 2 --header='X-SBE-Token: %s' -O '%s' 'http://%s/cgi-bin/sbe-mesh-sync' >/dev/null 2>&1 && [ -s '%s' ] && mv -f '%s' '%s'; then rm -f '%s'; else rm -f '%s'; touch '%s'; fi; rm -f '%s'",
				token, tmp, gw, tmp, tmp, cache, fail, tmp, fail, pend));
		}
	}
	let raw = readfile(cache);
	if (!raw)
		return {};
	try {
		let j = json(raw);
		return (j && j.devices) ? j.devices : {};
	} catch (e) {
		return {};
	}
};

export function mesh_main_devices(c, cache, max_age) {
	if (!c)
		return {};
	if (access('/etc/config/dhcp'))
		c.load('dhcp');
	if (access('/etc/config/network'))
		c.load('network');
	if (c.get('dhcp', 'lan', 'ignore') != '1')
		return {};
	let gw = trim(c.get('network', 'lan', 'gateway') || '');
	if (!valid_ipv4(gw))
		return {};
	let key = mesh_read_key(c);
	let token = sync_token_from_key(key);
	return fetch_mesh_main(gw, cache || '/tmp/sbe_main_leases.json', max_age || 10, token);
};

// Merge local leases/ARP, static DHCP hosts, main-router leases and local aliases
// into one normalized client map. Used by mesh-sync, sync_leases and sbe-toolbox
// so every page sees the same IP/hostname/alias precedence.
export function merge_client_sources(leases, arp, hosts, main_devs, aliases, opts) {
	opts = opts || {};
	let out = {};
	let macs = [];
	let seen = {};
	let add = (m) => {
		m = lc(trim(m || ''));
		if (m == '' || seen[m])
			return;
		seen[m] = true;
		push(macs, m);
	};
	for (let m in (leases || {})) add(m);
	for (let m in (arp || {})) add(m);
	for (let m in (hosts || {})) add(m);
	for (let m in (main_devs || {})) add(m);
	for (let m in (aliases || {})) add(m);
	for (let m in macs) {
		let l = (leases || {})[m] || {};
		let a = (arp || {})[m] || {};
		let h = (hosts || {})[m] || {};
		let md = (main_devs || {})[m] || {};
		let al = (aliases || {})[m] || {};
		let ip = l.ip || a.ip || h.ip || md.ip || '';
		let host = l.hostname || h.host || h.hostname || md.host || '';
		let alias = al.alias || md.alias || '';
		let note = al.note || md.note || '';
		if (host == '' && opts.gw && ip == opts.gw && opts.gw_host)
			host = opts.gw_host;
		out[m] = { ip: ip, host: host, alias: alias, note: note };
	}
	return out;
};


export function mesh_peer_allowed(remote) {
	remote = trim(remote || '');
	if (remote == '')
		return true;
	return match(remote, /^(127\.|10\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.|::1$|fc|fd|fe80:|::ffff:(127\.|10\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.))/) != null;
};

export function token_matches(token, expected) {
	token = lc(trim(token || ''));
	expected = lc(trim(expected || ''));
	if (token == '' || expected == '' || length(token) != length(expected))
		return false;
	let diff = 0;
	for (let i = 0; i < length(token); i++)
		diff |= ord(token, i) ^ ord(expected, i);
	return diff == 0;
};

export function enrich_client_record(item, aliases, main_devs, vendors, lan_gw, opts) {
	if (!item || !item.mac)
		return item;
	opts = opts || {};
	let ml = lc(trim(item.mac));
	let a = (aliases && aliases[ml]) || { alias: '', note: '' };
	let md = (main_devs && main_devs[ml]) || { ip: '', host: '', alias: '', note: '' };
	let v = (vendors && vendors[ml]) || '';
	let old_host = trim(item.hostname || item.host || '');
	let real_host = (old_host != '' && old_host != '*') ? old_host : (md.host || '');
	if (real_host == '' && lan_gw && item.ip == lan_gw)
		real_host = '主路由';
	let eff_alias = a.alias || md.alias || '';
	let eff_note = a.note || md.note || '';
	if (opts.fill_meta) {
		if ((!item.ip || trim(item.ip) == '') && md.ip)
			item.ip = md.ip;
		item.alias = eff_alias;
		item.note = eff_note;
		item.device_name = real_host;
		item.is_random_mac = is_random_mac(ml);
		item.vendor = v;
	}
	else if (v != '' && (!item.vendor || trim(item.vendor) == '')) {
		item.vendor = v;
	}
	if (eff_alias != '')
		item.hostname = eff_alias;
	else if (real_host != '')
		item.hostname = real_host;
	else if (v != '')
		item.hostname = v;
	else if (opts.unknown_hostname)
		item.hostname = '未知设备';
	else if (!opts.fill_meta && item.vendor && trim(item.vendor) != '')
		item.hostname = trim(item.vendor);
	return item;
};

export function enrich_device_list(data, aliases, main_devs, lan_gw) {
	let devs = (data && data.result && data.result.devices) ? data.result.devices : null;
	if (!devs)
		return data;
	let macs = [];
	for (let d in devs)
		if (d && d.mac)
			push(macs, d.mac);
	let vendors = lookup_vendors(macs);
	for (let d in devs) {
		if (!d || !d.mac)
			continue;
		enrich_client_record(d, aliases, main_devs, vendors, lan_gw, { fill_meta: false, unknown_hostname: false });
	}
	return data;
};
