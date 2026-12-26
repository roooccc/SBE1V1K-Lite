'use strict';

// SBE1V1K-Lite shared ucode Wi-Fi/client/OUI and mesh-sync helpers.
import { readfile, writefile, access, stat, mkstemp, popen, unlink, open, dirname } from 'fs';
import { trim, valid_ipv4, run_cmd, spawn_bg, sbe_run_dir, private_dir_ok, ensure_private_dir } from 'sbelite_core';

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
	let cache_dir = sbe_run_dir() + '/oui-cache';
	let cache_ok = ensure_private_dir(sbe_run_dir()) && ensure_private_dir(cache_dir);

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

/* Derive the sync token with the system sha256sum; the key stays in an
 * anonymous 0600 temp file passed to the child as stdin, never in argv. */
function sha256sum_stdin(str) {
	let fh = mkstemp('/tmp/sbe-sha-XXXXXX');
	if (!fh)
		return '';
	let w = fh.write(str);
	fh.flush();
	if (w != length(str) || str == '' || !fh.seek(0)) {
		fh.close();
		return '';
	}
	let fd = fh.fileno();
	let v = open(sprintf('/proc/self/fd/%d', fd), 'r');
	let back = v ? v.read('all') : null;
	if (v)
		v.close();
	if (back != str) {
		fh.close();
		return '';
	}
	let p = popen(sprintf('sha256sum < /proc/self/fd/%d 2>/dev/null', fd), 'r');
	if (!p) {
		fh.close();
		return '';
	}
	let out = p.read('all') || '';
	let rc = p.close();
	fh.close();
	if (rc != 0)
		return '';
	let m = match(trim(out), /^([0-9a-f]{64})\s/);
	return m ? m[1] : '';
};

export function sync_token_from_key(key) {
	key = trim(key || '');
	if (key == '')
		return '';
	return sha256sum_stdin('sbe-mesh-sync:' + key);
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

export function fetch_mesh_main(gw, cache, max_age, token, opts) {
	opts = opts || {};
	let make_temp = opts.mkstemp || mkstemp;
	let default_cache = sbe_run_dir() + '/main_leases.json';
	cache = cache || default_cache;
	if (!valid_ipv4(gw))
		return {};
	if (!match(cache, /^[A-Za-z0-9_.\/-]+$/))
		return {};
	let cdir = dirname(cache);
	if (cache == default_cache) {
		if (!ensure_private_dir(sbe_run_dir()))
			return {};
	} else if (!private_dir_ok(cdir)) {
		return {};
	}
	if (!private_dir_ok(cdir))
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
			let hdr = make_temp('/tmp/sbe-hdr-XXXXXX');
			if (!hdr) {
				writefile(fail, '');
				unlink(pend);
			} else {
				let tmp = cache + '.tmp';
				let hline = sprintf('X-SBE-Token: %s\n', token);
				let hfd = hdr.fileno();
				let hw = hdr.write(hline);
				hdr.flush();
				let hok = (hw == length(hline) && hdr.seek(0));
				if (hok) {
					let hv = open(sprintf('/proc/self/fd/%d', hfd), 'r');
					let hback = hv ? hv.read('all') : null;
					if (hv)
						hv.close();
					hok = (hback == hline);
				}
				if (hok) {
					spawn_bg(sprintf(
						"if curl -fsS --max-time 2 -H @/proc/self/fd/%d -o '%s' 'http://%s/cgi-bin/sbe-mesh-sync' >/dev/null 2>&1 && [ -s '%s' ] && mv -f '%s' '%s'; then rm -f '%s'; else rm -f '%s'; touch '%s'; fi; rm -f '%s'",
						hfd, tmp, gw, tmp, tmp, cache, fail, tmp, fail, pend));
				} else {
					writefile(fail, '');
					unlink(pend);
				}
				hdr.close();
			}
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
	return fetch_mesh_main(gw, cache || sbe_run_dir() + '/main_leases.json', max_age || 10, token);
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
