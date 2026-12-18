'use strict';
'require view';
'require fs';
'require ui';
'require sbelite.common as S';

var HOME_CMD = '/usr/libexec/sbe-home.uc';
var URL_WIZARD = '/cgi-bin/luci/admin/network/sbe-network-wizard';
var URL_DEVICES = '/cgi-bin/luci/admin/network/sbe-device-management';
var URL_STORE = '/cgi-bin/luci/admin/store/pages/store';
var URL_NETWORK = '/cgi-bin/luci/admin/network/network';

var SVG_NAV = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M21 3 10 14"/><path d="M21 3 14 21l-4-7-7-4z"/></svg>';
var SVG_TOPO = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect x="9" y="2" width="6" height="5" rx="1"/><rect x="2" y="17" width="6" height="5" rx="1"/><rect x="16" y="17" width="6" height="5" rx="1"/><path d="M12 7v5"/><path d="M5 17v-3h14v3"/></svg>';
var SVG_STORE = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M6 8h12l1 12H5z"/><path d="M9 8V6a3 3 0 0 1 6 0v2"/></svg>';
var SVG_PORT = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M7 4v7a3 3 0 0 0 3 3h4a3 3 0 0 1 3 3v3"/><path d="M4 7l3-3 3 3"/><path d="M17 14l3 3-3 3"/></svg>';
var SVG_GEAR = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.7 1.7 0 0 0 .34 1.87l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.7 1.7 0 0 0-1.87-.34 1.7 1.7 0 0 0-1.03 1.56V21a2 2 0 1 1-4 0v-.09a1.7 1.7 0 0 0-1.11-1.56 1.7 1.7 0 0 0-1.87.34l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06A1.7 1.7 0 0 0 4.6 15a1.7 1.7 0 0 0-1.56-1.03H3a2 2 0 1 1 0-4h.09A1.7 1.7 0 0 0 4.6 8.9a1.7 1.7 0 0 0-.34-1.87l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06A1.7 1.7 0 0 0 8.96 4.6 1.7 1.7 0 0 0 10 3.04V3a2 2 0 1 1 4 0v.09a1.7 1.7 0 0 0 1.03 1.56 1.7 1.7 0 0 0 1.87-.34l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06A1.7 1.7 0 0 0 19.4 8.9c.24.63.84 1.05 1.51 1.06H21a2 2 0 1 1 0 4h-.09c-.67.01-1.27.43-1.51 1.04z"/></svg>';
var SVG_ARROW = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="m9 6 6 6-6 6"/></svg>';
var SVG_LAN = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect x="9" y="2" width="6" height="5" rx="1"/><rect x="2" y="17" width="6" height="5" rx="1"/><rect x="16" y="17" width="6" height="5" rx="1"/><path d="M12 7v5"/><path d="M5 17v-3h14v3"/></svg>';
var SVG_GLOBE = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="9"/><path d="M3 12h18"/><path d="M12 3a15 15 0 0 1 0 18a15 15 0 0 1 0-18z"/></svg>';
var SVG_BOX = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="m12 3 8 4.5v9L12 21l-8-4.5v-9z"/><path d="m4 7.5 8 4.5 8-4.5"/><path d="M12 12v9"/></svg>';
var SVG_SWITCH = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M4 8h14"/><path d="m15 5 3 3-3 3"/><path d="M20 16H6"/><path d="m9 13-3 3 3 3"/></svg>';

function iconSpan(svg, cls) {
	var el = E('span', { 'class': cls || '' });
	el.innerHTML = svg;
	return el;
}


function openModal(children) {
	ui.showModal(null, children, 'sbe-home-modal');
	var dlg = document.querySelector('#modal_overlay .modal');
	if (dlg) {
		var h = dlg.querySelector('h4');
		if (h && !h.textContent.trim())
			h.style.display = 'none';
	}
	return dlg;
}

function modalTitle(text) {
	return E('h2', { 'class': 'sbe-home-modal-title' }, text);
}

