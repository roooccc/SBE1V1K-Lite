'use strict';

// SBE1V1K-Lite shared ucode software-source helpers.
import { trim } from 'sbelite_core';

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
