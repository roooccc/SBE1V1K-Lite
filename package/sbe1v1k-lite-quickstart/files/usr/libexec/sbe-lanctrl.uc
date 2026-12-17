#!/usr/bin/ucode
'use strict';

import { readfile, writefile, access, popen } from 'fs';
import { cursor } from 'uci';

const LIMITS_CONF = 'sbe_lanctrl';

function trim(s) {
	return s ? replace(s, /^\s+|\s+$/g, '') : '';
}

function as_list(v) {
	if (v == null)
		return [];
	if (type(v) == 'array')
		return v;
	return [v];
}

function valid_ipv4(s) {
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
}

function valid_mac(s) {
	return match(trim(s || ''), /^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$/) != null;
}

function norm_mac(s) {
	return uc(trim(s || ''));
}

function sec_name(mac) {
	return 'd_' + replace(lc(mac), /[^0-9a-f]/g, '');
}

function norm_hm(s) {
	let m = match(trim(s || ''), /^([0-9]{1,2}):([0-9]{2})$/);
	if (!m)
		return '';
	let h = int(m[1]);
	let mi = int(m[2]);
	if (h < 0 || h > 23 || mi < 0 || mi > 59)
		return '';
	return sprintf('%02d:%02d', h, mi);
}

function bool_true(v) {
	if (v == true || v == 1)
		return true;
	if (v == '1' || v == 'true')
		return true;
	return false;
}

function bool_true_default(v, defv) {
	if (v == null)
		return defv;
	return bool_true(v);
}

function err(msg) {
	return sprintf('%J\n', { error: msg });
}

function parse_body(raw) {
	let s = trim(raw || '');
	if (s == '')
		return {};
	try {
		return json(s);
	} catch (e) {
		return null;
	}
}

function load_conf(c, name) {
	if (access('/etc/config/' + name))
		c.load(name);
}

function run_cmd(cmd) {
	let p = popen(cmd, 'r');
	if (!p)
		return '';
	let out = p.read('all');
	p.close();
	return out || '';
}

function reload_dnsmasq() {
	system('/etc/init.d/dnsmasq reload >/dev/null 2>&1 &');
}

function apply_limits() {
	system('/usr/sbin/sbe-lanctrl-apply >/dev/null 2>&1');
}

function net_info() {
	let c = cursor();
	load_conf(c, 'network');
	let ip = trim(c.get('network', 'lan', 'ipaddr') || '');
	if (ip != '')
		ip = split(ip, '/')[0];
	if (!valid_ipv4(ip))
		ip = '192.168.30.1';
	let gw = trim(c.get('network', 'lan', 'gateway') || '');
	if (!valid_ipv4(gw))
		gw = '';
	return { lan_ip: ip, lan_gw: gw };
}

function read_leases() {
	let map = {};
	let raw = readfile('/tmp/dhcp.leases') || '';
	for (let line in split(raw, '\n')) {
		let p = split(trim(line), /\s+/);
		if (length(p) >= 4 && valid_mac(p[1])) {
			let mac = norm_mac(p[1]);
			map[mac] = {
				ip: p[2] || '',
				hostname: (p[3] && p[3] != '*') ? p[3] : ''
			};
		}
	}
	return map;
}

function read_arp() {
	let map = {};
	let raw = readfile('/proc/net/arp') || '';
	let lines = split(raw, '\n');
	for (let i = 1; i < length(lines); i++) {
		let p = split(trim(lines[i]), /\s+/);
		if (length(p) >= 6 && p[2] != '0x0' && valid_mac(p[3])) {
			let mac = norm_mac(p[3]);
			map[mac] = { ip: p[0] || '', intr: p[5] || '' };
		}
	}
	return map;
}

function read_aliases() {
	let map = {};
	if (!access('/etc/config/wiro_devices'))
		return map;
	let c = cursor();
	c.load('wiro_devices');
	c.foreach('wiro_devices', 'device', (s) => {
		if (s.mac) {
			let mac = norm_mac(s.mac);
			if (valid_mac(mac) && s.alias)
				map[mac] = trim(s.alias);
		}
	});
	return map;
}