function actionCard(title, subtitle, tag, href, svg) {
	return E('a', { 'class': 'btn cbi-button sbe-home-action', 'href': href }, [
		E('div', { 'class': 'sbe-home-action-main' }, [
			iconSpan(svg, 'sbe-home-action-icon'),
			E('div', { 'class': 'sbe-home-action-text' }, [
				E('h2', { 'class': 'sbe-home-action-title' }, title),
				E('div', { 'class': 'sbe-home-action-sub' }, subtitle),
				tag ? E('div', { 'class': 'sbe-home-action-tags' }, [
					E('span', { 'class': 'sbe-home-tag' }, tag)
				]) : null
			])
		]),
		iconSpan(SVG_ARROW, 'sbe-home-arrow')
	]);
}

function tile(title, svg, onclick) {
	return E('button', {
		'type': 'button',
		'class': 'btn cbi-button sbe-home-tile',
		'click': onclick
	}, [
		iconSpan(svg, 'sbe-home-tile-icon'),
		E('span', {}, title)
	]);
}

/* ---------------- ports ---------------- */

function renderPorts(container, ports) {
	while (container.firstChild)
		container.removeChild(container.firstChild);
	if (!ports || !ports.length) {
		container.appendChild(E('div', { 'class': 'sbe-home-empty' }, _('未检测到网络接口')));
		return;
	}
	ports.forEach(function(p) {
		var up = p.linkState && p.linkState != 'DOWN';
		var ifs = (p.interfaceNames && p.interfaceNames.length) ? ' (' + p.interfaceNames.join(',').toUpperCase() + ')' : '';
		var tip = (p.name || '') + (p.macAddress ? '\nMAC: ' + p.macAddress : '') +
			(p.rx_packets != null ? '\nRX: ' + p.rx_packets + '  TX: ' + p.tx_packets : '');
		container.appendChild(E('div', { 'class': 'sbe-home-port', 'title': tip }, [
			iconSpan(SVG_PORT, 'sbe-home-port-icon' + (up ? '' : ' is-down')),
			E('div', { 'class': 'sbe-home-port-info' }, [
				E('div', { 'class': 'sbe-home-port-name' }, [
					(p.name || '') + ifs,
					up ? null : E('span', { 'class': 'sbe-home-port-down-tag' }, _('已断开'))
				]),
				E('div', { 'class': 'sbe-home-port-status' }, [
					E('span', { 'class': 'sbe-home-port-state' }, up ? _('已连接') : _('未连接')),
					(up && p.linkSpeed) ? E('span', { 'class': 'sbe-home-port-speed' }, p.linkSpeed) : null
				])
			])
		]));
	});
}

/* ---------------- ipv4 helpers ---------------- */






/* ---------------- LAN modal ---------------- */

function openLanModal() {
	var body = E('div', { 'class': 'sbe-home-modal-body' }, [
		modalTitle(_('内网配置')),
		E('div', { 'class': 'sbe-home-loading' }, _('加载中...'))
	]);
	openModal([ body ]);
	S.callHome('lan-get').then(function(d) {
		renderLanForm(body, d);
	}).catch(function(e) {
		while (body.firstChild)
			body.removeChild(body.firstChild);
		body.appendChild(modalTitle(_('内网配置')));
		body.appendChild(E('div', { 'class': 'sbe-home-modal-msg is-error' }, _('加载配置失败：') + S.errorText(e)));
		body.appendChild(E('div', { 'class': 'sbe-home-modal-actions' }, [
			E('button', { 'class': 'btn cbi-button', 'click': ui.hideModal }, _('关闭'))
		]));
	});
}

