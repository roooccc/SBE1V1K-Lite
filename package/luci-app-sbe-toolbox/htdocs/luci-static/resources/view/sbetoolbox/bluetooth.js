'use strict';
'require view';
'require rpc';
'require ui';
'require sbetoolbox.ui as W';

var callStatus = rpc.declare({
	object: 'sbe-toolbox',
	method: 'bt_status',
	expect: {}
});

var callSetEnabled = rpc.declare({
	object: 'sbe-toolbox',
	method: 'bt_set_enabled',
	params: ['enabled'],
	expect: {}
});

function dash(v) {
	return (v === undefined || v === null || v === '') ? '-' : String(v);
}

function statCard(label, value, hint) {
	var node = E('div', { 'class': 'sbe-stat' }, [
		E('div', { 'class': 'sbe-stat-label' }, label),
		E('div', { 'class': 'sbe-stat-val' }, value)
	]);
	if (hint)
		node.appendChild(E('div', { 'class': 'sbe-stat-hint' }, hint));
	return node;
}

function linkPill(up) {
	return W.pill(up ? _('运行中') : _('已停止'), up ? 'ok' : 'muted');
}

function renderContent(bt, handlers) {
	bt = bt || {};
	var enabled = !!bt.enabled;
	var running = !!bt.running;
	var present = !!bt.hci_present;
	var hciUp = !!bt.hci_up;
	var addr = bt.address || '-';
	var state = bt.state || (present ? 'DOWN' : _('未检测到'));
	var daemonUp = !!bt.bluetoothd;

	var tone = !enabled ? 'muted' : (running ? 'ok' : 'warn');
	var title = !enabled ? _('蓝牙已关闭')
		: (running ? _('蓝牙已开启，hci0 就绪') : _('蓝牙已开启，蓝牙栈未就绪'));
	var sub = !enabled
		? _('CPC 桥、蓝牙守护进程 bluetoothd 与 hci0 均已停止；开启后会自动恢复。')
		: (running ? _('EFR32MG21 已通过 CPC 接入 BlueZ，可进行 BLE 扫描与广播。')
			: _('蓝牙栈正在启动或适配器尚未就绪，请稍候点击刷新状态。'));

	var box = E('input', { 'type': 'checkbox' });
	box.checked = enabled;
	box.disabled = !!handlers.busy;
	box.addEventListener('change', function() {
		if (!handlers.busy)
			handlers.onToggle(box.checked);
	});

	var toggle = E('label', { 'class': 'sbe-toggle' }, [
		box,
		E('span', {}, enabled ? _('已开启') : _('已关闭'))
	]);

	var refreshBtn = E('button', {
		'class': 'btn cbi-button cbi-button-action sbe-btn-sm',
		'disabled': handlers.busy ? 'disabled' : null,
		'click': handlers.onRefresh
	}, handlers.busy ? _('处理中…') : _('刷新状态'));

	var secOverview = E('div', { 'class': 'cbi-section' }, [
		E('h2', {}, _('蓝牙状态')),
		E('div', { 'class': 'sbe-pad' }, [
			E('div', { 'class': 'sbe-banner', 'data-tone': tone }, [
				E('div', {}, [
					E('div', { 'class': 'sbe-banner-title' }, [
						E('span', { 'class': 'sbe-dot', 'data-tone': tone }),
						E('span', {}, title)
					]),
					E('div', { 'class': 'sbe-banner-sub' }, sub)
				]),
				E('div', { 'style': 'display:flex;align-items:center;gap:12px;flex-wrap:wrap;' }, [
					toggle,
					refreshBtn
				])
			]),
			E('div', { 'class': 'sbe-stats' }, [
				statCard(_('蓝牙开关'), enabled ? _('已开启') : _('已关闭'),
					enabled ? _('由「系统 → 启动项」中的 sbe-bt 管理') : _('停止 CPC 桥与蓝牙守护进程')),
				statCard(_('适配器 hci0'), present ? state : _('未检测到'),
					present ? (hciUp ? _('适配器已启动') : _('适配器未启动')) : _('等待 EFR32 协处理器与 CPC 桥就绪')),
				statCard(_('蓝牙地址'), addr,
					addr !== '-' ? _('硬件唯一地址（来自 EFR32 协处理器）') : _('尚无适配器地址')),
				statCard(_('BlueZ 守护进程'), daemonUp ? _('运行中') : _('已停止'),
					daemonUp ? _('bluetoothd 已连接系统 D-Bus') : _('关闭开关时会停止 bluetoothd'))
			])
		])
	]);

	var rows = [
		[_('无线协处理器'), 'Silicon Labs EFR32MG21（CPC 多协议 RCP）'],
		[_('传输链路'), 'ttyMSM2 460800 · cpcd 4.9.1 → cpc_hci_bridge → btattach（H4）'],
		[_('适配器'), present ? ('hci0 · ' + state) : _('未检测到 hci0')],
		[_('蓝牙地址 (BD_ADDR)'), addr],
		[_('HCI 版本'), dash(bt.hci_version)],
		[_('厂商'), dash(bt.manufacturer)],
		[_('CPC 守护进程'), linkPill(!!bt.cpcd)],
		[_('CPC-HCI 桥'), linkPill(!!bt.bridge)],
		[_('HCI 挂载 (btattach)'), linkPill(!!bt.attach)],
		[_('BlueZ 守护进程 (bluetoothd)'), linkPill(daemonUp)]
	];

	var secDetail = E('div', { 'class': 'cbi-section' }, [
		E('h2', {}, _('适配器与协议信息')),
		E('div', { 'class': 'sbe-table-wrap' }, [
			E('table', { 'class': 'table' }, rows.map(function(r) {
				return E('tr', { 'class': 'tr' }, [
					E('td', { 'class': 'td', 'style': 'width:34%;font-weight:600;' }, r[0]),
					E('td', { 'class': 'td' }, r[1])
				]);
			}))
		]),
		E('div', { 'class': 'sbe-pad' }, [
			E('div', { 'class': 'sbe-note' }, [
				_('说明：当前仅启用低功耗蓝牙（BLE），由 EFR32MG21 协处理器提供控制器，BlueZ 提供主机协议栈；经典蓝牙（音频/键鼠）不在支持范围内。'),
				' ',
				_('首次在其它主机上使用广播/扫描前，请确认 EFR32 已刷入多协议 RCP 固件（见 README / 安装说明）。')
			])
		])
	]);

	return E('div', {}, [ secOverview, secDetail ]);
}

