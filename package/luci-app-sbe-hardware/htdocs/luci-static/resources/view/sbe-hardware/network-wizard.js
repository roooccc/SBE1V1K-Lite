'use strict';
'require view';
'require fs';
'require sbelite.common as S';
'require ui';

var HOME_CMD = '/usr/libexec/sbe-home.uc';
var WIZARD_URL = '/cgi-bin/luci/admin/network/sbe-network-wizard';
var RELAY_URL = '/cgi-bin/luci/admin/network/sbe-wireless-relay';
var ADVANCED_URL = '/cgi-bin/luci/admin/network/network';

var CMD_GET = {
	'/guide/pppoe/': 'pppoe-get',
	'/guide/lan/': 'lan-get',
	'/guide/client-mode/': 'client-get',
	'/u/network/status/': 'wizard-status'
};

var CMD_POST = {
	'/guide/pppoe/': 'pppoe-set',
	'/guide/client-mode/': 'client-set',
	'/guide/gateway-router/': 'gateway-set'
};


function apiGet(path) {
	var cmd = CMD_GET[path] || '';
	if (!cmd)
		return Promise.reject(new Error(_('未知接口：') + path));
	return S.callHomeRaw(cmd);
}

function apiPost(path, data) {
	var cmd = CMD_POST[path] || '';
	if (!cmd)
		return Promise.reject(new Error(_('未知接口：') + path));
	return S.callHomeRaw(cmd, data || {});
}

function unwrap(res) {
	if (!res)
		throw new Error(_('返回数据为空'));
	if (res.success != null && res.success != 0)
		throw new Error(res.error || String(res.success));
	return res.result || {};
}


function page(title, descr, children) {
	var nodes = [ E('h2', {}, title) ];
	if (descr)
		nodes.push(E('div', { 'class': 'cbi-map-descr' }, descr));
	(children || []).forEach(function(n) { if (n) nodes.push(n); });
	return E('div', { 'class': 'cbi-map' }, nodes);
}

function fieldRow(title, descr, input) {
	var field = [ input ];
	if (descr)
		field.push(E('div', { 'class': 'cbi-value-description' }, descr));
	return E('div', { 'class': 'cbi-value' }, [
		E('label', { 'class': 'cbi-value-title' }, title),
		E('div', { 'class': 'cbi-value-field' }, field)
	]);
}

function textInput(id, type, value, placeholder) {
	var el = E('input', {
		'id': id,
		'type': type || 'text',
		'class': 'cbi-input-text',
		'placeholder': placeholder || ''
	});
	el.value = value || '';
	return el;
}

function selectInput(id, options, value) {
	var el = E('select', { 'id': id, 'class': 'cbi-input-select' });
	options.forEach(function(o) {
		var opt = E('option', { 'value': o.value }, o.label);
		if (o.disabled)
			opt.disabled = true;
		el.appendChild(opt);
	});
	el.value = value;
	return el;
}

function checkboxRow(id, checked, label, descr) {
	var input = E('input', {
		'id': id,
		'type': 'checkbox',
		'class': 'cbi-input-checkbox'
	});
	input.checked = !!checked;
	var field = [
		E('label', { 'for': id }, [ input, ' ', label ])
	];
	if (descr)
		field.push(E('div', { 'class': 'cbi-value-description' }, descr));
	return E('div', { 'class': 'cbi-value' }, [
		E('div', { 'class': 'cbi-value-title' }, ' '),
		E('div', { 'class': 'cbi-value-field' }, field)
	]);
}

function actionRow(buttons) {
	var nodes = [];
	(buttons || []).forEach(function(b, i) {
		if (i) nodes.push(' ');
		nodes.push(b);
	});
	return E('div', { 'class': 'cbi-page-actions' }, nodes);
}

function linkButton(href, label, style) {
	return E('a', {
		'href': href,
		'class': 'cbi-button ' + (style || 'cbi-button-reset')
	}, label);
}

function button(label, style, onclick) {
	return E('button', {
		'type': 'button',
		'class': 'cbi-button ' + (style || 'cbi-button-apply'),
		'click': onclick
	}, label);
}

function showError(box, msg) {
	if (!msg) {
		box.style.display = 'none';
		box.textContent = '';
		return;
	}
	box.style.display = '';
	box.className = 'alert-message error';
	box.textContent = msg;
}

