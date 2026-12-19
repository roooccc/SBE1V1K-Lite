
// SBE1V1K-Lite shared ucode library (installed to /usr/share/ucode/sbelite.uc).
// Only depends on the built-in fs module so the pure helpers can be unit
// tested with a host ucode build.

import { readfile, writefile, access, popen, stat } from 'fs';

export function trim(s) {
	return s ? replace(s, /^\s+|\s+$/g, '') : '';
};

export function as_list(v) {
	if (v == null)
		return [];
	if (type(v) == 'array')
		return v;
	return [ v ];
};

export function arr_has(arr, val) {
	for (let x in arr)
		if (x == val)
			return true;
	return false;
};

export function valid_ipv4(s) {
	s = trim(s || '');
	let m = match(s, /^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$/);
	if (!m)
		return false;
	for (let i = 1; i <= 4; i++) {
		let n = int(m[i]);
		if (n < 0 || n > 255)
			return false;
	}
	return true;
};

export function ip4_int(s) {
	let p = split(trim(s || ''), '.');
	if (length(p) != 4)
		return 0;
	return int(p[0]) * 16777216 + int(p[1]) * 65536 + int(p[2]) * 256 + int(p[3]);
};

export function int_ip4(n) {
	n = int(n);
	if (n < 0)
		n = 0;
	let a = int(n / 16777216) % 256;
	let b = int(n / 65536) % 256;
	let c = int(n / 256) % 256;
	let d = n % 256;
	return sprintf('%d.%d.%d.%d', a, b, c, d);
};

export function mask_prefix(mask) {
	if (!valid_ipv4(mask))
		return -1;
	let p = split(trim(mask), '.');
	let bits = '';
	for (let x in p) {
		let n = int(x);
		for (let i = 7; i >= 0; i--)
			bits += (int(n / (1 << i)) % 2) ? '1' : '0';
	}
	let m = match(bits, /^(1*)(0*)$/);
	if (!m)
		return -1;
	return length(m[1]);
};

export function prefix_mask(prefix) {
	let n = int(prefix);
	if (n < 0 || n > 32)
		return '';
	let oct = [ 0, 0, 0, 0 ];
	for (let i = 0; i < 4; i++) {
		let b = n - i * 8;
		if (b >= 8)
			oct[i] = 255;
		else if (b > 0)
			oct[i] = 256 - (1 << (8 - b));
		else
			oct[i] = 0;
	}
	return sprintf('%d.%d.%d.%d', oct[0], oct[1], oct[2], oct[3]);
};

export function valid_mask(mask) {
	let pfx = mask_prefix(mask);
	return pfx > 0 && pfx <= 30;
};

export function pool_bounds(ip, mask, start_off, limit) {
	let pfx = mask_prefix(mask);
	if (!valid_ipv4(ip) || pfx <= 0 || pfx >= 31)
		return null;
	let block = 4294967296 - ip4_int(mask);
	let ipn = ip4_int(ip);
	let net = ipn - (ipn % block);
	let bcast = net + block - 1;
	let first = net + 1;
	let last = bcast - 1;
	let st = net + start_off;
	let en = st + limit - 1;
	if (st < first)
		st = first;
	if (en > last)
		en = last;
	if (st > last || en < first || st > en)
		return null;
	return { net: net, bcast: bcast, start: st, end: en };
};

export function parse_json_body(raw) {
	let s = trim(raw || '');
	if (s == '')
		return {};
	try {
		let v = json(s);
		return (type(v) == 'object') ? v : null;
	} catch (e) {
		return null;
	}
};

export function run_cmd(cmd) {
	let p = popen(cmd, 'r');
	if (!p)
		return '';
	let out = p.read('all');
	p.close();
	return out || '';
};

export function spawn_bg(cmd) {
	system(sprintf('(%s) </dev/null >/dev/null 2>&1 &', cmd));
};

export function reload_bg(cmd) {
	system(sprintf('(sleep 1; %s) >/dev/null 2>&1 &', cmd));
};

/* ---------------- software sources ---------------- */

export function soft_sources() {
	return [
		{ identity: 'openwrt', name: 'OpenWrt 官方源', url: 'https://downloads.openwrt.org/' },
		{ identity: 'tuna', name: '清华大学', url: 'https://mirrors.tuna.tsinghua.edu.cn/openwrt/' },
		{ identity: 'ustc', name: '中科大', url: 'https://mirrors.ustc.edu.cn/openwrt/' },
		{ identity: 'aliyun', name: '阿里云', url: 'https://mirrors.aliyun.com/openwrt/' },
		{ identity: 'tencent', name: '腾讯云', url: 'https://mirrors.cloud.tencent.com/openwrt/' },
		{ identity: 'sustech', name: '南方科技大学', url: 'https://mirrors.sustech.edu.cn/openwrt/' },
		{ identity: 'cernet', name: '教育网', url: 'https://mirrors.cernet.edu.cn/openwrt/' }
	];
};

