'use strict';

// SBE1V1K-Lite shared ucode core: text, IPv4, process and rollback helpers.
import { readfile, writefile, access, popen, stat, lstat, dirname } from 'fs';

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

export function pool_range(ip, mask, start, end) {
	let pfx = mask_prefix(mask);
	if (!valid_ipv4(ip) || pfx <= 0 || pfx >= 31 || !valid_ipv4(start) || !valid_ipv4(end))
		return null;
	let block = 4294967296 - ip4_int(mask);
	let ipn = ip4_int(ip);
	let net = ipn - (ipn % block);
	let last = net + block - 2;
	let stn = ip4_int(start);
	let enn = ip4_int(end);
	if (stn <= net || enn > last || stn > enn)
		return null;
	return { startOffset: stn - net, limit: enn - stn + 1 };
};

export function bool_true(v) {
	if (v == true || v == 1)
		return true;
	if (v == '1' || v == 'true')
		return true;
	return false;
};

export function bool_true_default(v, defv) {
	if (v == null)
		return defv;
	return bool_true(v);
};

export function find_wan_iface(c) {
	if (!c)
		return 'wan';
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
	if (!c)
		return 'eth1';
	let dev = '';
	if (iface != null && c.get('network', iface) != null)
		dev = trim(c.get('network', iface, 'device') || c.get('network', iface, 'ifname') || '');
	if (dev == '')
		dev = trim(c.get('network', 'wan', 'device') || c.get('network', 'wan', 'ifname') || '');
	if (dev == '')
		return 'eth1';
	return split(dev, ' ')[0] || 'eth1';
};

/* ---------------- root-private runtime directory ---------------- */

function safe_abs_path(p) {
	if (type(p) != 'string' || p == '' || !match(p, /^\/[A-Za-z0-9_.\/-]+$/))
		return false;
	for (let seg in split(p, '/'))
		if (seg == '..')
			return false;
	return true;
};

export function sbe_run_dir() {
	let env = trim(getenv('SBE_RUN_DIR') || '');
	if (env != '' && safe_abs_path(env))
		return env;
	return '/var/run/sbe';
};

function sbe_current_uid() {
	let s = trim(run_cmd('id -u 2>/dev/null') || '');
	if (!match(s, /^[0-9]+$/))
		return -1;
	return int(s);
};

export function private_dir_ok(path) {
	if (!safe_abs_path(path))
		return false;
	let st = lstat(path);
	if (!st || st.type != 'directory')
		return false;
	if ((st.mode & 511) != 448)
		return false;
	let uid = sbe_current_uid();
	return uid >= 0 && st.uid == uid;
};

export function ensure_private_dir(path) {
	if (private_dir_ok(path))
		return true;
	if (!safe_abs_path(path))
		return false;
	if (lstat(path))
		return false;
	let pst = lstat(dirname(path));
	if (!pst || pst.type != 'directory')
		return false;
	system(sprintf("umask 077; mkdir '%s' 2>/dev/null", path));
	return private_dir_ok(path);
};

/* ---------------- network rollback ---------------- */

function rollback_dir() {
	return sbe_run_dir() + '/net-rollback';
};

export function rollback_restore_body(dir, restores, extra, opts) {
	opts = opts || {};
	if (!safe_abs_path(dir))
		return ':';
	let reload = '/etc/init.d/network reload >/dev/null 2>&1; /etc/init.d/dnsmasq restart >/dev/null 2>&1; /etc/init.d/firewall reload >/dev/null 2>&1; /etc/init.d/odhcpd restart >/dev/null 2>&1';
	let log = "logger -t sbe-net-rollback 'network config not confirmed, rolled back'";
	if (opts.test_silent === true) {
		reload = ':';
		log = ':';
	}
	if (restores != '' && !match(restores, /;[ \t]*$/))
		restores += ';';
	let tail = sprintf("rm -rf -- '%s'; %s; %s;", dir, log, reload);
	if (extra != '')
		tail += ' ' + extra;
	return sprintf("if [ -d '%s' ] && [ ! -L '%s' ]; then set -- $(ls -ldn '%s' 2>/dev/null); if [ \"$1\" = \"drwx------\" ] && [ \"$3\" = \"$(id -u)\" ]; then %s %s fi; fi", dir, dir, dir, restores, tail);
};

export function net_rollback_confirm() {
	let dir = rollback_dir();
	if (!private_dir_ok(dir))
		return false;
	let pid = trim(readfile(dir + '/pid') || '');
	if (match(pid, /^[0-9]+$/))
		system(sprintf('kill %s 2>/dev/null || true', pid));
	system(sprintf("rm -rf -- '%s'", dir));
	return true;
};

export function net_rollback_arm(files, seconds, extra_cmd, opts) {
	opts = opts || {};
	let config_dir = opts.config_dir || '/etc/config';
	if (!safe_abs_path(config_dir))
		return false;
	net_rollback_confirm();
	let names = [];
	for (let cfg in files) {
		if (!match(cfg, /^[a-zA-Z0-9_-]+$/))
			continue;
		if (access(config_dir + '/' + cfg))
			push(names, cfg);
	}
	if (length(names) == 0)
		return false;
	let secs = int(seconds || 90);
	if (secs < 30)
		secs = 30;
	if (secs > 300)
		secs = 300;
	let run = sbe_run_dir();
	if (!ensure_private_dir(run))
		return false;
	let dir = rollback_dir();
	if (!private_dir_ok(dir)) {
		if (lstat(dir))
			return false;
		if (!ensure_private_dir(dir))
			return false;
	}
	let restores = '';
	for (let cfg in names) {
		system(sprintf("umask 077; cp -f '%s/%s' '%s/%s' 2>/dev/null", config_dir, cfg, dir, cfg));
		if (!access(dir + '/' + cfg))
			return false;
		restores += sprintf('[ -f "%s/%s" ] && cp -f "%s/%s" "%s/%s"; ', dir, cfg, dir, cfg, config_dir, cfg);
	}
	let extra = '';
	if (extra_cmd != null) {
		let ec = trim('' + extra_cmd);
		if (ec != '' && match(ec, /^[A-Za-z0-9_ .;:\/-]+$/))
			extra = sprintf('(%s) >/dev/null 2>&1 || true; ', ec);
	}
	let body = rollback_restore_body(dir, restores, extra, opts);
	system(sprintf("( sleep %d; %s ) >/dev/null 2>&1 & p=$!; ( umask 077; echo $p > '%s/pid' )", secs, body, dir));
	return true;
};