function removeFooter() {
	document.querySelectorAll('#view > .cbi-page-actions').forEach(function(el) {
		el.parentNode.removeChild(el);
	});
}

function successPage(title, descr, buttons) {
	return page(title, descr || '', [
		E('div', { 'class': 'cbi-section' }, [
			actionRow(buttons || [
				linkButton('/cgi-bin/luci/admin', _('进入控制台'), 'cbi-button-apply')
			])
		])
	]);
}


/* ---------------- selection page ---------------- */

function renderSelection() {
	function row(title, descr, href) {
		return E('tr', { 'class': 'tr' }, [
			E('td', { 'class': 'td' }, E('strong', {}, title)),
			E('td', { 'class': 'td' }, descr),
			E('td', { 'class': 'td right' },
				linkButton(href, _('配置'), 'cbi-button-apply'))
		]);
	}

	return page(_('网络向导'), _('选择一种连接方式以开始配置。'), [
		E('div', { 'class': 'cbi-section' }, [
			E('table', { 'class': 'table' }, [
				E('tr', { 'class': 'tr table-titles' }, [
					E('th', { 'class': 'th' }, _('连接方式')),
					E('th', { 'class': 'th' }, _('说明')),
					E('th', { 'class': 'th' }, '')
				]),
				row(_('宽带拨号连接'), _('使用 WAN 口连接光猫进行宽带 PPPoE 拨号'),
					WIZARD_URL + '?mode=pppoe'),
				row(_('连接现有路由器'), _('作为 DHCP 客户端或静态 IP 连接到上级路由器'),
					WIZARD_URL + '?mode=dhcp'),
				row(_('配置为旁路由'), _('旁路由 / 单臂路由模式，由主路由拨号'),
					WIZARD_URL + '?mode=gateway'),
				row(_('无线中继模式'), _('连接上游 Wi-Fi 并扩展无线覆盖（WISP 中继）'),
					RELAY_URL)
			])
		]),
		E('div', { 'class': 'cbi-map-descr' }, [
			_('没有想要的配置？请使用 '),
			E('a', { 'href': ADVANCED_URL }, _('高级模式'))
		])
	]);
}

/* ---------------- PPPoE ---------------- */

function renderPppoe(data, host) {
	var initial = {
		account: data.account || '',
		password: data.password || '',
		enableLanDhcp: !!data.enableLanDhcp
	};
	var state = {
		account: initial.account,
		password: initial.password,
		enableLanDhcp: initial.enableLanDhcp
	};
	var root = E('div');

	function renderForm() {
		while (root.firstChild)
			root.removeChild(root.firstChild);

		var errBox = E('div', { 'style': 'display:none;margin:0.5em 0;' });
		var account = textInput('wiz-pppoe-account', 'text', state.account, _('宽带账号'));
		account.addEventListener('input', function() { state.account = account.value; });
		var password = textInput('wiz-pppoe-password', 'password', state.password, _('宽带密码'));
		password.addEventListener('input', function() { state.password = password.value; });

		var rows = [
			fieldRow(_('宽带账号'), _('由宽带运营商提供的拨号账号'), account),
			fieldRow(_('密码'), _('由宽带运营商提供的拨号密码'), password)
		];

		if (data.showLan) {
			var lanCb = checkboxRow('wiz-pppoe-lan', state.enableLanDhcp,
				_('启用 LAN 口 DHCP 服务（用于从旁路由模式恢复成默认状态）'), '');
			lanCb.querySelector('input').addEventListener('change', function(ev) {
				state.enableLanDhcp = ev.target.checked;
			});
			rows.push(lanCb);
		}
		rows.push(errBox);

		var form = E('form', { 'submit': function(ev) { ev.preventDefault(); submit(); } }, [
			E('div', { 'class': 'cbi-section' }, rows)
		]);
		root.appendChild(page(_('配置宽带账号'), _('请确保您已将路由 WAN 口连接到光猫。'), [ form ]));

		function submit() {
			showError(errBox, '');
			var accountVal = (state.account || '').trim();
			var passwordVal = (state.password || '').trim();
			if (!accountVal) { showError(errBox, _('宽带账号不能为空')); return Promise.resolve(); }
			if (!passwordVal) { showError(errBox, _('宽带密码不能为空')); return Promise.resolve(); }
			var payload = { account: accountVal, password: passwordVal };
			if (data.showLan)
				payload.enableLanDhcp = !!state.enableLanDhcp;
			return apiPost('/guide/pppoe/', payload).then(function(res) {
				if (res && res.success != null && res.success != 0)
					throw new Error(res.error || String(res.success));
				S.confirmNetSoon();
				ui.addNotification(null, E('p', {}, _('配置成功')), 'info');
				while (root.firstChild)
					root.removeChild(root.firstChild);
				removeFooter();
				root.appendChild(successPage(_('配置成功'), _('宽带拨号配置已保存。')));
			}).catch(function(e) {
				showError(errBox, _('配置失败：') + S.errorText(e));
			});
		}

		host.wizardSubmit = submit;
		host.wizardReset = function() {
			state.account = initial.account;
			state.password = initial.password;
			state.enableLanDhcp = initial.enableLanDhcp;
			renderForm();
		};
	}

	renderForm();
	return root;
}