function renderLanForm(body, d) {
	var state = {
		lanIp: d.lanIp || '',
		netMask: d.netMask || '255.255.255.0',
		startOffset: d.startOffset || 100,
		limit: d.limit || 150,
		canChangeDhcp: !!d.enableDhcp,
		enableDhcp: false,
		dhcpStart: d.dhcpStart || '',
		dhcpEnd: d.dhcpEnd || ''
	};
	if (!state.dhcpStart || !state.dhcpEnd) {
		var p = S.poolFromConfig(state.lanIp, state.netMask, state.startOffset, state.limit);
		if (p) {
			state.dhcpStart = p.start;
			state.dhcpEnd = p.end;
		}
	}

	while (body.firstChild)
		body.removeChild(body.firstChild);
	body.appendChild(modalTitle(_('内网配置')));

	var errBox = E('div', { 'class': 'sbe-home-modal-msg is-error', 'style': 'display:none' });
	var ipInput = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'placeholder': '192.168.30.1' });
	ipInput.value = state.lanIp;
	var maskInput = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'placeholder': '255.255.255.0' });
	maskInput.value = state.netMask;

	var dhcpToggle = null;
	var poolWrap = E('div', {}, [
		E('div', { 'class': 'sbe-row' }, [
			E('div', { 'class': 'sbe-label' }, _('IP池起始地址')),
			E('div', { 'class': 'sbe-input' }, [
				E('input', { 'type': 'text', 'class': 'cbi-input-text', 'placeholder': '192.168.30.100' })
			])
		]),
		E('div', { 'class': 'sbe-row' }, [
			E('div', { 'class': 'sbe-label' }, _('IP池结束地址')),
			E('div', { 'class': 'sbe-input' }, [
				E('input', { 'type': 'text', 'class': 'cbi-input-text', 'placeholder': '192.168.30.249' })
			])
		])
	]);
	var startInput = poolWrap.querySelectorAll('input')[0];
	var endInput = poolWrap.querySelectorAll('input')[1];
	startInput.value = state.dhcpStart;
	endInput.value = state.dhcpEnd;

	function syncPoolFromInputs() {
		state.lanIp = ipInput.value.trim();
		state.netMask = maskInput.value.trim();
		if (S.isIPv4(state.lanIp) && S.isValidMask(state.netMask)) {
			var p = S.poolFromConfig(state.lanIp, state.netMask, state.startOffset, state.limit);
			if (p) {
				startInput.value = p.start;
				endInput.value = p.end;
				state.dhcpStart = p.start;
				state.dhcpEnd = p.end;
			}
		}
		startInput.disabled = !state.enableDhcp;
		endInput.disabled = !state.enableDhcp;
	}
	ipInput.addEventListener('change', syncPoolFromInputs);
	maskInput.addEventListener('change', syncPoolFromInputs);

	var formRows = [
		E('div', { 'class': 'sbe-row' }, [
			E('div', { 'class': 'sbe-label' }, _('IPv4地址')),
			E('div', { 'class': 'sbe-input' }, [ ipInput ])
		]),
		E('div', { 'class': 'sbe-row' }, [
			E('div', { 'class': 'sbe-label' }, _('IPv4子网掩码')),
			E('div', { 'class': 'sbe-input' }, [ maskInput ])
		])
	];
	if (state.canChangeDhcp) {
		dhcpToggle = E('input', { 'type': 'checkbox' });
		dhcpToggle.checked = false;
		dhcpToggle.addEventListener('change', function() {
			state.enableDhcp = !!dhcpToggle.checked;
			if (state.enableDhcp && (!startInput.value || !endInput.value))
				syncPoolFromInputs();
			poolWrap.style.display = state.enableDhcp ? '' : 'none';
			startInput.disabled = !state.enableDhcp;
			endInput.disabled = !state.enableDhcp;
		});
		formRows.push(E('div', { 'class': 'sbe-row' }, [
			E('div', { 'class': 'sbe-label' }, ''),
			E('div', { 'class': 'sbe-input' }, [
				E('label', { 'class': 'sbe-check' }, [ dhcpToggle, ' ', _('修改DHCP服务') ])
			])
		]));
		poolWrap.style.display = 'none';
		startInput.disabled = true;
		endInput.disabled = true;
		formRows.push(poolWrap);
	}

	var saveBtn = E('button', { 'class': 'btn cbi-button cbi-button-positive important', 'type': 'button' }, _('确认'));
	saveBtn.addEventListener('click', function() {
		errBox.style.display = 'none';
		var ip = ipInput.value.trim();
		var mask = maskInput.value.trim();
		if (!S.isIPv4(ip)) { showErr(errBox, _('IPv4地址格式错误')); return; }
		if (!S.isValidMask(mask)) { showErr(errBox, _('IPv4子网掩码格式错误')); return; }
		var payload = {
			lanIp: ip,
			netMask: mask,
			enableDhcp: !!state.enableDhcp
		};
		if (state.enableDhcp) {
			var st = startInput.value.trim();
			var en = endInput.value.trim();
			if (!S.isIPv4(st) || !S.isIPv4(en))
				{ showErr(errBox, _('DHCP的IP池格式错误或超出子网范围')); return; }
			var block = 4294967296 - S.ip4ToInt(mask);
			var ipn = S.ip4ToInt(ip);
			var net = ipn - (ipn % block);
			var last = net + block - 1;
			var stn = S.ip4ToInt(st);
			var enn = S.ip4ToInt(en);
			if (stn <= net || enn >= last || stn > enn)
				{ showErr(errBox, _('DHCP的IP池格式错误或超出子网范围')); return; }
			payload.dhcpStart = st;
			payload.dhcpEnd = en;
		}
		saveBtn.disabled = true;
		S.callHome('lan-set', payload).then(function(r) {
			S.confirmNetSoon();
			renderLanSuccess(body, r);
		}).catch(function(e) {
			saveBtn.disabled = false;
			showErr(errBox, _('配置失败：') + S.errorText(e));
		});
	});

	body.appendChild(E('div', { 'class': 'sbe-home-form' }, formRows));
	body.appendChild(errBox);
	body.appendChild(E('div', { 'class': 'sbe-home-modal-actions' }, [
		E('button', { 'class': 'btn cbi-button', 'click': ui.hideModal }, _('取消')),
		saveBtn
	]));
}