function read_tags(c) {
	let tags = [];
	c.foreach('dhcp', 'tag', (s) => {
		let name = s['.name'];
		let opts = as_list(s.dhcp_option);
		let gw = trim(s.gateway || '');
		if (!valid_ipv4(gw)) {
			gw = '';
			for (let o in opts) {
				let m = match(trim(o), /^3,(.+)$/);
				if (m && valid_ipv4(m[1])) {
					gw = trim(m[1]);
					break;
				}
			}
		}
		let title = trim(s.tag_title || '');
		push(tags, {
			tagTitle: title || name,
			tagName: name,
			gateway: gw,
			dhcpOption: opts,
			autoCreated: (name == 't_auto')
		});
	});
	return tags;
}

function tag_map(tags) {
	let map = {};
	for (let t in tags)
		map[t.tagName] = t;
	return map;
}

function read_hosts(c) {
	let hosts = {};
	c.foreach('dhcp', 'host', (s) => {
		let macv = as_list(s.mac);
		let macs = [];
		for (let x in macv) {
			for (let m in split(trim(x), /\s+/)) {
				if (valid_mac(m))
					push(macs, norm_mac(m));
			}
		}
		for (let mac in macs) {
			hosts[mac] = {
				hostname: trim(s.name || ''),
				assignedIP: trim(s.ip || ''),
				bindIP: (trim(s.ip || '') != ''),
				tagName: trim(s.tag || '')
			};
		}
	});
	return hosts;
}

function find_host_section(c, mac) {
	let found = '';
	c.foreach('dhcp', 'host', (s) => {
		if (found != '')
			return;
		let macv = as_list(s.mac);
		for (let x in macv) {
			for (let m in split(trim(x), /\s+/)) {
				if (valid_mac(m) && norm_mac(m) == mac) {
					found = s['.name'];
					return;
				}
			}
		}
	});
	return found;
}

function read_dhcp_gateway(c, lan_ip) {
	let opts = as_list(c.get('dhcp', 'lan', 'dhcp_option'));
	for (let o in opts) {
		let m = match(trim(o), /^3,(.+)$/);
		if (m && valid_ipv4(m[1]))
			return trim(m[1]);
	}
	let gw = trim(c.get('dhcp', 'lan', 'dhcp_gateway') || '');
	if (valid_ipv4(gw))
		return gw;
	return lan_ip;
}

function auto_tag_title(gw, net) {
	if (valid_ipv4(net.lan_gw) && gw == net.lan_gw && gw != net.lan_ip)
		return 'parent';
	if (gw == net.lan_ip)
		return 'myself';
	return 'bypass';
}

function write_auto_tag(c, gw, net) {
	c.set('dhcp', 't_auto', 'tag');
	c.set('dhcp', 't_auto', 'tag_title', auto_tag_title(gw, net));
	c.set('dhcp', 't_auto', 'gateway', gw);
	c.set('dhcp', 't_auto', 'dhcp_option', [ '3,' + gw, '6,' + gw ]);
}

function read_limits(c) {
	let limits = [];
	c.foreach(LIMITS_CONF, 'speed', (s) => {
		let mac = norm_mac(s.mac || '');
		if (!valid_mac(mac))
			return;
		let days = [];
		let rawdays = as_list(s.days);
		for (let x in rawdays) {
			for (let d in split(trim(x), /[,\s]+/)) {
				let n = int(d);
				if (n >= 1 && n <= 7) {
					let dup = false;
					for (let e in days)
						if (e == n)
							dup = true;
					if (!dup)
						push(days, n);
				}
			}
		}
		if (length(days) == 0) {
			for (let n = 1; n <= 7; n++)
				push(days, n);
		}
		let slots = [];
		let rawslots = as_list(s.slot);
		for (let x in rawslots) {
			let p = split(trim(x), '-');
			if (length(p) == 2) {
				let st = norm_hm(p[0]);
				let en = norm_hm(p[1]);
				if (st != '' && en != '')
					push(slots, { start: st, end: en });
			}
		}
		if (length(slots) == 0)
			push(slots, { start: '22:00', end: '07:00' });
		push(limits, {
			section: s['.name'],
			mac: mac,
			ip: trim(s.ip || ''),
			enabled: s.enabled == '1',
			download: int(s.download || 0),
			upload: int(s.upload || 0),
			blocked: s.blocked == '1',
			comment: trim(s.comment || ''),
			timeEnabled: s.time_enabled == '1',
			days: days,
			slots: slots
		});
	});
	return limits;
}

