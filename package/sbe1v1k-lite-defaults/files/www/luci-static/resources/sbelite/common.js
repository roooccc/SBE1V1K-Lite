'use strict';
'require baseclass';
'require fs';
'require ui';

var HOME_CMD = '/usr/libexec/sbe-home.uc';
var LAN_CMD = '/usr/libexec/sbe-lanctrl.uc';

function parseScriptOutput(res) {
	var out = (res && res.stdout) || '';
	var data = null;
	try {
		data = JSON.parse(out);
	} catch (e) {}
	if (!data)
		throw new Error((res && res.stderr) || out || _('返回数据为空'));
	return data;
}

function execJson(path, args) {
	return fs.exec(path, args).then(parseScriptOutput);
}

function callHomeRaw(cmd, body) {
	var args = [ cmd ];
	if (body !== undefined && body !== null)
		args.push(typeof(body) == 'string' ? body : JSON.stringify(body));
	return execJson(HOME_CMD, args);
}

function callHome(cmd, body) {
	return callHomeRaw(cmd, body).then(function(data) {
		if (data.success != null && data.success != 0)
			throw new Error(data.error || String(data.success));
		return data.result !== undefined ? data.result : data;
	});
}

function callLan(ep, body) {
	var args = [ ep ];
	if (body !== undefined && body !== null)
		args.push(JSON.stringify(body));
	return execJson(LAN_CMD, args).then(function(data) {
		if (data.error)
			throw new Error(data.error);
		return data.result !== undefined ? data.result : data;
	});
}

function errorText(e) {
	return (e && (e.message || e)) || _('未知错误');
}

function notify(msg, type) {
	ui.addNotification(null, E('p', {}, msg), type || 'info');
}

function isIPv4(v) {
	return /^(\d{1,3}\.){3}\d{1,3}$/.test(v || '') &&
		v.split('.').every(function(n) { n = parseInt(n, 10); return n >= 0 && n <= 255; });
}

function isValidMask(m) {
	if (!isIPv4(m))
		return false;
	var bits = '';
	m.split('.').forEach(function(x) {
		var n = parseInt(x, 10).toString(2);
		while (n.length < 8)
			n = '0' + n;
		bits += n;
	});
	return /^1*0*$/.test(bits) && bits !== '00000000000000000000000000000000';
}

function ip4ToInt(s) {
	var p = s.split('.');
	return ((+p[0] * 256 + +p[1]) * 256 + +p[2]) * 256 + +p[3];
}

function intToIp4(n) {
	var a = Math.floor(n / 16777216) % 256;
	var b = Math.floor(n / 65536) % 256;
	var c = Math.floor(n / 256) % 256;
	var d = n % 256;
	return [ a, b, c, d ].join('.');
}

function poolFromConfig(ip, mask, startOffset, limit) {
	if (!isIPv4(ip) || !isValidMask(mask))
		return null;
	var block = 4294967296 - ip4ToInt(mask);
	if (block < 4)
		return null;
	var ipn = ip4ToInt(ip);
	var net = ipn - (ipn % block);
	var last = net + block - 2;
	var st = net + (parseInt(startOffset, 10) || 100);
	var en = st + (parseInt(limit, 10) || 150) - 1;
	if (st <= net || st > last)
		return null;
	if (en > last)
		en = last;
	return { start: intToIp4(st), end: intToIp4(en) };
}

function poolRange(ip, mask, start, end) {
	if (!isIPv4(ip) || !isValidMask(mask) || !isIPv4(start) || !isIPv4(end))
		return null;
	var block = 4294967296 - ip4ToInt(mask);
	if (block < 4)
		return null;
	var ipn = ip4ToInt(ip);
	var net = ipn - (ipn % block);
	var last = net + block - 2;
	var stn = ip4ToInt(start);
	var enn = ip4ToInt(end);
	if (stn <= net || enn > last || stn > enn)
		return null;
	return { startOffset: stn - net, limit: enn - stn + 1 };
}

function ensureStyle(href, id) {
	id = id || 'sbe-style';
	if (document.getElementById(id))
		return;
	var link = document.createElement('link');
	link.id = id;
	link.rel = 'stylesheet';
	link.href = href;
	document.head.appendChild(link);
}

function openModal(children, cls) {
	ui.showModal(null, children, cls || 'sbe-modal');
	var dlg = document.querySelector('#modal_overlay .modal');
	if (dlg) {
		var h = dlg.querySelector('h4');
		if (h && !h.textContent.trim())
			h.style.display = 'none';
	}
	return dlg;
}

function modalTitle(text, cls) {
	return E('h2', { 'class': cls || 'sbe-modal-title' }, text);
}

function showErr(box, msg) {
	box.textContent = msg || '';
	box.style.display = msg ? '' : 'none';
}

function confirmNetSoon(delay, confirmFn) {
	function run() {
		try {
			var p = confirmFn ? confirmFn() : callHome('net-confirm');
			return (p && p.catch) ? p : Promise.resolve(p);
		} catch (e) {
			return Promise.reject(e);
		}
	}
	window.setTimeout(function() {
		run().catch(function() {
			window.setTimeout(function() {
				run().catch(function() {});
			}, 3000);
		});
	}, delay || 2500);
}

return baseclass.extend({
	callHome: callHome,
	callHomeRaw: callHomeRaw,
	callLan: callLan,
	errorText: errorText,
	notify: notify,
	isIPv4: isIPv4,
	isValidMask: isValidMask,
	ip4ToInt: ip4ToInt,
	intToIp4: intToIp4,
	poolFromConfig: poolFromConfig,
	poolRange: poolRange,
	ensureStyle: ensureStyle,
	openModal: openModal,
	modalTitle: modalTitle,
	showErr: showErr,
	confirmNetSoon: confirmNetSoon
});