function renderLanSuccess(body, r) {
	var sip = (r && r.lanIp) || '';
	var url = location.protocol + '//' + sip + (location.port ? ':' + location.port : '') + location.pathname + location.search;
	var sameHost = (sip == location.hostname);
	while (body.firstChild)
		body.removeChild(body.firstChild);
	body.appendChild(modalTitle(_('内网配置')));
	body.appendChild(E('div', { 'class': 'sbe-home-success' }, [
		E('p', {}, _('配置成功')),
		E('div', { 'class': 'sbe-home-modal-msg' }, sameHost ? _('正在应用新配置...') : _('路由器 IP 已修改，请使用新地址访问。')),
		E('div', { 'class': 'sbe-success-actions' }, [
			E('a', { 'class': 'btn cbi-button cbi-button-positive important', 'href': url }, sameHost ? _('刷新页面') : _('访问新地址'))
		])
	]));
	if (sameHost)
		setTimeout(function() { location.href = url; }, 1500);
}

/* ---------------- DNS modal ---------------- */

function openDnsModal() {
	var body = E('div', { 'class': 'sbe-home-modal-body' }, [
		modalTitle(_('DNS配置')),
		E('div', { 'class': 'sbe-home-loading' }, _('加载中...'))
	]);
	openModal([ body ]);
	S.callHome('dns-get').then(function(d) {
		renderDnsForm(body, d);
	}).catch(function(e) {
		while (body.firstChild)
			body.removeChild(body.firstChild);
		body.appendChild(modalTitle(_('DNS配置')));
		body.appendChild(E('div', { 'class': 'sbe-home-modal-msg is-error' }, _('加载配置失败：') + S.errorText(e)));
		body.appendChild(E('div', { 'class': 'sbe-home-modal-actions' }, [
			E('button', { 'class': 'btn cbi-button', 'click': ui.hideModal }, _('关闭'))
		]));
	});
}

