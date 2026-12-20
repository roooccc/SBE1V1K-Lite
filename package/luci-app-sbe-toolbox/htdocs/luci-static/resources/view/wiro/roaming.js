'use strict';
'require view';
'require rpc';
'require ui';
'require wiro.ui as W';
'require sbelite.common as S';

var callStatus = rpc.declare({
	object: 'sbe-toolbox',
	method: 'roaming_status',
	expect: {}
});

var callConfirmNet = rpc.declare({
	object: 'sbe-toolbox',
	method: 'confirm_net',
	expect: {}
});

var callApplyRoaming = rpc.declare({
	object: 'sbe-toolbox',
	method: 'apply_roaming',
	params: ['ieee80211k', 'ieee80211v', 'ieee80211r', 'mobility_domain', 'rssi_threshold', 'protect_2g_iot'],
	expect: {}
});

var callSetDeviceName = rpc.declare({
	object: 'sbe-toolbox',
	method: 'set_device_name',
	params: ['mac', 'alias', 'note'],
	expect: {}
});

function openDeviceModal(c, onSaved) {
	var aliasInput = E('input', {
		'type': 'text',
		'class': 'cbi-input-text wiro-modal-input',
		'value': c.alias || '',
		'placeholder': _('例如：客厅小米摄像机、我的 iPhone（支持中文）')
	});
	var noteInput = E('input', {
		'type': 'text',
		'class': 'cbi-input-text wiro-modal-input',
		'value': c.note || '',
		'placeholder': _('可选备注，例如：一楼客厅 / 固定设备')
	});
	var sig = W.signalInfo(c.signal);

	ui.showModal(_('设备详情与改名'), [
		E('table', { 'class': 'wiro-modal-kv' }, [
			E('tr', {}, [
				E('td', {}, _('MAC 地址')),
				E('td', {}, E('code', {}, c.mac))
			]),
			E('tr', {}, [
				E('td', {}, _('品牌 / 厂商')),
				E('td', {}, c.vendor ? W.pill(c.vendor, c.is_random_mac ? 'warn' : 'info') : _('未匹配到厂商'))
			]),
			E('tr', {}, [
				E('td', {}, _('IP / 设备名')),
				E('td', {}, [c.ip || _('由主路由分配'), c.host ? (' · ' + c.host) : ''].join(''))
			]),
			E('tr', {}, [
				E('td', {}, _('连接与信号')),
				E('td', {}, [
					E('span', { 'style': 'margin-right:8px;' }, (c.band || '').replace('GHz', 'G') + ' · ' + (c.ssid || c.ifname)),
					W.pill(sig.text, sig.tone)
				])
			]),
			E('tr', {}, [
				E('td', {}, _('协商速率')),
				E('td', {}, _('下载 ') + W.formatRate(c.tx_rate) + _(' / 上传 ') + W.formatRate(c.rx_rate))
			])
		]),
		E('div', { 'class': 'wiro-modal-field' }, [
			E('label', { 'class': 'wiro-modal-label' }, _('自定义名称')),
			aliasInput,
			E('div', { 'class': 'wiro-modal-hint' }, _('支持中文，保存后在「无线漫游配置」「终端设备管理」「首页设备管理」全部同步显示；留空恢复默认名称。'))
		]),
		E('div', { 'class': 'wiro-modal-field' }, [
			E('label', { 'class': 'wiro-modal-label' }, _('设备备注')),
			noteInput
		]),
		E('div', { 'style': 'margin-top:16px;display:flex;justify-content:flex-end;gap:8px;' }, [
			E('button', {
				'class': 'btn cbi-button',
				'click': ui.hideModal
			}, _('取消')),
			E('button', {
				'class': 'btn cbi-button cbi-button-apply',
				'click': function() {
					callSetDeviceName(c.mac, aliasInput.value.trim(), noteInput.value.trim()).then(function(res) {
						ui.hideModal();
						if (res && res.ok) {
							ui.addNotification(null, E('p', res.message || _('设备名称已保存')), 'info');
							if (onSaved) onSaved();
						} else {
							ui.addNotification(null, E('p', (res && res.error) || _('保存失败')), 'error');
						}
					});
				}
			}, _('保存名称'))
		])
	]);
}