function api_global_configs() {
	let net = net_info();
	let c = cursor();
	load_conf(c, 'dhcp');
	load_conf(c, 'network');
	let ignore = c.get('dhcp', 'lan', 'ignore');
	let enabled = !(ignore == '1' || ignore == 1 || ignore == 'true');
	let cur_gw = read_dhcp_gateway(c, net.lan_ip);
	let tags = read_tags(c);
	let sels = [];
	let seen = {};
	let add_sel = (gw, title) => {
		if (!valid_ipv4(gw) || seen[gw])
			return;
		seen[gw] = true;
		push(sels, { gateway: gw, title: title || '' });
	};
	let cur_title = '';
	if (cur_gw == net.lan_ip)
		cur_title = 'myself';
	else if (valid_ipv4(net.lan_gw) && cur_gw == net.lan_gw)
		cur_title = 'parent';
	else {
		for (let t in tags) {
			if (t.tagName != 't_auto' && t.gateway == cur_gw) {
				cur_title = t.tagTitle || t.tagName;
				break;
			}
		}
		if (cur_title == '')
			cur_title = 'bypass';
	}
	add_sel(cur_gw, cur_title);
	add_sel(net.lan_ip, 'myself');
	if (valid_ipv4(net.lan_gw))
		add_sel(net.lan_gw, 'parent');
	for (let t in tags) {
		if (t.tagName == 't_auto')
			continue;
		if (valid_ipv4(t.gateway))
			add_sel(t.gateway, t.tagTitle || t.tagName);
	}
	let res = {
		dhcpGlobal: {
			dhcpEnabled: enabled,
			dhcpGateway: cur_gw,
			gatewaySels: sels
		},
		dhcpTags: tags,
		speedLimit: {
			enabled: true,
			uploadSpeed: '',
			downloadSpeed: ''
		}
	};
	return sprintf('%J\n', { result: res });
}

function api_dhcp_gateway(body) {
	let data = parse_body(body);
	if (!data)
		return err('invalid request');
	let gw = trim(data.dhcpGateway || '');
	if (!valid_ipv4(gw))
		return err('dhcp gateway is not a valid IP address');
	let enabled = bool_true_default(data.dhcpEnabled, true);
	let net = net_info();
	let c = cursor();
	if (!access('/etc/config/dhcp'))
		writefile('/etc/config/dhcp', '');
	c.load('dhcp');
	c.set('dhcp', 'lan', 'ignore', enabled ? '0' : '1');
	let opts = as_list(c.get('dhcp', 'lan', 'dhcp_option'));
	let nopts = [];
	for (let o in opts) {
		let t = trim(o);
		if (t == '' || match(t, /^[36],/))
			continue;
		push(nopts, t);
	}
	push(nopts, '3,' + gw);
	push(nopts, '6,' + gw);
	c.set('dhcp', 'lan', 'dhcp_option', nopts);
	write_auto_tag(c, gw, net);
	c.commit('dhcp');
	reload_dnsmasq();
	return '{}\n';
}

function valid_tag_name(name) {
	if (name == '' || length(name) > 32)
		return false;
	if (match(name, /^(lan|wan|wan6|odhcpd|dhcpd|t_auto)$/))
		return false;
	return match(name, /^[A-Za-z0-9_]+$/) != null;
}

