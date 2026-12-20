'use strict';
'require view';
'require rpc';
'require ui';
'require wiro.ui as W';
'require sbelite.common as S';

var callStatus = rpc.declare({
	object: 'sbe-toolbox',
	method: 'mesh_status',
	expect: {}
});

var callConfirmNet = rpc.declare({
	object: 'sbe-toolbox',
	method: 'confirm_net',
	expect: {}
});

var callApplyMesh = rpc.declare({
	object: 'sbe-toolbox',
	method: 'apply_mesh',
	params: ['role', 'mesh_id', 'mesh_key', 'channel', 'htmode', 'node_ip', 'main_gw', 'node_slot'],
	expect: {}
});

function field(label, control, help) {
	return E('div', { 'class': 'wiro-field' }, [
		E('div', { 'class': 'wiro-field-label' }, label),
		control,
		help ? E('div', { 'class': 'wiro-field-help' }, help) : ''
	]);
}

function renderMeshPage(mesh, onRefresh) {
	mesh = mesh || {};
	var cfg = mesh.config || {};
	var rt = mesh.runtime;
	var peers = mesh.peers || [];

	var roleText = mesh.role === 'main' ? _('Mesh 主路由') : (mesh.role === 'node' ? _('Mesh 子路由') : _('单机模式（未启用 Mesh）'));
	var connected = peers.some(function(p) { return p.plink === 'ESTAB'; });
	var bannerTone = mesh.role === 'standalone' ? 'muted' : (connected ? 'ok' : 'warn');
	var bannerSub;
	if (mesh.role === 'standalone') {
		bannerSub = _('当前未开启 6GHz 无线回程。如果家中有两台及以上 SBE1V1K，可在下方一键开启 Mesh 组网。');
	} else if (connected) {
		var best = peers[0];
		var sig = W.signalInfo(best.signal);
		bannerSub = _('已通过 6GHz ') + (rt ? rt.width : cfg.htmode) + _(' 稳定连接 ') + peers.length + _(' 台节点，当前信号') + sig.text + '。';
	} else {
		bannerSub = _('6GHz Mesh 已开启（名称：') + (cfg.mesh_id || '-') + _('），正在等待另一台同名称、同密码的 SBE1V1K 上线连接。');
	}

	var statusSub = mesh.role === 'standalone'
		? _('未开启 Mesh 回程')
		: (connected ? _('已连接 ') + peers.length + _(' 台节点') : _('等待节点连接'));

	var peerTable;
	if (peers.length) {
		var peerRows = [
			E('tr', { 'class': 'tr table-titles' }, [
				E('th', { 'class': 'th' }, _('已连接节点')),
				E('th', { 'class': 'th' }, _('连接状态')),
				E('th', { 'class': 'th' }, _('信号质量')),
				E('th', { 'class': 'th' }, _('实时协商速率'))
			])
		];
		peers.forEach(function(p) {
			var psig = W.signalInfo(p.signal);
			peerRows.push(E('tr', { 'class': 'tr' }, [
				E('td', { 'class': 'td' }, E('code', {}, p.mac)),
				E('td', { 'class': 'td' }, p.plink === 'ESTAB' ? W.pill(_('已连接'), 'ok') : W.pill(p.plink || _('连接中'), 'warn')),
				E('td', { 'class': 'td' }, W.pill(psig.text, psig.tone)),
				E('td', { 'class': 'td' }, [
					E('div', {}, _('发送：') + W.formatRate(p.tx_rate)),
					E('div', { 'style': 'opacity:0.76;' }, _('接收：') + W.formatRate(p.rx_rate))
				])
			]));
		});
		peerTable = E('div', { 'class': 'wiro-table-wrap' }, [
			E('table', { 'class': 'table' }, peerRows)
		]);
	} else {
		var emptyText = mesh.role === 'standalone'
			? _('当前为单机模式，未启用 6GHz Mesh 回程。')
			: _('暂无已连接的 6GHz Mesh 节点。请确认另一台路由器已选择「子路由」，并填写相同的组网名称和密码。');
		peerTable = E('div', { 'class': 'wiro-empty' }, emptyText);
	}

	var secStatus = E('div', { 'class': 'cbi-section' }, [
		E('div', { 'class': 'wiro-sec-head' }, [
			E('div', {}, [
				E('h2', {}, _('当前组网状态')),
				E('div', { 'class': 'wiro-sec-sub' }, statusSub)
			]),
			E('button', {
				'class': 'btn cbi-button cbi-button-action wiro-btn-sm',
				'click': onRefresh
			}, _('刷新状态'))
		]),
		E('div', { 'class': 'wiro-pad' }, [
			E('div', { 'class': 'wiro-banner', 'data-tone': bannerTone }, [
				E('div', {}, [
					E('div', { 'class': 'wiro-banner-title' }, [
						E('span', { 'class': 'wiro-dot', 'data-tone': bannerTone }),
						E('span', {}, _('当前身份：') + roleText)
					]),
					E('div', { 'class': 'wiro-banner-sub' }, bannerSub)
				])
			]),
			peerTable
		])
	]);

	// Interactive role selector
	var selectedRole = mesh.role || 'standalone';
	var roleDefs = [
		{ id: 'main', title: _('主路由'), tag: _('接光猫'), desc: _('连接宽带光猫拨号上网，作为全屋网络核心，向子路由分发网络。') },
		{ id: 'node', title: _('子路由'), tag: _('扩展信号'), desc: _('放在客厅、卧室或楼上，通过 6GHz 无线高速连接主路由（自动关闭 DHCP 并错开信道）。') },
		{ id: 'standalone', title: _('单机模式'), tag: _('不组网'), desc: _('只有一台路由器时选择此项，关闭 6GHz 无线回程。') }
	];

	var idInput = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'value': cfg.mesh_id || 'sbe1v1k-bh', 'placeholder': _('例如 sbe1v1k-bh') });
	var keyInput = E('input', { 'type': 'password', 'class': 'cbi-input-text', 'value': '', 'placeholder': cfg.has_key ? _('留空表示保持当前密码不变') : _('请输入至少 8 位密码') });
	var chSel = E('select', { 'class': 'cbi-input-select' }, [
		E('option', { 'value': '37', 'selected': String(cfg.channel) === '37' ? '' : null }, _('信道 37（默认推荐）')),
		E('option', { 'value': '101', 'selected': String(cfg.channel) === '101' ? '' : null }, _('信道 101')),
		E('option', { 'value': '165', 'selected': String(cfg.channel) === '165' ? '' : null }, _('信道 165'))
	]);
	var htSel = E('select', { 'class': 'cbi-input-select' }, [
		E('option', { 'value': 'EHT320', 'selected': cfg.htmode === 'EHT320' ? '' : null }, _('320 MHz 极速回程（推荐，隔一堵墙内速度最快）')),
		E('option', { 'value': 'EHT160', 'selected': cfg.htmode === 'EHT160' ? '' : null }, _('160 MHz 穿墙模式（距离较远或隔两堵墙时选）'))
	]);
	var nodeIpInput = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'value': mesh.lan_ip || '', 'placeholder': _('例如 192.168.30.2') });
	var mainGwInput = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'value': mesh.lan_gw || '', 'placeholder': _('例如 192.168.30.1') });
	var slotSel = E('select', { 'class': 'cbi-input-select' }, [
		E('option', { 'value': '1' }, _('第 1 台子路由（2.4G 信道 6 / 5G 信道 149）')),
		E('option', { 'value': '2' }, _('第 2 台子路由（2.4G 信道 11 / 5G 信道 149）'))
	]);

	var nodeExtra = E('div', { 'class': 'wiro-form-group' }, [
		E('div', { 'class': 'wiro-form-group-title' }, _('子路由网络设置')),
		field(_('主路由 IP 地址'), mainGwInput, _('填写主路由的后台地址（例如 192.168.30.1）。')),
		field(_('本机管理 IP'), nodeIpInput, _('给这台子路由分配一个不冲突的固定地址，方便以后进后台；留空则保持当前地址。')),
		field(_('子路由编号'), slotSel, _('用于自动错开主路由的 2.4G/5G 信道，避免多台路由器互相干扰。'))
	]);

	var meshFields = E('div', { 'class': 'wiro-form-grid' }, [
		field(_('组网名称 (Mesh ID)'), idInput, _('主路由和所有子路由必须填写完全相同的名称。')),
		field(_('组网密码'), keyInput, cfg.has_key ? _('当前已设置密码，留空则继续沿用原密码。') : _('至少 8 位，主路由与子路由必须一致。')),
		field(_('6GHz 回程频宽'), htSel, _('距离较近选 320 MHz 速度更快；隔墙较多选 160 MHz 更稳。')),
		field(_('6GHz 信道'), chSel, _('所有参与组网的路由器必须选择相同的 6GHz 信道。')),
		nodeExtra
	]);

	var standaloneHint = E('div', { 'class': 'wiro-note', 'style': 'margin-top:16px;' }, _('当前选择「单机模式」：无需填写组网参数。点击下方「保存并应用」将关闭 6GHz 无线回程，不会影响现有 2.4G / 5G 无线名称和密码。'));

	function syncVisibility() {
		meshFields.style.display = (selectedRole === 'standalone') ? 'none' : '';
		nodeExtra.style.display = (selectedRole === 'node') ? '' : 'none';
		standaloneHint.style.display = (selectedRole === 'standalone') ? '' : 'none';
	}

	var choiceCards = roleDefs.map(function(d) {
		var el = E('div', {
			'class': 'wiro-choice' + (d.id === selectedRole ? ' is-active' : ''),
			'click': function() {
				selectedRole = d.id;
				choiceCards.forEach(function(c, idx) {
					c.classList.toggle('is-active', roleDefs[idx].id === selectedRole);
				});
				syncVisibility();
			}
		}, [
			E('div', { 'class': 'wiro-choice-head' }, [
				E('span', {}, d.title),
				W.pill(d.tag, d.id === 'standalone' ? 'muted' : 'info')
			]),
			E('div', { 'class': 'wiro-choice-desc' }, d.desc)
		]);
		return el;
	});

	var choiceGrid = E('div', { 'class': 'wiro-choices' }, choiceCards);

	syncVisibility();

	var applyBtn = E('button', {
		'class': 'btn cbi-button cbi-button-apply',
		'click': ui.createHandlerFn(this, function() {
			if (!confirm('确认保存并应用 6GHz Mesh 设置吗？\n\n无线接口将重载，期间 Wi-Fi 会短暂中断约 5~10 秒。'))
				return;
			return callApplyMesh(
				selectedRole,
				idInput.value.trim(),
				keyInput.value,
				chSel.value,
				htSel.value,
				nodeIpInput.value.trim(),
				mainGwInput.value.trim(),
				parseInt(slotSel.value, 10) || 1
			).then(function(res) {
				if (res && res.ok) {
					S.confirmNetSoon(2500, callConfirmNet);
					ui.addNotification(null, E('p', res.message || _('Mesh 配置已应用')), 'info');
				} else {
					ui.addNotification(null, E('p', (res && res.error) || _('应用失败，请检查参数')), 'error');
				}
			});
		})
	}, _('保存并应用'));

	var secConfig = E('div', { 'class': 'cbi-section' }, [
		E('div', { 'class': 'wiro-sec-head' }, [
			E('div', {}, [
				E('h2', {}, _('组网向导')),
				E('div', { 'class': 'wiro-sec-sub' }, _('第 1 步：选择这台路由器的身份；第 2 步：填写或核对组网参数，然后保存并应用。'))
			])
		]),
		E('div', { 'class': 'wiro-pad' }, [
			choiceGrid,
			meshFields,
			standaloneHint
		]),
		E('div', { 'class': 'wiro-actions' }, [
			applyBtn,
			E('span', { 'class': 'wiro-action-hint' }, _('应用后 6GHz 无线会重载，Wi-Fi 可能短暂中断约 5~10 秒'))
		])
	]);

	var steps = [
		_('先登录连接光猫的主路由，在本页选择「主路由」，填写组网名称和密码后保存并应用。'),
		_('再登录子路由，选择「子路由」，填写与主路由完全一致的组网名称和密码，以及主路由 IP 和本机管理 IP 后保存。'),
		_('把子路由放到目标房间通电，等待约 30 秒，上方节点列表出现「已连接」即组网成功（无需再插网线）。')
	];

	var secTips = E('div', { 'class': 'cbi-section' }, [
		E('div', { 'class': 'wiro-sec-head' }, [
			E('div', {}, [
				E('h2', {}, _('新手组网 3 步说明')),
				E('div', { 'class': 'wiro-sec-sub' }, _('按顺序操作，通常 1 分钟内即可完成'))
			])
		]),
		E('div', { 'class': 'wiro-pad' }, [
			E('ol', { 'class': 'wiro-steps' }, steps.map(function(text, idx) {
				return E('li', { 'class': 'wiro-step' }, [
					E('span', { 'class': 'wiro-step-num' }, String(idx + 1)),
					E('span', {}, text)
				]);
			}))
		])
	]);

	return E('div', {}, [ secStatus, secConfig, secTips ]);
}

return view.extend({
	load: function() {
		W.injectStyle();
		callConfirmNet().catch(function() {});
		return callStatus();
	},

	render: function(data) {
		var container = E('div', {});
		var doRefresh = ui.createHandlerFn(this, function() {
			return callStatus().then(function(fresh) {
				container.innerHTML = '';
				container.appendChild(renderMeshPage(fresh && fresh.mesh, doRefresh));
			});
		});

		container.appendChild(renderMeshPage(data && data.mesh, doRefresh));

		return E('div', { 'class': 'cbi-map' }, [
			E('h2', { 'name': 'content' }, _('6GHz Mesh 组网')),
			E('div', { 'class': 'cbi-map-descr' }, _('使用独立的 6GHz 频段在多台 SBE1V1K 之间建立高速无线回程，不占用 5G 手机上网带宽。')),
			container
		]);
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