function renderDnsForm(body, d) {
	var state = {
		interfaceName: d.interfaceName || 'wan',
		proto: d.proto || 'dhcp',
		dnsProto: (d.dnsProto == 'manual') ? 'manual' : 'auto',
		manualDnsIp: []
	};
	var list = (d.dnsList || []).slice(0, 2);
	while (list.length < 2)
		list.push('');
	state.manualDnsIp = list;

	var errBox = E('div', { 'class': 'sbe-home-modal-msg is-error', 'style': 'display:none' });
	var bodyHost = E('div', {});
	var saveBtn = E('button', { 'class': 'btn cbi-button cbi-button-positive important', 'type': 'button' }, _('确认'));

	function draw() {
		while (bodyHost.firstChild)
			bodyHost.removeChild(bodyHost.firstChild);

		var dnsSel = E('select', { 'class': 'cbi-input-select' }, [
			E('option', { 'value': 'auto', 'disabled': state.proto == 'static' ? '' : null }, _('自动获取DNS')),
			E('option', { 'value': 'manual' }, _('自定义DNS'))
		]);
		dnsSel.value = state.dnsProto;
		dnsSel.addEventListener('change', function() {
			state.dnsProto = dnsSel.value;
			draw();
		});
		bodyHost.appendChild(E('div', { 'class': 'sbe-row' }, [
			E('div', { 'class': 'sbe-label' }, _('DNS选项')),
			E('div', { 'class': 'sbe-input' }, [ dnsSel ])
		]));
		if (state.dnsProto == 'manual') {
			var d1 = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'placeholder': _('请输入DNS地址') });
			d1.value = state.manualDnsIp[0] || '';
			d1.addEventListener('input', function() { state.manualDnsIp[0] = d1.value; });
			var d2 = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'placeholder': _('备用DNS地址') });
			d2.value = state.manualDnsIp[1] || '';
			d2.addEventListener('input', function() { state.manualDnsIp[1] = d2.value; });
			bodyHost.appendChild(E('div', { 'class': 'sbe-row' }, [
				E('div', { 'class': 'sbe-label' }, _('DNS服务器地址')),
				E('div', { 'class': 'sbe-input' }, [ d1 ])
			]));
			bodyHost.appendChild(E('div', { 'class': 'sbe-row' }, [
				E('div', { 'class': 'sbe-label' }, _('备用DNS服务器地址')),
				E('div', { 'class': 'sbe-input' }, [ d2 ])
			]));
		}
	}

	while (body.firstChild)
		body.removeChild(body.firstChild);
	body.appendChild(modalTitle(_('DNS配置')));
	body.appendChild(E('div', { 'class': 'sbe-home-form' }, [ bodyHost ]));
	body.appendChild(errBox);
	body.appendChild(E('div', { 'class': 'sbe-home-modal-actions' }, [
		E('button', { 'class': 'btn cbi-button', 'click': ui.hideModal }, _('取消')),
		saveBtn
	]));
	draw();

	saveBtn.addEventListener('click', function() {
		errBox.style.display = 'none';
		var payload = {
			interfaceName: state.interfaceName,
			dnsProto: state.dnsProto,
			manualDnsIp: []
		};
		if (state.dnsProto == 'manual') {
			var a = (state.manualDnsIp[0] || '').trim();
			var b = (state.manualDnsIp[1] || '').trim();
			if (!a || !S.isIPv4(a)) { showErr(errBox, _('至少需要填写一个DNS')); return; }
			if (b && !S.isIPv4(b)) { showErr(errBox, _('DNS服务器地址格式错误')); return; }
			payload.manualDnsIp.push(a);
			if (b)
				payload.manualDnsIp.push(b);
		}
		saveBtn.disabled = true;
		S.callHome('dns-set', payload).then(function() {
			S.confirmNetSoon();
			renderSimpleSuccess(body, _('DNS配置'), _('DNS配置已保存'));
		}).catch(function(e) {
			saveBtn.disabled = false;
			showErr(errBox, _('配置失败：') + S.errorText(e));
		});
	});
}

function renderSimpleSuccess(body, title, msg) {
	while (body.firstChild)
		body.removeChild(body.firstChild);
	body.appendChild(modalTitle(title));
	body.appendChild(E('div', { 'class': 'sbe-home-success' }, [
		E('p', {}, msg)
	]));
	body.appendChild(E('div', { 'class': 'sbe-home-modal-actions' }, [
		E('button', { 'class': 'btn cbi-button cbi-button-positive important', 'click': function() { location.reload(); } }, _('完成'))
	]));
}

/* ---------------- port config modal (网口配置) ---------------- */