function api_dhcp_tags(body) {
	let data = parse_body(body);
	if (!data)
		return err('invalid request');
	let action = trim(data.action || '');
	let name = trim(data.tagName || '');
	let c = cursor();
	if (!access('/etc/config/dhcp'))
		writefile('/etc/config/dhcp', '');
	c.load('dhcp');
	if (action == 'delete') {
		if (name == '' || name == 't_auto')
			return err('cannot delete this tag');
		if (c.get('dhcp', name) != null)
			c.delete('dhcp', name);
		c.commit('dhcp');
		reload_dnsmasq();
		return '{}\n';
	}
	if (action != 'add' && action != 'modify')
		return err('action is required');
	if (!valid_tag_name(name))
		return err('invalid tag id (use t_ prefix, letters/numbers/underscore only)');
	let title = trim(data.tagTitle || '');
	if (title == '')
		return err('tag title is required');
	let opts = as_list(data.dhcpOption);
	let clean = [];
	let gw = '';
	for (let o in opts) {
		let t = trim(o);
		if (t == '')
			continue;
		push(clean, t);
		let m = match(t, /^3,(.+)$/);
		if (m && valid_ipv4(m[1]))
			gw = trim(m[1]);
	}
	if (!valid_ipv4(gw)) {
		for (let o in clean) {
			let m = match(o, /^6,(.+)$/);
			if (m && valid_ipv4(m[1])) {
				gw = trim(m[1]);
				break;
			}
		}
	}
	if (!valid_ipv4(gw))
		return err('dhcp gateway is not a valid IP address');
	if (length(clean) == 0)
		clean = [ '3,' + gw, '6,' + gw ];
	let exists = (c.get('dhcp', name) != null);
	if (action == 'add' && exists)
		return err('tag id already exists');
	if (action == 'modify' && !exists)
		return err('tag not found');
	c.set('dhcp', name, 'tag');
	c.set('dhcp', name, 'tag_title', title);
	c.set('dhcp', name, 'gateway', gw);
	c.set('dhcp', name, 'dhcp_option', clean);
	c.commit('dhcp');
	reload_dnsmasq();
	return '{}\n';
}

function api_static_device(body) {
	let data = parse_body(body);
	if (!data)
		return err('invalid request');
	let action = trim(data.action || '');
	let mac = norm_mac(data.assignedMac || data.mac || '');
	if (!valid_mac(mac))
		return err('invalid mac address');
	let net = net_info();
	let c = cursor();
	if (!access('/etc/config/dhcp'))
		writefile('/etc/config/dhcp', '');
	c.load('dhcp');
	let sec = find_host_section(c, mac);
	if (action == 'delete') {
		if (sec != '') {
			c.delete('dhcp', sec);
			c.commit('dhcp');
			reload_dnsmasq();
		}
		return '{}\n';
	}
	if (action != 'add' && action != 'modify')
		return err('action is required');
	let tagName = trim(data.tagName || '');
	let gw = trim(data.dhcpGateway || '');
	if (!valid_ipv4(gw))
		gw = read_dhcp_gateway(c, net.lan_ip);
	if (tagName == '') {
		tagName = 't_auto';
		write_auto_tag(c, gw, net);
	} else if (tagName == 't_auto') {
		write_auto_tag(c, gw, net);
	} else if (c.get('dhcp', tagName) == null) {
		return err('tag not found');
	}
	let hostname = trim(data.hostname || '');
	let bindIP = bool_true_default(data.bindIP, false);
	let ip = trim(data.assignedIP || '');
	if (bindIP && !valid_ipv4(ip))
		return err('invalid ip address');
	let secid = (sec != '') ? sec : ('host_' + replace(lc(mac), /:/g, ''));
	c.set('dhcp', secid, 'host');
	if (hostname != '')
		c.set('dhcp', secid, 'name', hostname);
	else
		c.delete('dhcp', secid, 'name');
	c.set('dhcp', secid, 'mac', lc(mac));
	c.set('dhcp', secid, 'tag', tagName);
	if (bindIP)
		c.set('dhcp', secid, 'ip', ip);
	else
		c.delete('dhcp', secid, 'ip');
	c.commit('dhcp');
	reload_dnsmasq();
	return '{}\n';
}

function api_list_static() {
	let c = cursor();
	load_conf(c, 'dhcp');
	let tags = tag_map(read_tags(c));
	let out = [];
	c.foreach('dhcp', 'host', (s) => {
		let mac = '';
		let macv = as_list(s.mac);
		for (let x in macv) {
			for (let m in split(trim(x), /\s+/)) {
				if (valid_mac(m)) {
					mac = norm_mac(m);
					break;
				}
			}
			if (mac != '')
				break;
		}
		if (mac == '')
			return;
		let tagName = trim(s.tag || '');
		let t = tags[tagName];
		let ip = trim(s.ip || '');
		push(out, {
			hostname: trim(s.name || ''),
			assignedIP: ip,
			assignedMac: mac,
			bindIP: (ip != ''),
			tagTitle: t ? (t.tagTitle || tagName) : tagName,
			tagName: tagName,
			dhcpGateway: t ? t.gateway : '',
			action: 'modify'
		});
	});
	return sprintf('%J\n', { result: out });
}