export function soft_find_by_url(url) {
	url = trim(url || '');
	if (url == '')
		return null;
	for (let s in soft_sources()) {
		let base = replace(s.url, /\/+$/, '');
		if (index(url, base) == 0)
			return s;
		if (s.identity == 'openwrt' &&
		    (index(url, 'http://downloads.openwrt.org') == 0 ||
		     index(url, 'https://downloads.openwrt.org') == 0))
			return s;
	}
	return null;
};

export function line_url(line) {
	let t = trim(line || '');
	if (t == '' || substr(t, 0, 1) == '#')
		return '';
	let p = split(t, /\s+/);
	if (length(p) >= 3 && p[0] == 'src/gz')
		return p[2];
	if (length(p) >= 1 && match(p[0], /^https?:\/\//))
		return p[0];
	return '';
};

export function soft_current_from_raw(raw) {
	for (let line in split(raw || '', '\n')) {
		let url = line_url(line);
		if (url != '') {
			let s = soft_find_by_url(url);
			if (s)
				return s;
		}
	}
	return null;
};

export function rewrite_url(url, newbase) {
	let suffix = '';
	let p = index(url, '/releases/');
	if (p < 0)
		p = index(url, '/snapshots/');
	if (p >= 0) {
		suffix = substr(url, p + 1, length(url) - (p + 1));
	}
	else {
		let base = soft_find_by_url(url);
		if (!base)
			return '';
		let b = replace(base.url, /\/+$/, '');
		if (index(url, b) == 0)
			suffix = substr(url, length(b) + 1, length(url) - length(b) - 1);
		else
			suffix = '';
	}
	suffix = replace(suffix, /^\/+/, '');
	return replace(newbase, /\/+$/, '') + '/' + suffix;
};

export function rewrite_feed_line(line, newbase) {
	let t = trim(line || '');
	if (t == '' || substr(t, 0, 1) == '#')
		return line;
	let lead = match(line, /^(\s*)/);
	let ws = lead ? lead[1] : '';
	let p = split(t, /\s+/);
	if (length(p) >= 3 && p[0] == 'src/gz') {
		let nu = rewrite_url(p[2], newbase);
		if (nu == '')
			return line;
		let rest = '';
		for (let i = 3; i < length(p); i++)
			rest += ' ' + p[i];
		return ws + p[0] + ' ' + p[1] + ' ' + nu + rest;
	}
	if (length(p) >= 1 && match(p[0], /^https?:\/\//)) {
		let nu = rewrite_url(p[0], newbase);
		if (nu == '')
			return line;
		let rest = '';
		for (let i = 1; i < length(p); i++)
			rest += ' ' + p[i];
		return ws + nu + rest;
	}
	return line;
};

export function rewrite_feed_content(raw, newbase) {
	let out = [];
	for (let line in split(raw || '', '\n'))
		push(out, rewrite_feed_line(line, newbase));
	let joined = '';
	for (let i = 0; i < length(out); i++) {
		joined += out[i];
		if (i + 1 < length(out))
			joined += '\n';
	}
	return joined;
};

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
		if (!ml)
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

	if (length(need) > 0 && access('/usr/share/wiro/oui.txt')) {
		let pat = join('|', need);
		let out = run_cmd(`awk -F'\\t' '$1 ~ /^(${pat})$/ { print $1 "\\t" $2 }' /usr/share/wiro/oui.txt 2>/dev/null`);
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

/* ---------------- Wiro mesh sync ---------------- */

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
	return sha256_hex('wiro-mesh-sync:' + key);
};

export function wiro_read_key(c) {
	if (access('/etc/sbe-wiro-sync.key')) {
		let k = trim(readfile('/etc/sbe-wiro-sync.key') || '');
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

export function wiro_read_aliases(c) {
	let map = {};
	if (!c || !access('/etc/config/wiro_devices'))
		return map;
	c.load('wiro_devices');
	c.foreach('wiro_devices', 'device', (s) => {
		if (s.mac) {
			map[lc(trim(s.mac))] = {
				alias: trim(s.alias || ''),
				note: trim(s.note || '')
			};
		}
	});
	return map;
};

export function fetch_wiro_main(gw, cache, max_age, token) {
	cache = cache || '/tmp/wiro_main_leases.json';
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
				"if wget -q -T 2 --header='X-Wiro-Token: %s' -O '%s' 'http://%s/cgi-bin/wiro-mesh-sync' >/dev/null 2>&1 && [ -s '%s' ] && mv -f '%s' '%s'; then rm -f '%s'; else rm -f '%s'; touch '%s'; fi; rm -f '%s'",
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

export function wiro_main_devices(c, cache, max_age) {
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
	let key = wiro_read_key(c);
	let token = sync_token_from_key(key);
	return fetch_wiro_main(gw, cache || '/tmp/wiro_main_leases.json', max_age || 10, token);
};

export function enrich_device_list(data, aliases, main_devs, lan_gw) {
	let devs = (data && data.result && data.result.devices) ? data.result.devices : null;
	if (!devs)
		return data;
	let macs = [];
	for (let d in devs) {
		if (d && d.mac)
			push(macs, d.mac);
	}
	let vendors = lookup_vendors(macs);
	aliases = aliases || {};
	main_devs = main_devs || {};
	for (let d in devs) {
		if (!d || !d.mac)
			continue;
		let ml = lc(d.mac);
		let a = aliases[ml] || { alias: '', note: '' };
		let md = main_devs[ml] || { ip: '', host: '', alias: '', note: '' };
		let v = vendors[ml] || '';
		let eff_alias = a.alias || md.alias || '';
		let real_host = (d.hostname && length(trim(d.hostname)) > 0 && d.hostname != '*') ? trim(d.hostname) : (md.host || '');
		if (length(real_host) == 0 && lan_gw && d.ip == lan_gw)
			real_host = '主路由';
		if (eff_alias && length(eff_alias) > 0)
			d.hostname = eff_alias;
		else if (real_host && length(real_host) > 0)
			d.hostname = real_host;
		else if (v && length(v) > 0)
			d.hostname = v;
		else if (d.vendor && length(trim(d.vendor)) > 0)
			d.hostname = trim(d.vendor);
		if (v && length(v) > 0 && (!d.vendor || length(trim(d.vendor)) == 0))
			d.vendor = v;
	}
	return data;
};

/* ---------------- network rollback ---------------- */

export function net_rollback_confirm() {
	system('if [ -f /tmp/sbe-net-rollback/pid ]; then kill "$(cat /tmp/sbe-net-rollback/pid)" 2>/dev/null || true; fi; rm -rf /tmp/sbe-net-rollback');
};

export function net_rollback_arm(files, seconds, extra_cmd) {
	net_rollback_confirm();
	let names = [];
	for (let cfg in files) {
		if (!match(cfg, /^[a-zA-Z0-9_-]+$/))
			continue;
		if (access('/etc/config/' + cfg))
			push(names, cfg);
	}
	if (length(names) == 0)
		return false;
	let secs = int(seconds || 90);
	if (secs < 30)
		secs = 30;
	if (secs > 300)
		secs = 300;
	system('mkdir -p /tmp/sbe-net-rollback');
	for (let cfg in names)
		system(sprintf('cp -f /etc/config/%s /tmp/sbe-net-rollback/%s', cfg, cfg));
	let restore = '';
	for (let cfg in names) {
		restore += sprintf(
			'[ -f /tmp/sbe-net-rollback/%s ] && cp -f /tmp/sbe-net-rollback/%s /etc/config/%s; ',
			cfg, cfg, cfg);
	}
	let extra = '';
	if (extra_cmd != null) {
		let ec = trim('' + extra_cmd);
		if (ec != '' && match(ec, /^[A-Za-z0-9_ .;:\/-]+$/))
			extra = sprintf('(%s) >/dev/null 2>&1 || true; ', ec);
	}
	system(sprintf(
		"(sleep %d; if [ -d /tmp/sbe-net-rollback ]; then %s rm -rf /tmp/sbe-net-rollback; logger -t sbe-net-rollback 'network config not confirmed, rolled back'; /etc/init.d/network reload >/dev/null 2>&1; /etc/init.d/dnsmasq restart >/dev/null 2>&1; /etc/init.d/firewall reload >/dev/null 2>&1; /etc/init.d/odhcpd restart >/dev/null 2>&1; %sfi) >/dev/null 2>&1 & echo $! > /tmp/sbe-net-rollback/pid",
		secs, restore, extra));
	return true;
};