function openPortConfigModal() {
	var body = E('div', { 'class': 'sbe-home-modal-body' }, [
		modalTitle(_('网口配置')),
		E('div', { 'class': 'sbe-home-loading' }, _('加载中...'))
	]);
	openModal([ body ]);
	S.callHome('portcfg-get').then(function(d) {
		renderPortConfigForm(body, d);
	}).catch(function(e) {
		while (body.firstChild)
			body.removeChild(body.firstChild);
		body.appendChild(modalTitle(_('网口配置')));
		body.appendChild(E('div', { 'class': 'sbe-home-modal-msg is-error' }, _('加载配置失败：') + S.errorText(e)));
		body.appendChild(E('div', { 'class': 'sbe-home-modal-actions' }, [
			E('button', { 'class': 'btn cbi-button', 'click': ui.hideModal }, _('关闭'))
		]));
	});
}

function renderPortConfigForm(body, d) {
	d = d || {};
	var devices = d.devices || [];
	var state = {
		lan: {},
		wan: d.wanPort || '',
		hasWan: !!d.hasWan
	};
	(d.lanPorts || []).forEach(function(p) { state.lan[p] = true; });
	var lanIface = d.lanIface || 'lan';
	var wanIface = d.wanIface || 'wan';

	while (body.firstChild)
		body.removeChild(body.firstChild);
	body.appendChild(modalTitle(_('网口配置')));

	if (!devices.length) {
		body.appendChild(E('div', { 'class': 'sbe-home-modal-msg is-error' }, _('未检测到可配置的物理网口')));
		body.appendChild(E('div', { 'class': 'sbe-home-modal-actions' }, [
			E('button', { 'class': 'btn cbi-button', 'click': ui.hideModal }, _('关闭'))
		]));
		return;
	}

	var errBox = E('div', { 'class': 'sbe-home-modal-msg is-error', 'style': 'display:none' });
	var boxes = [];

	function refreshInputs() {
		boxes.forEach(function(b) {
			if (b.role == 'lan')
				b.input.checked = !!state.lan[b.dev];
			else
				b.input.checked = (state.wan == b.dev);
		});
	}
	function setLan(dev, checked) {
		if (checked) {
			state.lan[dev] = true;
			if (state.wan == dev)
				state.wan = '';
		} else {
			delete state.lan[dev];
		}
		refreshInputs();
	}
	function setWan(dev, checked) {
		if (checked) {
			state.wan = dev;
			delete state.lan[dev];
		} else if (state.wan == dev) {
			state.wan = '';
		}
		refreshInputs();
	}

	var headerCells = [
		E('th', { 'class': 'th' }, _('接口'))
	];
	devices.forEach(function(p) {
		var up = p.linkState && p.linkState != 'DOWN';
		var info = [];
		if (p.present)
			info.push(up ? _('已连接') : _('未连接'));
		if (up && p.linkSpeed)
			info.push(p.linkSpeed);
		headerCells.push(E('th', { 'class': 'th sbe-portcfg-col' }, [
			E('div', { 'class': 'sbe-portcfg-dev' }, p.name || ''),
			info.length ? E('div', { 'class': 'sbe-portcfg-state' + (up ? '' : ' is-down') }, info.join(' · ')) : null
		]));
	});

	var table = E('table', { 'class': 'table sbe-portcfg-table' }, [
		E('tr', { 'class': 'tr table-titles' }, headerCells)
	]);

	function addRoleRow(role, title, subtitle) {
		var cells = [
			E('td', { 'class': 'td' }, [
				E('div', { 'class': 'sbe-portcfg-role' }, title),
				E('div', { 'class': 'sbe-portcfg-sub' }, subtitle)
			])
		];
		devices.forEach(function(p) {
			var dev = p.name;
			var input = E('input', { 'type': 'checkbox' });
			input.checked = (role == 'lan') ? !!state.lan[dev] : (state.wan == dev);
			input.addEventListener('change', function(ev) {
				if (role == 'lan')
					setLan(dev, ev.target.checked);
				else
					setWan(dev, ev.target.checked);
			});
			boxes.push({ dev: dev, role: role, input: input });
			cells.push(E('td', { 'class': 'td sbe-portcfg-cell' }, [ input ]));
		});
		table.appendChild(E('tr', { 'class': 'tr' }, cells));
	}

	addRoleRow('lan', _('LAN'), lanIface + (d.lanDevice ? ' · ' + d.lanDevice : ''));
	if (state.hasWan)
		addRoleRow('wan', _('WAN'), wanIface);

	var saveBtn = E('button', { 'class': 'btn cbi-button cbi-button-positive important', 'type': 'button' }, _('保存并应用'));
	saveBtn.addEventListener('click', function() {
		showErr(errBox, '');
		var lanPorts = [];
		devices.forEach(function(p) {
			if (state.lan[p.name])
				lanPorts.push(p.name);
		});
		if (!lanPorts.length) {
			showErr(errBox, _('至少保留一个 LAN 网口'));
			return;
		}
		if (state.hasWan && !state.wan) {
			showErr(errBox, _('请选择一个 WAN 网口'));
			return;
		}
		if (state.hasWan && state.lan[state.wan]) {
			showErr(errBox, _('同一网口不能同时分配给 LAN 和 WAN'));
			return;
		}
		var payload = { lanPorts: lanPorts };
		if (state.hasWan)
			payload.wanPort = state.wan;
		saveBtn.disabled = true;
		S.callHome('portcfg-set', payload).then(function() {
			S.confirmNetSoon();
			renderSimpleSuccess(body, _('网口配置'), _('网口配置已保存并正在应用'));
		}).catch(function(e) {
			saveBtn.disabled = false;
			showErr(errBox, _('配置失败：') + S.errorText(e));
		});
	});

	body.appendChild(E('div', { 'class': 'sbe-home-modal-msg' }, _('勾选各物理网口所属的 LAN / WAN 接口；同一网口只能分配给一个接口，WAN 只能选择一个网口。保存后自动应用，90 秒内未确认将自动回滚。')));
	body.appendChild(E('div', { 'class': 'sbe-portcfg-wrap' }, [ table ]));
	body.appendChild(errBox);
	body.appendChild(E('div', { 'class': 'sbe-home-modal-actions' }, [
		E('button', { 'class': 'btn cbi-button', 'click': ui.hideModal }, _('取消')),
		saveBtn
	]));
}