function api_list_devices() {
	let leases = read_leases();
	let arp = read_arp();
	let aliases = read_aliases();
	let c = cursor();
	load_conf(c, 'dhcp');
	let hosts = read_hosts(c);
	let tags = read_tags(c);
	let tmap = tag_map(tags);
	let lc = cursor();
	load_conf(lc, LIMITS_CONF);
	let limits = read_limits(lc);
	let lmap = {};
	for (let l in limits)
		lmap[l.mac] = l;
	let macs = [];
	let seen = {};
	for (let mac, l in leases) {
		seen[mac] = true;
		push(macs, mac);
	}
	for (let mac, a in arp) {
		if (!seen[mac]) {
			seen[mac] = true;
			push(macs, mac);
		}
	}
	let devices = [];
	for (let mac in macs) {
		let l = leases[mac] || {};
		let a = arp[mac] || {};
		let h = hosts[mac];
		let ip = l.ip || a.ip || '';
		let hostname = l.hostname || (h ? h.hostname : '') || aliases[mac] || '';
		let tagName = h ? h.tagName : '';
		let t = tmap[tagName];
		let sa = {
			hostname: (h ? h.hostname : ''),
			assignedIP: (h ? h.assignedIP : ''),
			assignedMac: mac,
			bindIP: (h ? h.bindIP : false),
			tagTitle: t ? (t.tagTitle || tagName) : '',
			tagName: tagName,
			dhcpGateway: t ? (t.gateway || '') : ''
		};
		let lim = lmap[mac];
		let sl = lim ? {
			uploadSpeed: lim.upload,
			downloadSpeed: lim.download,
			networkAccess: !lim.blocked,
			enabled: lim.enabled,
			comment: lim.comment,
			action: 'modify',
			timeEnabled: lim.timeEnabled,
			days: lim.days,
			slots: lim.slots
		} : {
			uploadSpeed: 100,
			downloadSpeed: 1000,
			networkAccess: true,
			enabled: false,
			comment: '',
			action: 'add',
			timeEnabled: false,
			days: [ 1, 2, 3, 4, 5, 6, 7 ],
			slots: []
		};
		push(devices, {
			mac: mac,
			ip: ip,
			hostname: hostname,
			intr: a.intr || 'br-lan',
			uploadSpeedStr: '0 B/s',
			downloadSpeedStr: '0 B/s',
			staticAssigned: sa,
			speedLimit: sl
		});
	}
	return sprintf('%J\n', { result: { devices: devices, dhcpTags: tags } });
}

function api_speed_config(body) {
	let data = parse_body(body);
	if (!data)
		return err('invalid request');
	let mac = norm_mac(data.mac || '');
	if (!valid_mac(mac))
		return err('invalid mac address');
	let c = cursor();
	if (!access('/etc/config/' + LIMITS_CONF))
		writefile('/etc/config/' + LIMITS_CONF, '');
	c.load(LIMITS_CONF);
	let sec = sec_name(mac);
	if (trim(data.action || '') == 'delete') {
		c.delete(LIMITS_CONF, sec);
		c.commit(LIMITS_CONF);
		apply_limits();
		return '{}\n';
	}
	let enabled = bool_true(data.enabled);
	let allowed = bool_true_default(data.networkAccess, true);
	let download = int(data.downloadSpeed || 0);
	let upload = int(data.uploadSpeed || 0);
	if (download < 0)
		download = 0;
	if (upload < 0)
		upload = 0;
	if (download > 1000000)
		download = 1000000;
	if (upload > 1000000)
		upload = 1000000;
	if (enabled && allowed && (download <= 0 || upload <= 0))
		return err('invalid speed limit');
	let timeEnabled = bool_true(data.timeEnabled);
	let days = [];
	let rawdays = (type(data.days) == 'array') ? data.days : [];
	for (let d in rawdays) {
		let n = int(d);
		if (n >= 1 && n <= 7) {
			let dup = false;
			for (let x in days)
				if (x == n)
					dup = true;
			if (!dup)
				push(days, n);
		}
	}
	let daysStr = '';
	for (let n = 1; n <= 7; n++) {
		let has = false;
		for (let x in days)
			if (x == n)
				has = true;
		if (has)
			daysStr = (daysStr == '') ? ('' + n) : (daysStr + ',' + n);
	}
	let slots = [];
	let rawslots = (type(data.slots) == 'array') ? data.slots : [];
	for (let rs in rawslots) {
		if (type(rs) != 'object')
			continue;
		let st = norm_hm(rs.start);
		let en = norm_hm(rs.end);
		if (st == '' || en == '')
			return err('invalid time slot (use HH:MM)');
		push(slots, st + '-' + en);
	}
	if (timeEnabled) {
		if (daysStr == '')
			return err('please select at least one day');
		if (length(slots) == 0)
			return err('please add at least one time slot');
	}
	if (length(slots) == 0)
		push(slots, '22:00-07:00');
	if (daysStr == '')
		daysStr = '1,2,3,4,5,6,7';
	let ip = trim(data.ip || '');
	if (!valid_ipv4(ip))
		ip = '';
	c.set(LIMITS_CONF, sec, 'speed');
	c.set(LIMITS_CONF, sec, 'mac', mac);
	if (ip != '')
		c.set(LIMITS_CONF, sec, 'ip', ip);
	else
		c.delete(LIMITS_CONF, sec, 'ip');
	c.set(LIMITS_CONF, sec, 'enabled', enabled ? '1' : '0');
	c.set(LIMITS_CONF, sec, 'download', '' + download);
	c.set(LIMITS_CONF, sec, 'upload', '' + upload);
	c.set(LIMITS_CONF, sec, 'blocked', allowed ? '0' : '1');
	c.set(LIMITS_CONF, sec, 'comment', trim(data.comment || ''));
	c.set(LIMITS_CONF, sec, 'time_enabled', timeEnabled ? '1' : '0');
	c.set(LIMITS_CONF, sec, 'days', daysStr);
	c.set(LIMITS_CONF, sec, 'slot', slots);
	c.commit(LIMITS_CONF);
	apply_limits();
	return '{}\n';
}

