'use strict';
'require baseclass';
'require ui';
'require sbelite.common as S';

/* ---------------- LAN modal ---------------- */

function openLanModal() {
	var body = E('div', { 'class': 'sbe-home-modal-body' }, [
		S.modalTitle(_('内网配置')),
		E('div', { 'class': 'sbe-home-loading' }, _('加载中...'))
	]);
	S.openModal([ body ]);
	S.callHome('lan-get').then(function(d) {
		renderLanForm(body, d);
	}).catch(function(e) {
		while (body.firstChild)
			body.removeChild(body.firstChild);
		body.appendChild(S.modalTitle(_('内网配置')));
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
	body.appendChild(S.modalTitle(_('内网配置')));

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
		if (!S.isIPv4(ip)) { S.showErr(errBox, _('IPv4地址格式错误')); return; }
		if (!S.isValidMask(mask)) { S.showErr(errBox, _('IPv4子网掩码格式错误')); return; }
		var payload = {
			lanIp: ip,
			netMask: mask
		};
		if (state.enableDhcp) {
			var st = startInput.value.trim();
			var en = endInput.value.trim();
			if (!S.poolRange(ip, mask, st, en))
				{ S.showErr(errBox, _('DHCP的IP池格式错误或超出子网范围')); return; }
			payload.enableDhcp = true;
			payload.dhcpStart = st;
			payload.dhcpEnd = en;
		}
		saveBtn.disabled = true;
		S.callHome('lan-set', payload).then(function(r) {
			S.confirmNetSoon();
			renderLanSuccess(body, r);
		}).catch(function(e) {
			saveBtn.disabled = false;
			S.showErr(errBox, _('配置失败：') + S.errorText(e));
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
	body.appendChild(S.modalTitle(_('内网配置')));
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
		S.modalTitle(_('DNS配置')),
		E('div', { 'class': 'sbe-home-loading' }, _('加载中...'))
	]);
	S.openModal([ body ]);
	S.callHome('dns-get').then(function(d) {
		renderDnsForm(body, d);
	}).catch(function(e) {
		while (body.firstChild)
			body.removeChild(body.firstChild);
		body.appendChild(S.modalTitle(_('DNS配置')));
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
	body.appendChild(S.modalTitle(_('DNS配置')));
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
			if (!a || !S.isIPv4(a)) { S.showErr(errBox, _('至少需要填写一个DNS')); return; }
			if (b && !S.isIPv4(b)) { S.showErr(errBox, _('DNS服务器地址格式错误')); return; }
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
			S.showErr(errBox, _('配置失败：') + S.errorText(e));
		});
	});
}

function renderSimpleSuccess(body, title, msg) {
	while (body.firstChild)
		body.removeChild(body.firstChild);
	body.appendChild(S.modalTitle(title));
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
		S.modalTitle(_('网口配置')),
		E('div', { 'class': 'sbe-home-loading' }, _('加载中...'))
	]);
	S.openModal([ body ]);
	S.callHome('portcfg-get').then(function(d) {
		renderPortConfigForm(body, d);
	}).catch(function(e) {
		while (body.firstChild)
			body.removeChild(body.firstChild);
		body.appendChild(S.modalTitle(_('网口配置')));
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
	body.appendChild(S.modalTitle(_('网口配置')));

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
			info.length ? E('div', { 'class': 'sbe-portcfg-state' + (up ? '' : ' is-down') }, info.join(' · ')) : ''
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
		S.showErr(errBox, '');
		var lanPorts = [];
		devices.forEach(function(p) {
			if (state.lan[p.name])
				lanPorts.push(p.name);
		});
		if (!lanPorts.length) {
			S.showErr(errBox, _('至少保留一个 LAN 网口'));
			return;
		}
		if (state.hasWan && !state.wan) {
			S.showErr(errBox, _('请选择一个 WAN 网口'));
			return;
		}
		if (state.hasWan && state.lan[state.wan]) {
			S.showErr(errBox, _('同一网口不能同时分配给 LAN 和 WAN'));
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
			S.showErr(errBox, _('配置失败：') + S.errorText(e));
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
		S.modalTitle(_('软件源配置')),
		E('div', { 'class': 'sbe-home-loading' }, _('加载中...'))
	]);
	S.openModal([ body ]);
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
		body.appendChild(S.modalTitle(_('软件源配置')));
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
	body.appendChild(S.modalTitle(_('软件源配置')));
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
		if (!sel.value) { S.showErr(errBox, _('请选择软件源')); return; }
		saveBtn.disabled = true;
		S.callHome('softsource-set', { softSourceIdentity: sel.value }).then(function() {
			renderSimpleSuccess(body, _('软件源配置'), _('配置成功！'));
		}).catch(function(e) {
			saveBtn.disabled = false;
			S.showErr(errBox, _('配置失败：') + S.errorText(e));
		});
	});
}

return baseclass.extend({
	openLanModal: openLanModal,
	openDnsModal: openDnsModal,
	openPortConfigModal: openPortConfigModal,
	openSoftSourceModal: openSoftSourceModal
});