function detectPreset(cfg) {
	if (cfg.ieee80211r) return 'fast';
	if (cfg.ieee80211k || cfg.ieee80211v) return 'balanced';
	return 'off';
}

function field(label, control, help, extraClass) {
	return E('div', { 'class': 'wiro-field' + (extraClass ? ' ' + extraClass : '') }, [
		E('div', { 'class': 'wiro-field-label' }, label),
		control,
		help ? E('div', { 'class': 'wiro-field-help' }, help) : ''
	]);
}

function renderRoamingPage(roam, onRefresh) {
	roam = roam || {};
	var cfg = roam.config || {};
	var clients = roam.clients || [];

	var selectedMode = detectPreset(cfg);
	var modeDefs = [
		{ id: 'balanced', title: _('智能均衡'), tag: _('推荐'), tone: 'ok', desc: _('开启 802.11k + 802.11v 辅助引导。手机走动时切节点更积极，且几乎兼容所有手机和家电。') },
		{ id: 'fast', title: _('极速无缝切换'), tag: '802.11r', tone: 'info', desc: _('在均衡基础上开启快速漫游，视频通话或游戏走动时切换更快（全屋所有节点的「漫游分组码」必须填一样的）。') },
		{ id: 'off', title: _('关闭辅助漫游'), tag: _('默认原生'), tone: 'muted', desc: _('路由器不做额外干预，完全由手机自己决定何时切换 Wi-Fi 节点。') }
	];

	var initialMode = selectedMode;
	var savedTitle = initialMode === 'fast' ? _('极速无缝切换') : (initialMode === 'balanced' ? _('智能均衡') : _('关闭辅助漫游'));
	var savedTone = initialMode === 'fast' ? 'info' : (initialMode === 'balanced' ? 'ok' : 'muted');
	var modeBadge = W.pill(_('当前生效：') + savedTitle, savedTone);

	var mdInput = E('input', { 'type': 'text', 'class': 'cbi-input-text is-short', 'value': cfg.mobility_domain || '4f57', 'maxlength': '4' });
	var iotChk = E('input', { 'type': 'checkbox', 'checked': cfg.protect_2g_iot !== false ? '' : null });
	var rssiSel = E('select', { 'class': 'cbi-input-select' }, [
		E('option', { 'value': '0', 'selected': !cfg.rssi_threshold ? '' : null }, _('不主动踢出（推荐默认，最稳定）')),
		E('option', { 'value': '-78', 'selected': cfg.rssi_threshold === -78 ? '' : null }, _('温和引导（信号低于 -78 dBm 才拒绝新连入）')),
		E('option', { 'value': '-72', 'selected': cfg.rssi_threshold === -72 ? '' : null }, _('适中切换（信号低于 -72 dBm，适合两台以上组网）')),
		E('option', { 'value': '-68', 'selected': cfg.rssi_threshold === -68 ? '' : null }, _('积极切换（信号低于 -68 dBm，仅适合节点很近的环境）'))
	]);

	var mdRow = field(_('漫游分组码'), mdInput, _('4 位字母或数字（0-9 / a-f，默认 4f57）。开启「极速无缝切换」时，主路由和所有子路由必须填成同一个码。'));

	var iotField = E('div', { 'class': 'wiro-field is-wide' }, [
		E('div', { 'class': 'wiro-field-label' }, _('保护 2.4G 智能家居')),
		E('label', { 'class': 'wiro-check-card' }, [
			iotChk,
			E('div', {}, [
				E('div', { 'class': 'wiro-check-title' }, _('开启保护（强烈建议）')),
				E('div', { 'class': 'wiro-check-desc' }, _('不对 2.4G 频段启用 802.11r 和弱信号踢除，防止智能门锁、插座、扫地机等老设备掉线。'))
			])
		])
	]);

	var rssiField = field(_('弱信号切换灵敏度'), rssiSel, _('如果手机走到另一个房间还死抓着旧路由不放，可调成「温和」或「适中」。'));

	function syncModeUI() {
		mdRow.style.display = (selectedMode === 'fast') ? '' : 'none';
		rssiField.classList.toggle('is-wide', selectedMode !== 'fast');
	}

	var choiceCards = modeDefs.map(function(d) {
		var el = E('div', {
			'class': 'wiro-choice' + (d.id === selectedMode ? ' is-active' : ''),
			'click': function() {
				selectedMode = d.id;
				choiceCards.forEach(function(c, idx) {
					c.classList.toggle('is-active', modeDefs[idx].id === selectedMode);
				});
				syncModeUI();
			}
		}, [
			E('div', { 'class': 'wiro-choice-head' }, [
				E('span', {}, d.title),
				W.pill(d.tag, d.tone)
			]),
			E('div', { 'class': 'wiro-choice-desc' }, d.desc)
		]);
		return el;
	});

	var choiceGrid = E('div', { 'class': 'wiro-choices' }, choiceCards);

	syncModeUI();

	var saveBtn = E('button', {
		'class': 'btn cbi-button cbi-button-apply',
		'click': ui.createHandlerFn(this, function() {
			if (!confirm('确认保存无线漫游设置吗？\n\n将会平滑重载无线接口，当前 Wi-Fi 设备会短暂重连。'))
				return;
			var k = (selectedMode === 'balanced' || selectedMode === 'fast');
			var v = (selectedMode === 'balanced' || selectedMode === 'fast');
			var r = (selectedMode === 'fast');
			return callApplyRoaming(
				k, v, r,
				mdInput.value.trim() || '4f57',
				parseInt(rssiSel.value, 10) || 0,
				iotChk.checked
			).then(function(res) {
				if (res && res.ok) {
					S.confirmNetSoon(2500, callConfirmNet);
					ui.addNotification(null, E('p', res.message || _('无线漫游设置已生效')), 'info');
				} else {
					ui.addNotification(null, E('p', (res && res.error) || _('保存失败，请检查参数')), 'error');
				}
			});
		})
	}, _('保存并应用'));

	var secConfig = E('div', { 'class': 'cbi-section' }, [
		E('div', { 'class': 'wiro-sec-head' }, [
			E('div', {}, [
				E('h2', {}, _('漫游模式')),
				E('div', { 'class': 'wiro-sec-sub' }, _('选择一个适合家里的漫游模式，保存后会自动同步到本机全部 Wi-Fi。'))
			]),
			modeBadge
		]),
		E('div', { 'class': 'wiro-pad' }, [
			choiceGrid,
			E('div', { 'class': 'wiro-form-grid' }, [
				mdRow,
				rssiField,
				iotField
			])
		]),
		E('div', { 'class': 'wiro-actions' }, [
			saveBtn,
			E('span', { 'class': 'wiro-action-hint' }, _('应用后无线接口会平滑重载，当前连接的设备可能短暂重连'))
		])
	]);

	// Band counts
	var cnt2 = 0, cnt5 = 0, cnt6 = 0;
	clients.forEach(function(c) {
		if (c.band === '6GHz') cnt6++;
		else if (c.band === '5GHz') cnt5++;
		else cnt2++;
	});
	var summaryParts = [_('共 ') + clients.length + _(' 台设备')];
	if (cnt6) summaryParts.push('6G: ' + cnt6 + _(' 台'));
	if (cnt5) summaryParts.push('5G: ' + cnt5 + _(' 台'));
	if (cnt2) summaryParts.push('2.4G: ' + cnt2 + _(' 台'));

	var clientTable;
	if (clients.length) {
		var clientRows = [
			E('tr', { 'class': 'tr table-titles' }, [
				E('th', { 'class': 'th' }, _('设备名称 / 品牌')),
				E('th', { 'class': 'th' }, _('连接频段')),
				E('th', { 'class': 'th' }, _('信号质量')),
				E('th', { 'class': 'th' }, _('协商速率')),
				E('th', { 'class': 'th', 'style': 'width:96px;' }, _('操作'))
			])
		];
		clients.forEach(function(c) {
			var sig = W.signalInfo(c.signal);
			var bandTone = c.band === '6GHz' ? 'ok' : (c.band === '5GHz' ? 'info' : 'muted');
			var title = c.alias || c.host || c.vendor || c.mac;
			var subParts = [];
			if (c.ip) subParts.push(c.ip);
			subParts.push(c.mac);
			if (c.note) subParts.push(c.note);
			var showVendorBadge = c.vendor && !W.sameLabel(title, c.vendor);
			clientRows.push(E('tr', { 'class': 'tr' }, [
				E('td', { 'class': 'td' }, [
					E('div', { 'style': 'font-weight:600;display:flex;align-items:center;gap:6px;flex-wrap:wrap;' }, [
						E('span', {}, title),
						showVendorBadge ? W.pill(c.vendor, c.is_random_mac ? 'warn' : 'muted') : ''
					]),
					E('div', { 'style': 'font-size:12px;opacity:0.72;margin-top:2px;' }, subParts.join(' · '))
				]),
				E('td', { 'class': 'td' }, [
					W.pill(c.band.replace('GHz', 'G') + (c.mld ? ' · MLD' : ''), bandTone),
					E('div', { 'style': 'font-size:12px;opacity:0.75;margin-top:3px;' }, c.ssid || c.ifname)
				]),
				E('td', { 'class': 'td' }, W.pill(sig.text, sig.tone)),
				E('td', { 'class': 'td', 'style': 'font-size:12.5px;' }, [
					E('div', {}, _('下载：') + W.formatRate(c.tx_rate)),
					E('div', { 'style': 'opacity:0.76;' }, _('上传：') + W.formatRate(c.rx_rate))
				]),
				E('td', { 'class': 'td' }, [
					E('button', {
						'class': 'btn cbi-button cbi-button-action wiro-btn-sm',
						'click': function() { openDeviceModal(c, onRefresh); }
					}, _('详情 / 改名'))
				])
			]));
		});
		clientTable = E('div', { 'class': 'wiro-table-wrap' }, [
			E('table', { 'class': 'table' }, clientRows)
		]);
	} else {
		clientTable = E('div', { 'class': 'wiro-empty' }, _('当前没有无线设备连接到这台路由器。'));
	}

	var secClients = E('div', { 'class': 'cbi-section' }, [
		E('div', { 'class': 'wiro-sec-head' }, [
			E('div', {}, [
				E('h2', {}, _('已连接的无线设备')),
				E('div', { 'class': 'wiro-sec-sub' }, summaryParts.join(' · '))
			]),
			E('button', {
				'class': 'btn cbi-button cbi-button-action wiro-btn-sm',
				'click': onRefresh
			}, _('刷新列表'))
		]),
		E('div', { 'class': 'wiro-pad' }, [ clientTable ])
	]);

	return E('div', {}, [ secConfig, secClients ]);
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
				container.appendChild(renderRoamingPage(fresh && fresh.roaming, doRefresh));
			});
		});

		container.appendChild(renderRoamingPage(data && data.roaming, doRefresh));

		return E('div', { 'class': 'cbi-map' }, [
			E('h2', { 'name': 'content' }, _('无线漫游配置')),
			E('div', { 'class': 'cbi-map-descr' }, _('多台路由器组网时，帮助手机和电脑在房间走动时自动切换到信号更强的节点。')),
			container
		]);
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