function api_list_speed() {
	let lc = cursor();
	load_conf(lc, LIMITS_CONF);
	let limits = read_limits(lc);
	let leases = read_leases();
	let arp = read_arp();
	let aliases = read_aliases();
	let c = cursor();
	load_conf(c, 'dhcp');
	let hosts = read_hosts(c);
	let out = [];
	for (let lim in limits) {
		let ip = lim.ip;
		let hostname = '';
		if (leases[lim.mac]) {
			if (leases[lim.mac].hostname != '')
				hostname = leases[lim.mac].hostname;
			if (ip == '')
				ip = leases[lim.mac].ip;
		}
		if (ip == '' && arp[lim.mac])
			ip = arp[lim.mac].ip;
		if (hostname == '' && hosts[lim.mac] && hosts[lim.mac].hostname != '')
			hostname = hosts[lim.mac].hostname;
		if (hostname == '')
			hostname = aliases[lim.mac] || '';
		push(out, {
			hostname: hostname,
			ip: ip,
			mac: lim.mac,
			enabled: lim.enabled,
			uploadSpeed: lim.upload,
			downloadSpeed: lim.download,
			networkAccess: !lim.blocked,
			comment: lim.comment,
			action: 'modify',
			timeEnabled: lim.timeEnabled,
			days: lim.days,
			slots: lim.slots
		});
	}
	return sprintf('%J\n', { result: out });
}

let ep = ARGV[0] || '';
let body = '';
try {
	body = readfile('/dev/stdin') || '';
} catch (e) {
	body = '';
}
let out;
if (ep == 'listDevices')
	out = api_list_devices();
else if (ep == 'globalConfigs')
	out = api_global_configs();
else if (ep == 'dhcpGatewayConfig')
	out = api_dhcp_gateway(body);
else if (ep == 'dhcpTagsConfig')
	out = api_dhcp_tags(body);
else if (ep == 'staticDeviceConfig')
	out = api_static_device(body);
else if (ep == 'listStaticDevices')
	out = api_list_static();
else if (ep == 'speedLimitConfig')
	out = api_speed_config(body);
else if (ep == 'listSpeedLimitedDevices')
	out = api_list_speed();
else if (ep == 'speedsForDevices')
	out = '{"result":[]}\n';
else if (ep == 'speedsForOneDevice')
	out = '{"result":{"items":[],"slots":10}}\n';
else if (ep == 'enableSpeedLimit' || ep == 'enableFloatGateway')
	out = '{}\n';
else
	out = err('unknown endpoint');
print(out);