/* ---------------- software source modal ---------------- */

function openSoftSourceModal() {
	var body = E('div', { 'class': 'sbe-home-modal-body' }, [
		modalTitle(_('软件源配置')),
		E('div', { 'class': 'sbe-home-loading' }, _('加载中...'))
	]);
	openModal([ body ]);
	Promise.all([
		S.callHome('softsource-list'),
		S.callHome('softsource-get').catch(function() { return { softSource: null }; })
	]).then(function(res) {
		var listRes = res[0] || {};
		var curRes = res[1] || {};
		renderSoftSourceForm(body, listRes.softSourceList || [], curRes.softSource || null);
	}).catch(function(e) {
		while (body.firstChild)
			body.removeChild(body.firstChild);
		body.appendChild(modalTitle(_('软件源配置')));
		body.appendChild(E('div', { 'class': 'sbe-home-modal-msg is-error' }, _('加载配置失败：') + S.errorText(e)));
		body.appendChild(E('div', { 'class': 'sbe-home-modal-actions' }, [
			E('button', { 'class': 'btn cbi-button', 'click': ui.hideModal }, _('关闭'))
		]));
	});
}

function renderSoftSourceForm(body, list, current) {
	var errBox = E('div', { 'class': 'sbe-home-modal-msg is-error', 'style': 'display:none' });
	var sel = E('select', { 'class': 'cbi-input-select' }, [
		E('option', { 'value': '' }, _('请选择软件源'))
	].concat(list.map(function(s) {
		return E('option', { 'value': s.identity }, s.name);
	})));
	if (current && current.identity)
		sel.value = current.identity;

	var saveBtn = E('button', { 'class': 'btn cbi-button cbi-button-positive important', 'type': 'button' }, _('确认'));
	function updateBtn() {
		saveBtn.disabled = !sel.value;
	}
	sel.addEventListener('change', updateBtn);
	updateBtn();

	while (body.firstChild)
		body.removeChild(body.firstChild);
	body.appendChild(modalTitle(_('软件源配置')));
	body.appendChild(E('div', { 'class': 'sbe-home-form' }, [
		E('div', { 'class': 'sbe-row' }, [
			E('div', { 'class': 'sbe-label' }, _('当前软件源')),
			E('div', { 'class': 'sbe-input' }, [ E('span', {}, current ? current.name : _('未知')) ])
		]),
		E('div', { 'class': 'sbe-row' }, [
			E('div', { 'class': 'sbe-label' }, _('切换软件源')),
			E('div', { 'class': 'sbe-input' }, [ sel ])
		])
	]));
	body.appendChild(errBox);
	body.appendChild(E('div', { 'class': 'sbe-home-modal-actions' }, [
		E('button', { 'class': 'btn cbi-button', 'click': ui.hideModal }, _('取消')),
		saveBtn
	]));

	saveBtn.addEventListener('click', function() {
		errBox.style.display = 'none';
		if (!sel.value) { showErr(errBox, _('请选择软件源')); return; }
		saveBtn.disabled = true;
		S.callHome('softsource-set', { softSourceIdentity: sel.value }).then(function() {
			renderSimpleSuccess(body, _('软件源配置'), _('配置成功！'));
		}).catch(function(e) {
			saveBtn.disabled = false;
			showErr(errBox, _('配置失败：') + S.errorText(e));
		});
	});
}