return view.extend({
	load: function() {
		W.injectStyle();
		return callStatus();
	},

	render: function(data) {
		var container = E('div', {});
		var busy = false;

		var draw = function(bt) {
			container.innerHTML = '';
			container.appendChild(renderContent(bt, {
				busy: busy,
				onRefresh: function() {
					if (busy) return;
					return callStatus().then(function(res) {
						draw(res && res.bluetooth);
					}).catch(function(err) {
						ui.addNotification(null, E('p', {}, _('读取状态失败：') + (err && err.message ? err.message : err)), 'error');
					});
				},
				onToggle: function(enable) {
					if (busy) return;
					busy = true;
					draw(bt);
					callSetEnabled(enable).then(function(res) {
						busy = false;
						ui.addNotification(null, E('p', {}, (res && res.message) || (enable ? _('蓝牙已开启') : _('蓝牙已关闭'))), 'info');
						if (res && res.bluetooth)
							draw(res.bluetooth);
						else
							return callStatus().then(function(r) { draw(r && r.bluetooth); });
					}).catch(function(err) {
						busy = false;
						ui.addNotification(null, E('p', {}, _('操作失败：') + (err && err.message ? err.message : err)), 'error');
						draw(bt);
					});
				}
			}));
		};

		draw(data && data.bluetooth);

		return E('div', { 'class': 'cbi-map' }, [
			E('h2', {}, _('蓝牙 (BLE)')),
			E('div', { 'class': 'cbi-map-descr' }, _('管理主板内置 EFR32MG21 协处理器提供的低功耗蓝牙 (BLE)。关闭开关会停止 CPC 桥、btattach 与蓝牙守护进程，重新开启后自动恢复。')),
			container
		]);
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