/* ---------------- DHCP client / existing router ---------------- */

function renderDhcp(data, host) {
	var r = data.client || {};
	var showLan = !!(data.showLan);
	var state = {
		wanProto: (r.wanProto == 'static' ? 'static' : 'dhcp'),
		dnsProto: (r.dnsProto == 'manual' ? 'manual' : 'auto'),
		staticIp: r.staticIp || '',
		subnetMask: r.subnetMask || '255.255.255.0',
		gateway: r.gateway || '',
		dns1: (r.manualDnsIp && r.manualDnsIp[0]) || '',
		dns2: (r.manualDnsIp && r.manualDnsIp[1]) || '',
		enableLanDhcp: showLan ? true : false
	};
	if (state.wanProto == 'static' && state.dnsProto == 'auto' && r.wanProto == 'static')
		state.dnsProto = 'manual';
	var initial = JSON.parse(JSON.stringify(state));
	var root = E('div');

	function renderForm() {
		while (root.firstChild)
			root.removeChild(root.firstChild);

		var errBox = E('div', { 'style': 'display:none;margin:0.5em 0;' });
		var wanSel = selectInput('wiz-dhcp-wan', [
			{ value: 'dhcp', label: _('自动获取 IP 地址（DHCP）') },
			{ value: 'static', label: _('静态 IP 地址') }
		], state.wanProto);
		wanSel.addEventListener('change', function() {
			state.wanProto = wanSel.value;
			if (state.wanProto == 'static') {
				if (!state.staticIp) state.staticIp = '192.168.1.100';
				if (!state.subnetMask) state.subnetMask = '255.255.255.0';
				if (state.dnsProto == 'auto') state.dnsProto = 'manual';
			} else if (state.dnsProto == 'manual') {
				state.dnsProto = 'auto';
			}
			renderForm();
		});

		var rows = [
			fieldRow(_('WAN 接口配置方式'), _('选择本设备 WAN 口从上级路由器获取地址的方式。'), wanSel)
		];

		if (state.wanProto == 'static') {
			var ip = textInput('wiz-dhcp-ip', 'text', state.staticIp, '192.168.1.100');
			ip.addEventListener('input', function() { state.staticIp = ip.value; });
			var mask = textInput('wiz-dhcp-mask', 'text', state.subnetMask, '255.255.255.0');
			mask.addEventListener('input', function() { state.subnetMask = mask.value; });
			var gw = textInput('wiz-dhcp-gw', 'text', state.gateway, _('上级路由器 IP 地址'));
			gw.addEventListener('input', function() { state.gateway = gw.value; });
			rows.push(fieldRow(_('IP 地址'), _('静态 IP 地址'), ip));
			rows.push(fieldRow(_('子网掩码'), _('子网掩码'), mask));
			rows.push(fieldRow(_('网关地址'), _('上级路由器的 IP 地址'), gw));
		}

		var dnsSel = selectInput('wiz-dhcp-dns', [
			{ value: 'auto', label: _('自动获取（DHCP）'), disabled: state.wanProto == 'static' },
			{ value: 'manual', label: _('手工配置') }
		], state.dnsProto);
		dnsSel.addEventListener('change', function() {
			state.dnsProto = dnsSel.value;
			renderForm();
		});
		rows.push(fieldRow(_('DNS 配置方式'), _('选择自动从上级路由器获取 DNS 或手工填写 DNS 服务器。'), dnsSel));

		if (state.dnsProto == 'manual') {
			var d1 = textInput('wiz-dhcp-dns1', 'text', state.dns1, '223.5.5.5');
			d1.addEventListener('input', function() { state.dns1 = d1.value; });
			var d2 = textInput('wiz-dhcp-dns2', 'text', state.dns2, _('备用 DNS 服务器（可选）'));
			d2.addEventListener('input', function() { state.dns2 = d2.value; });
			rows.push(fieldRow(_('DNS 服务器'), _('首选 DNS 服务器'), d1));
			rows.push(fieldRow(_('备用 DNS 服务器'), _('可留空'), d2));
		}

		if (showLan) {
			var lanCb = checkboxRow('wiz-dhcp-lan', state.enableLanDhcp,
				_('启用 LAN 口 DHCP 服务（用于从旁路由模式恢复成默认状态）'), '');
			lanCb.querySelector('input').addEventListener('change', function(ev) {
				state.enableLanDhcp = ev.target.checked;
			});
			rows.push(lanCb);
		}
		rows.push(errBox);

		var form = E('form', { 'submit': function(ev) { ev.preventDefault(); submit(); } }, [
			E('div', { 'class': 'cbi-section' }, rows)
		]);
		root.appendChild(page(_('配置互联网'), _('请确保您已将本设备 WAN 口连接到上级路由器局域网（LAN）接口。'), [ form ]));

		function submit() {
			showError(errBox, '');
			var payload = {
				wanProto: state.wanProto,
				dnsProto: state.dnsProto,
				enableLanDhcp: !!state.enableLanDhcp
			};
			if (state.wanProto == 'static') {
				var sip = (state.staticIp || '').trim();
				var smask = (state.subnetMask || '').trim();
				var sgw = (state.gateway || '').trim();
				if (!S.isIPv4(sip)) { showError(errBox, _('请输入合法的 IP 地址')); return Promise.resolve(); }
				if (!S.isValidMask(smask)) { showError(errBox, _('请输入合法的子网掩码')); return Promise.resolve(); }
				if (sgw && !S.isIPv4(sgw)) { showError(errBox, _('请输入合法的网关地址')); return Promise.resolve(); }
				payload.staticIp = sip;
				payload.subnetMask = smask;
				payload.gateway = sgw;
			}
			if (state.dnsProto == 'manual') {
				var dnsList = [];
				var x1 = (state.dns1 || '').trim();
				var x2 = (state.dns2 || '').trim();
				if (!x1 || !S.isIPv4(x1)) { showError(errBox, _('请输入合法的 DNS 服务器地址')); return Promise.resolve(); }
				if (x2 && !S.isIPv4(x2)) { showError(errBox, _('请输入合法的备用 DNS 服务器地址')); return Promise.resolve(); }
				dnsList.push(x1);
				if (x2) dnsList.push(x2);
				payload.manualDnsIp = dnsList;
			}
			return apiPost('/guide/client-mode/', payload).then(function(res) {
				if (res && res.success != null && res.success != 0)
					throw new Error(res.error || String(res.success));
				S.confirmNetSoon();
				ui.addNotification(null, E('p', {}, _('配置成功')), 'info');
				while (root.firstChild)
					root.removeChild(root.firstChild);
				removeFooter();
				root.appendChild(successPage(_('配置成功'), _('路由器连接配置已保存。')));
			}).catch(function(e) {
				showError(errBox, _('配置失败：') + S.errorText(e));
			});
		}

		host.wizardSubmit = submit;
		host.wizardReset = function() {
			Object.keys(initial).forEach(function(k) { state[k] = initial[k]; });
			renderForm();
		};
	}

	renderForm();
	return root;
}