function showErr(box, msg) {
	box.textContent = msg || '';
	box.style.display = msg ? '' : 'none';
}


/* ---------------- view ---------------- */

return view.extend({
	load: function() {
		S.ensureStyle('/luci-static/resources/sbelite.css', 'sbelite-style');
		S.callHome('net-confirm').catch(function() {});
		return S.callHome('ports').catch(function() { return { ports: [] }; });
	},

	render: function(data) {
		var portBox = E('div', { 'class': 'sbe-home-ports' });
		renderPorts(portBox, (data && data.ports) || []);

		var timer = null;
		if (window.__sbeHomeTimer) {
			clearInterval(window.__sbeHomeTimer);
			window.__sbeHomeTimer = null;
		}
		timer = setInterval(function() {
			if (document.hidden)
				return;
			S.callHome('ports').then(function(r) {
				renderPorts(portBox, (r && r.ports) || []);
			}).catch(function() {});
		}, 10000);
		window.__sbeHomeTimer = timer;
		window.addEventListener('beforeunload', function() {
			if (window.__sbeHomeTimer)
				clearInterval(window.__sbeHomeTimer);
		});

		var actions = E('div', { 'class': 'sbe-home-actions' }, [
			actionCard(_('网络向导'), _('网络配置引导'), _('智能配置'), URL_WIZARD, SVG_NAV),
			actionCard(_('局域网设备管理'), _('管理网络中的所有设备'), '', URL_DEVICES, SVG_TOPO),
			actionCard(_('应用商店'), _('百款应用，自由选择'), '', URL_STORE, SVG_STORE)
		]);

		var netSection = E('div', { 'class': 'sbe-home-section' }, [
			E('div', { 'class': 'sbe-home-section-head' }, [
				E('div', { 'class': 'sbe-home-section-title' }, [
					iconSpan(SVG_PORT, 'sbe-home-section-icon'),
					E('h2', {}, _('网络接口状态'))
				]),
				E('a', { 'class': 'btn cbi-button sbe-home-netbtn', 'href': URL_NETWORK }, [
					iconSpan(SVG_GEAR, 'sbe-home-netbtn-icon'),
					E('span', {}, _('配置网络接口'))
				])
			]),
			portBox
		]);

		var config = E('div', { 'class': 'sbe-home-config' }, [
			tile(_('内网配置'), SVG_LAN, openLanModal),
			tile(_('网口配置'), SVG_SWITCH, openPortConfigModal),
			tile(_('DNS配置'), SVG_GLOBE, openDnsModal),
			tile(_('软件源配置'), SVG_BOX, openSoftSourceModal)
		]);

		return E('div', { 'class': 'sbe-home' }, [
			actions,
			netSection,
			config
		]);
	}
});