/* ---------------- Gateway / bypass router ---------------- */

function prefixToMask(mask) {
	var p = parseInt(mask, 10);
	if (isNaN(p) || String(mask).indexOf('.') >= 0)
		return mask || '255.255.255.0';
	var out = [];
	for (var i = 0; i < 4; i++) {
		var n = Math.max(0, Math.min(8, p - i * 8));
		out.push(256 - Math.pow(2, 8 - n));
	}
	return out.join('.');
}

function renderGateway(host) {
	var initial = {
		subnetMask: '255.255.255.0',
		staticDnsIp: '223.5.5.5',
		staticLanIp: '',
		gateway: '',
		enableDhcp: true,
		dhcp6c: false,
		enableNat: false
	};
	var state = {
		mode: 'intro',
		upstream: null,
		subnetMask: initial.subnetMask,
		staticDnsIp: initial.staticDnsIp,
		staticLanIp: initial.staticLanIp,
		gateway: initial.gateway,
		enableDhcp: initial.enableDhcp,
		dhcp6c: initial.dhcp6c,
		enableNat: initial.enableNat
	};
	var root = E('div');

	function clear() {
		while (root.firstChild)
			root.removeChild(root.firstChild);
	}

	function renderIntro() {
		clear();
		root.appendChild(page(_('旁路由配置前的准备工作'), _('旁路由模式，也叫单臂路由模式。您可以使用上一级路由（主路由）拨号，然后用本路由来实现一些高级功能。'), [
			E('div', { 'class': 'cbi-section' }, [
				E('p', {}, _('本向导支持自动或手动配置：')),
				E('p', {}, _('自动配置会读取当前 IPv4 上游信息并自动填写参数；手动配置则需要自行获取主路由器的 IP 地址和子网掩码。')),
				actionRow([
					button(_('自动配置...'), 'cbi-button-apply', function() { state.mode = 'auto'; renderAuto(); }),
					button(_('手动配置...'), 'cbi-button-neutral', function() {
						state.mode = 'manual';
						renderForm();
					})
				])
			])
		]));
		host.wizardSubmit = function() { return Promise.resolve(); };
		host.wizardReset = function() { renderIntro(); };
	}

	function renderAuto() {
		clear();
		var infoNode = E('div', { 'class': 'cbi-section' });
		var errBox = E('div', { 'style': 'display:none;margin:0.5em 0;' });
		var fetchBtn = button(_('当前 IPv4 上游信息（点此刷新）'), 'cbi-button-apply', function() {
			fetchBtn.disabled = true;
			showError(errBox, '');
			apiGet('/u/network/status/').then(function(res) {
				var r = unwrap(res);
				state.upstream = r;
				fillBtn.disabled = false;
				renderInfo();
				ui.addNotification(null, E('p', {}, _('已获取当前 IPv4 上游信息')), 'info');
			}).catch(function(e) {
				showError(errBox, _('获取上游信息失败：') + S.errorText(e));
			}).then(function() { fetchBtn.disabled = false; });
		});
		var fillBtn = button(_('自动填写...'), 'cbi-button-apply', function() {
			if (!state.upstream) return;
			var r = state.upstream;
			state.staticLanIp = r.ipv4addr || '';
			state.subnetMask = prefixToMask(r.ipv4mask) || '255.255.255.0';
			state.gateway = r.gateway || '';
			state.staticDnsIp = (r.dnsList && r.dnsList[0]) || '223.5.5.5';
			state.mode = 'manual';
			renderForm();
		});
		fillBtn.disabled = !state.upstream;

		function renderInfo() {
			while (infoNode.firstChild)
				infoNode.removeChild(infoNode.firstChild);
			var r = state.upstream;
			if (!r) {
				infoNode.appendChild(E('p', {}, _('请点击“当前 IPv4 上游信息”按钮获取上游参数。')));
				return;
			}
			infoNode.appendChild(E('div', { 'class': 'cbi-value' }, [
				E('div', { 'class': 'cbi-value-title' }, _('上游信息')),
				E('div', { 'class': 'cbi-value-field' }, [
					E('div', {}, _('IP 地址：') + (r.ipv4addr || '-')),
					E('div', {}, _('子网掩码：') + (r.ipv4mask != null ? prefixToMask(r.ipv4mask) : '-')),
					E('div', {}, _('网关地址：') + (r.gateway || '-')),
					E('div', {}, _('DNS 服务器：') + ((r.dnsList && r.dnsList[0]) || '-'))
				])
			]));
		}
		renderInfo();

		root.appendChild(page(_('旁路由自动配置'), _('首先确认主路由开启了 DHCP 服务，并确认本路由 WAN 口是 DHCP 客户端模式（默认即是），然后将本路由 WAN 口与主路由的 LAN 连接，以自动获取配置。'), [
			E('div', { 'class': 'cbi-section' }, [ infoNode, errBox ]),
			E('div', { 'class': 'cbi-section' }, [
				actionRow([
					fetchBtn,
					fillBtn
				])
			])
		]));
		host.wizardSubmit = function() { return Promise.resolve(); };
		host.wizardReset = function() { renderAuto(); };
	}

	function renderForm() {
		clear();
		var errBox = E('div', { 'style': 'display:none;margin:0.5em 0;' });
		var ip = textInput('wiz-gw-ip', 'text', state.staticLanIp, _('IP 地址'));
		ip.addEventListener('input', function() { state.staticLanIp = ip.value; });
		var mask = textInput('wiz-gw-mask', 'text', state.subnetMask, _('子网掩码'));
		mask.addEventListener('input', function() { state.subnetMask = mask.value; });
		var gw = textInput('wiz-gw-gateway', 'text', state.gateway, _('网关地址'));
		gw.addEventListener('input', function() { state.gateway = gw.value; });
		var dns = textInput('wiz-gw-dns', 'text', state.staticDnsIp, '223.5.5.5');
		dns.addEventListener('input', function() { state.staticDnsIp = dns.value; });

		var cbDhcp = checkboxRow('wiz-gw-dhcp', state.enableDhcp, _('提供 DHCPv4 服务（需要关闭主路由 DHCP 服务）'), '');
		cbDhcp.querySelector('input').addEventListener('change', function(ev) {
			state.enableDhcp = ev.target.checked;
		});
		var cbV6 = checkboxRow('wiz-gw-dhcp6c', state.dhcp6c, _('自动获取 IPv6（即开启 DHCPv6 客户端）'), '');
		cbV6.querySelector('input').addEventListener('change', function(ev) {
			state.dhcp6c = ev.target.checked;
		});
		var cbNat = checkboxRow('wiz-gw-nat', state.enableNat, _('开启 NAT（可修复某些无线热点不能访问外网问题）'), '');
		cbNat.querySelector('input').addEventListener('change', function(ev) {
			state.enableNat = ev.target.checked;
		});

		var rows = [
			fieldRow(_('LAN 接口配置方式'), _('旁路由模式仅支持静态 IP 地址。'),
				E('span', {}, _('旁路由模式仅支持静态 IP 地址'))),
			fieldRow(_('IP 地址'), _('本设备在局域网中的管理地址'), ip),
			fieldRow(_('子网掩码'), _('局域网子网掩码'), mask),
			fieldRow(_('网关地址'), _('主路由器的 IP 地址'), gw),
			fieldRow(_('DNS 服务器'), _('建议填写公共 DNS，例如 223.5.5.5'), dns),
			cbDhcp,
			cbV6,
			cbNat,
			errBox
		];

		var form = E('form', { 'submit': function(ev) { ev.preventDefault(); submit(); } }, [
			E('div', { 'class': 'cbi-section' }, rows)
		]);
		root.appendChild(page(_('配置旁路由网络'), _('配置旁路由的局域网参数，保存后本设备的管理地址将变为新的 IP 地址。'), [ form ]));

		function submit() {
			showError(errBox, '');
			var sip = (state.staticLanIp || '').trim();
			var smask = (state.subnetMask || '').trim();
			var sgw = (state.gateway || '').trim();
			var sdns = (state.staticDnsIp || '').trim();
			if (!S.isIPv4(sip)) { showError(errBox, _('请输入合法的 IP 地址')); return Promise.resolve(); }
			if (!S.isValidMask(smask)) { showError(errBox, _('请输入合法的子网掩码')); return Promise.resolve(); }
			if (!S.isIPv4(sgw)) { showError(errBox, _('请输入合法的网关地址')); return Promise.resolve(); }
			if (!S.isIPv4(sdns)) { showError(errBox, _('请输入合法的 DNS 服务器地址')); return Promise.resolve(); }
			var payload = {
				subnetMask: smask,
				staticDnsIp: sdns,
				staticLanIp: sip,
				gateway: sgw,
				enableDhcp: !!state.enableDhcp,
				dhcp6c: !!state.dhcp6c,
				enableNat: !!state.enableNat
			};
			return apiPost('/guide/gateway-router/', payload).then(function(res) {
				if (res && res.success != null && res.success != 0)
					throw new Error(res.error || String(res.success));
				S.confirmNetSoon();
				ui.addNotification(null, E('p', {}, _('配置成功')), 'info');
				var target = window.location.protocol + '//' + sip + (window.location.port ? ':' + window.location.port : '');
				clear();
				removeFooter();
				root.appendChild(successPage(_('配置成功'), _('现在，将本路由 WAN 口断开，将其中一个 LAN 口与主路由连接，并将当前浏览器设备连接到主路由。点击“进入控制台”将跳转到新的路由 IP。'), [
					E('a', { 'href': target, 'class': 'cbi-button cbi-button-apply' }, _('进入控制台'))
				]));
			}).catch(function(e) {
				showError(errBox, _('配置失败：') + S.errorText(e));
			});
		}

		host.wizardSubmit = submit;
		host.wizardReset = function() {
			state.subnetMask = initial.subnetMask;
			state.staticDnsIp = initial.staticDnsIp;
			state.staticLanIp = initial.staticLanIp;
			state.gateway = initial.gateway;
			state.enableDhcp = initial.enableDhcp;
			state.dhcp6c = initial.dhcp6c;
			state.enableNat = initial.enableNat;
			renderForm();
		};
	}

	renderIntro();
	return root;
}

return view.extend({
	load: function() {
		/* Page is reachable: acknowledge any pending network rollback. */
		S.callHome('net-confirm').catch(function() {});
		var params = new URLSearchParams(window.location.search || '');
		var mode = (params.get('mode') || '').toString();
		if (mode == 'pppoe') {
			return Promise.all([
				apiGet('/guide/pppoe/'),
				apiGet('/guide/lan/')
			]).then(function(res) {
				var p = unwrap(res[0]);
				var lan = {};
				try { lan = unwrap(res[1]); } catch (e) {}
				return {
					mode: mode,
					pppoe: {
						account: p.account || '',
						password: p.password || '',
						enableLanDhcp: !!p.enableLanDhcp,
						showLan: !lan.enableDhcp
					},
					error: ''
				};
			}).catch(function(e) {
				return { mode: mode, error: S.errorText(e), pppoe: { account: '', password: '', enableLanDhcp: false, showLan: false } };
			});
		}
		if (mode == 'dhcp') {
			return Promise.all([
				apiGet('/guide/client-mode/'),
				apiGet('/guide/lan/')
			]).then(function(res) {
				var c = unwrap(res[0]);
				var lan = {};
				try { lan = unwrap(res[1]); } catch (e) {}
				return {
					mode: mode,
					dhcp: {
						client: c,
						showLan: !lan.enableDhcp
					},
					error: ''
				};
			}).catch(function(e) {
				return { mode: mode, error: S.errorText(e), dhcp: { client: {}, showLan: false } };
			});
		}
		return Promise.resolve({ mode: mode, error: '' });
	},

	render: function(data) {
		this.wizardSubmit = null;
		this.wizardReset = null;
		if (data.mode == 'pppoe') {
			if (data.error) {
				this.handleSave = this.handleSaveApply = this.handleReset = null;
				return page(_('配置宽带账号'), '', [
					E('div', { 'class': 'cbi-section' }, [
						E('div', { 'class': 'alert-message error' }, _('加载配置失败：') + data.error)
					])
				]);
			}
			return renderPppoe(data.pppoe, this);
		}
		if (data.mode == 'dhcp') {
			if (data.error) {
				this.handleSave = this.handleSaveApply = this.handleReset = null;
				return page(_('配置互联网'), '', [
					E('div', { 'class': 'cbi-section' }, [
						E('div', { 'class': 'alert-message error' }, _('加载配置失败：') + data.error)
					])
				]);
			}
			return renderDhcp(data.dhcp, this);
		}
		if (data.mode == 'gateway')
			return renderGateway(this);
		this.handleSave = this.handleSaveApply = this.handleReset = null;
		return renderSelection();
	},

	handleSave: function(ev) {
		if (this.wizardSubmit)
			return Promise.resolve(this.wizardSubmit(ev));
		return Promise.resolve();
	},

	handleSaveApply: function(ev, mode) {
		return this.handleSave(ev);
	},

	handleReset: function(ev) {
		if (this.wizardReset) {
			this.wizardReset(ev);
			return Promise.resolve();
		}
		return Promise.resolve();
	}
});
