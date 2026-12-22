'use strict';
'require view';
'require fs';
'require ui';
'require sbelite.common as S';

var LANCTRL_CMD = '/usr/libexec/sbe-lanctrl.uc';




function normMac(v) {
	v = (v || '').trim().replace(/-/g, ':').toUpperCase();
	return /^([0-9A-F]{2}:){5}[0-9A-F]{2}$/.test(v) ? v : '';
}

function validHM(v) {
	var m = /^(\d{1,2}):([0-5]\d)$/.exec((v || '').trim());
	if (!m)
		return false;
	var h = parseInt(m[1], 10);
	return h >= 0 && h <= 23;
}

function tagLabel(t) {
	var map = {
		'default': _('默认网关'),
		'parent': _('上级路由'),
		'myself': _('本设备'),
		'bypass': _('旁路由')
	};
	return map[t] || t || '';
}

function deviceTagText(dev) {
	var sa = dev.staticAssigned || {};
	var t = sa.tagTitle || sa.tagName || '';
	return t ? (tagLabel(t) || t) : '-';
}

/* ---------------- time box (days + slots) ---------------- */


function addGridRow(grid, label, labelCls, field) {
	grid.appendChild(E('div', { 'class': 'sbe-dm-grid-label' + (labelCls ? ' ' + labelCls : '') }, label));
	grid.appendChild(E('div', { 'class': 'sbe-dm-grid-field' }, [ field ]));
}

function applyLabelColumnWidth(grid) {
	if (!grid || !grid.parentNode)
		return;
	function measure(text) {
		var probe = E('span', {
			'class': 'sbe-dm-grid-label',
			'style': 'position:absolute;left:-9999px;top:-9999px;visibility:hidden;pointer-events:none;'
		}, text);
		grid.appendChild(probe);
		var w = probe.getBoundingClientRect().width;
		grid.removeChild(probe);
		return w || 0;
	}
	var w = Math.max(measure(_('上传限速（Mbit/s）')), measure(_('下载限速（Mbit/s）')));
	if (w > 0)
		grid.style.gridTemplateColumns = w + 'px minmax(0,1fr)';
}

function addTimeGridRows(grid, cfg, redraw) {
	var daysDefs = [ [ 1, _('周一') ], [ 2, _('周二') ], [ 3, _('周三') ], [ 4, _('周四') ], [ 5, _('周五') ], [ 6, _('周六') ], [ 7, _('周日') ] ];
	if (!Array.isArray(cfg.days))
		cfg.days = [ 1, 2, 3, 4, 5, 6, 7 ];
	if (!Array.isArray(cfg.slots))
		cfg.slots = [];

	var dayChecks = daysDefs.map(function(d) {
		var cb = E('input', { 'type': 'checkbox' });
		cb.checked = cfg.days.indexOf(d[0]) >= 0;
		cb.addEventListener('change', function() {
			if (cb.checked) {
				if (cfg.days.indexOf(d[0]) < 0)
					cfg.days.push(d[0]);
			}
			else {
				cfg.days = cfg.days.filter(function(x) { return x != d[0]; });
			}
		});
		return E('label', { 'class': 'sbe-dm-check' }, [ cb, ' ', E('span', {}, d[1]) ]);
	});
	addGridRow(grid, _('星期：'), 'is-right', E('div', { 'class': 'sbe-dm-days' }, dayChecks));

	var slotWrap = E('div', {});
	cfg.slots.forEach(function(slot, idx) {
		var st = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'placeholder': 'HH:MM', 'maxlength': '5' });
		st.value = slot.start || '';
		st.addEventListener('input', function() { slot.start = st.value; });
		var en = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'placeholder': 'HH:MM', 'maxlength': '5' });
		en.value = slot.end || '';
		en.addEventListener('input', function() { slot.end = en.value; });
		var rowChildren = [ st, E('span', {}, _('至')), en,
			E('button', {
				'type': 'button',
				'class': 'btn cbi-button cbi-button-remove',
				'click': function() {
					cfg.slots.splice(idx, 1);
					redraw();
				}
			}, _('删除'))
		];
		slotWrap.appendChild(E('div', { 'class': 'sbe-dm-slot' }, rowChildren));
	});
	slotWrap.appendChild(E('div', { 'class': 'sbe-dm-slot-actions' }, [
		E('button', {
			'type': 'button',
			'class': 'btn cbi-button cbi-button-add',
			'click': function() {
				cfg.slots.push({ start: '19:00', end: '21:00' });
				redraw();
			}
		}, _('添加时段'))
	]));
	addGridRow(grid, _('限制时段：'), 'is-right', slotWrap);
	addGridRow(grid, '', '', E('div', { 'class': 'sbe-dm-tb-tip' }, _('限制时段内禁止访问外网，不影响局域网访问。')));
}

/* ---------------- speed limit modal ---------------- */

function speedConfigFromDevice(dev) {
	var sl = (dev && dev.speedLimit) || {};
	var days = (Array.isArray(sl.days) && sl.days.length) ? sl.days.slice() : [ 1, 2, 3, 4, 5, 6, 7 ];
	var slots = (sl.timeEnabled && Array.isArray(sl.slots) && sl.slots.length)
		? sl.slots.map(function(s) { return { start: s.start || '', end: s.end || '' }; })
		: [];
	var has_speed_cfg = (sl.action !== 'add') || !!sl.enabled || !!sl.timeEnabled || (sl.comment && sl.comment.length > 0);
	return {
		ip: dev.ip || sl.ip || '',
		mac: dev.mac || sl.mac || '',
		blocked: sl.networkAccess === false,
		uploadSpeed: (has_speed_cfg && sl.uploadSpeed != null && Number(sl.uploadSpeed) > 0) ? sl.uploadSpeed : '',
		downloadSpeed: (has_speed_cfg && sl.downloadSpeed != null && Number(sl.downloadSpeed) > 0) ? sl.downloadSpeed : '',
		comment: sl.comment || '',
		days: days,
		slots: slots,
		action: sl.action || 'add'
	};
}


function openSpeedModal(opts) {
	var cfg = opts.config;
	var locked = !!opts.locked;
	var title = opts.title || _('限速设置');
	var body = E('div', {});

	var errBox = E('div', { 'class': 'sbe-dm-msg is-error', 'style': 'display:none' });
	var saveBtn = E('button', { 'class': 'btn cbi-button cbi-button-positive important', 'type': 'button' }, _('保存'));
	var grid = E('div', { 'class': 'sbe-dm-form-grid' });

	var ipInput = null, macInput = null;
	if (!locked) {
		ipInput = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'placeholder': '192.168.30.100' });
		ipInput.value = cfg.ip || '';
		macInput = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'placeholder': 'AA:BB:CC:DD:EE:FF' });
		macInput.value = cfg.mac || '';
	}

	var upInput = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'placeholder': _('例如：100') });
	upInput.value = (cfg.uploadSpeed != null) ? String(cfg.uploadSpeed) : '';
	var downInput = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'placeholder': _('例如：1000') });
	downInput.value = (cfg.downloadSpeed != null) ? String(cfg.downloadSpeed) : '';
	var commentInput = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'placeholder': _('可选') });
	commentInput.value = cfg.comment || '';
	var blockedCb = E('input', { 'type': 'checkbox' });
	blockedCb.checked = !!cfg.blocked;

	function drawGrid() {
		while (grid.firstChild)
			grid.removeChild(grid.firstChild);

		if (locked) {
			addGridRow(grid, _('IP地址：'), 'is-right', E('span', {}, cfg.ip || '-'));
			addGridRow(grid, _('MAC地址：'), 'is-right', E('span', {}, cfg.mac || '-'));
		}
		else {
			addGridRow(grid, _('IP地址：'), 'is-right', ipInput);
			addGridRow(grid, _('MAC地址：'), 'is-right', macInput);
		}
		addGridRow(grid, _('上传限速（Mbit/s）'), '', upInput);
		addGridRow(grid, _('下载限速（Mbit/s）'), '', downInput);
		addGridRow(grid, _('备注：'), 'is-right', commentInput);
		addGridRow(grid, _('访问控制：'), 'is-right', E('label', { 'class': 'sbe-dm-check' }, [
			blockedCb, ' ', E('span', {}, _('禁止该设备访问网络'))
		]));
		addTimeGridRows(grid, cfg, drawGrid);
		applyLabelColumnWidth(grid);
	}

	body.appendChild(S.modalTitle(title));
	body.appendChild(grid);
	body.appendChild(errBox);
	body.appendChild(E('div', { 'class': 'sbe-dm-modal-actions' }, [
		E('button', { 'class': 'btn cbi-button', 'click': ui.hideModal }, _('取消')),
		saveBtn
	]));

	drawGrid();
	S.openModal([ body ]);
	applyLabelColumnWidth(grid);

	saveBtn.addEventListener('click', function() {
		errBox.style.display = 'none';
		var ip = locked ? cfg.ip : ipInput.value.trim();
		var mac = locked ? cfg.mac : normMac(macInput.value);
		if (!locked) {
			if (!S.isIPv4(ip)) { S.showErr(errBox, _('请输入正确的IP地址')); return; }
			if (!mac) { S.showErr(errBox, _('请输入正确的MAC地址')); return; }
		}
		var blocked = !!blockedCb.checked;
		var up = parseInt(upInput.value, 10) || 0;
		var down = parseInt(downInput.value, 10) || 0;
		if (!blocked) {
			if (!(up > 0)) { S.showErr(errBox, _('请输入正确的上传速度')); return; }
			if (!(down > 0)) { S.showErr(errBox, _('请输入正确的下载速度')); return; }
		}
		var time_on = Array.isArray(cfg.slots) && cfg.slots.length > 0;
		if (time_on) {
			if (!cfg.days || cfg.days.length == 0) { S.showErr(errBox, _('请至少选择一天')); return; }
			for (var i = 0; i < cfg.slots.length; i++) {
				var s = cfg.slots[i] || {};
				if (!validHM(s.start) || !validHM(s.end)) {
					S.showErr(errBox, _('时间格式错误，请使用 HH:MM'));
					return;
				}
			}
		}
		var payload = {
			mac: mac,
			ip: ip,
			action: cfg.action || 'add',
			enabled: true,
			uploadSpeed: up,
			downloadSpeed: down,
			networkAccess: !blocked,
			comment: (commentInput.value || '').trim(),
			timeEnabled: time_on,
			days: (cfg.days || []).slice(),
			slots: (cfg.slots || []).map(function(sl) { return { start: sl.start || '', end: sl.end || '' }; })
		};
		saveBtn.disabled = true;
		S.callLan('speedLimitConfig', payload).then(function() {
			ui.hideModal();
			S.notify(_('保存成功'), 'info');
			if (opts.onSaved)
				opts.onSaved();
		}).catch(function(e) {
			saveBtn.disabled = false;
			S.showErr(errBox, _('保存失败：') + S.errorText(e));
		});
	});
}

/* ---------------- DHCP gateway modal / tag modal ---------------- */

function openTagModal(tag, isEdit, onSaved) {
	var tagName = (tag && tag.tagName) || '';
	var state = {
		tagTitle: (tag && tag.tagTitle) || '',
		tagName: tagName,
		gateway: (tag && tag.gateway) || ''
	};
	var body = E('div', {});
	var errBox = E('div', { 'class': 'sbe-dm-msg is-error', 'style': 'display:none' });
	var titleInput = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'placeholder': _('例如：客厅网关') });
	titleInput.value = state.tagTitle;
	var nameInput = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'placeholder': 't_xxx' });
	nameInput.value = state.tagName;
	if (isEdit)
		nameInput.disabled = true;
	var gwInput = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'placeholder': '192.168.30.1' });
	gwInput.value = state.gateway;
	var saveBtn = E('button', { 'class': 'btn cbi-button cbi-button-positive important', 'type': 'button' }, _('保存'));

	body.appendChild(S.modalTitle(isEdit ? _('编辑 DHCP 标签') : _('添加 DHCP 标签')));
	body.appendChild(E('div', { 'class': 'sbe-dm-form-row' }, [
		E('div', { 'class': 'sbe-dm-form-label' }, _('标签标题')),
		E('div', { 'class': 'sbe-dm-form-field' }, [ titleInput ])
	]));
	body.appendChild(E('div', { 'class': 'sbe-dm-form-row' }, [
		E('div', { 'class': 'sbe-dm-form-label' }, _('标签 ID')),
		E('div', { 'class': 'sbe-dm-form-field' }, [ nameInput ])
	]));
	body.appendChild(E('div', { 'class': 'sbe-dm-form-row' }, [
		E('div', { 'class': 'sbe-dm-form-label' }, _('网关地址')),
		E('div', { 'class': 'sbe-dm-form-field' }, [ gwInput ])
	]));
	body.appendChild(errBox);
	body.appendChild(E('div', { 'class': 'sbe-dm-modal-actions' }, [
		E('button', { 'class': 'btn cbi-button', 'click': ui.hideModal }, _('取消')),
		saveBtn
	]));
	S.openModal([ body ]);

	saveBtn.addEventListener('click', function() {
		errBox.style.display = 'none';
		var title = titleInput.value.trim();
		var name = nameInput.value.trim();
		var gw = gwInput.value.trim();
		if (!title) { S.showErr(errBox, _('请输入标签标题')); return; }
		if (!name) { S.showErr(errBox, _('请输入标签 ID')); return; }
		if (!/^[A-Za-z0-9_]+$/.test(name) || /^(lan|wan|wan6|odhcpd|dhcpd|t_auto)$/.test(name)) {
			S.showErr(errBox, _('标签 ID 仅支持字母、数字、下划线，且不能使用保留名称'));
			return;
		}
		if (!S.isIPv4(gw)) { S.showErr(errBox, _('请输入正确的网关地址')); return; }
		var payload = {
			action: isEdit ? 'modify' : 'add',
			tagTitle: title,
			tagName: name,
			dhcpOption: [ '3,' + gw, '6,' + gw ]
		};
		saveBtn.disabled = true;
		S.callLan('dhcpTagsConfig', payload).then(function() {
			ui.hideModal();
			S.notify(_('保存成功'), 'info');
			if (onSaved)
				onSaved();
		}).catch(function(e) {
			saveBtn.disabled = false;
			S.showErr(errBox, _('保存失败：') + S.errorText(e));
		});
	});
}

/* ---------------- table helpers ---------------- */

function makeTable(headers, rows, emptyText) {
	if (!rows.length)
		return E('div', { 'class': 'sbe-dm-table-wrap' }, [
			E('div', { 'class': 'sbe-dm-empty' }, emptyText || _('暂无数据'))
		]);
	var trs = rows.map(function(row) {
		return E('tr', {}, headers.map(function(h) {
			var cell = h.render ? h.render(row) : (row[h.prop] != null && row[h.prop] !== '' ? String(row[h.prop]) : '-');
			return E('td', { 'class': h.cls || '' }, cell);
		}));
	});
	return E('div', { 'class': 'sbe-dm-table-wrap' }, [
		E('table', { 'class': 'sbe-dm-table' }, [
			E('thead', {}, [
				E('tr', {}, headers.map(function(h) {
					return E('th', {}, h.label);
				}))
			]),
			E('tbody', {}, trs)
		])
	]);
}

function toolbar(opts) {
	var children = [];
	if (opts.addLabel) {
		children.push(E('button', {
			'type': 'button',
			'class': 'btn cbi-button cbi-button-apply',
			'click': opts.onAdd
		}, opts.addLabel));
	}
	var searchInput = E('input', {
		'type': 'text',
		'class': 'cbi-input-text',
		'placeholder': _('请输入名称/IP/MAC…')
	});
	searchInput.value = opts.search || '';
	var searchTimer = null;
	searchInput.addEventListener('input', function() {
		if (!opts.onSearch)
			return;
		if (searchTimer)
			clearTimeout(searchTimer);
		searchTimer = setTimeout(function() {
			searchTimer = null;
			opts.onSearch(searchInput.value);
		}, 150);
	});
	children.push(searchInput);
	children.push(E('button', {
		'type': 'button',
		'class': 'btn cbi-button',
		'click': opts.onRefresh
	}, _('刷新')));
	return E('div', { 'class': 'sbe-dm-toolbar' }, children);
}

/* ---------------- view ---------------- */

return view.extend({
	load: function() {
		S.ensureStyle('/luci-static/resources/sbelite.css', 'sbelite-style');
		/* Page is reachable: acknowledge any pending network rollback. */
		S.callHome('net-confirm').catch(function() {});
		return Promise.resolve();
	},

	render: function() {
		var self = this;
		var root = E('div', { 'class': 'sbe-dm' });
		var tabs = [ _('设备列表'), _('限速设备列表'), _('DHCP设置') ];
		var tabState = { active: 0, search: [ '', '', '' ] };
		var devicesPollTimer = null;

		function stopDevicesPoll() {
			if (devicesPollTimer) {
				clearInterval(devicesPollTimer);
				devicesPollTimer = null;
			}
		}
		var tabBar = E('ul', { 'class': 'cbi-tabmenu' });
		var content = E('div', { 'class': 'sbe-dm-content' });
		root.appendChild(E('h2', {}, _('设备管理')));
		root.appendChild(tabBar);
		root.appendChild(content);

		function renderTabs() {
			while (tabBar.firstChild)
				tabBar.removeChild(tabBar.firstChild);
			tabs.forEach(function(label, idx) {
				tabBar.appendChild(E('li', {
					'class': idx == tabState.active ? 'cbi-tab' : 'cbi-tab-disabled'
				}, [
					E('a', {
						'href': '#',
						'click': function(ev) {
							ev.preventDefault();
							if (tabState.active == idx)
								return;
							tabState.active = idx;
							renderTabs();
							loadTab();
						}
					}, label)
				]));
			});
		}

		function setContent(nodes) {
			while (content.firstChild)
				content.removeChild(content.firstChild);
			(nodes || []).forEach(function(n) {
				if (n)
					content.appendChild(n);
			});
		}

		function showLoading() {
			setContent([ E('div', { 'class': 'sbe-dm-empty' }, _('加载中...')) ]);
		}

		function showLoadError(e) {
			setContent([ E('div', { 'class': 'sbe-dm-empty' }, _('加载失败：') + S.errorText(e)) ]);
		}

		function loadTab() {
			stopDevicesPoll();
			if (tabState.active == 0)
				loadDevicesTab();
			else if (tabState.active == 1)
				loadSpeedTab();
			else
				loadDhcpTab();
		}

		/* ---- devices list ---- */

		function loadDevicesTab() {
			stopDevicesPoll();
			showLoading();
			S.callLan('listDevices').then(function(res) {
				renderDevicesTab((res && res.devices) || []);
			}).catch(showLoadError);
		}

		function renderDevicesTab(devices) {
			var box = E('div', {});
			var tableHolder = E('div', {});
			var list = devices || [];
			var speedCells = {};
			var tableKey = '';
			function deviceKey(rows) {
				return rows.map(function(d) {
					return [ d.mac || '', d.ip || '', d.hostname || '' ].join('|');
				}).join(';');
			}
			function filtered(q) {
				q = (q || '').toLowerCase();
				if (!q)
					return list;
				return list.filter(function(d) {
					return (d.hostname || '').toLowerCase().indexOf(q) >= 0 ||
						(d.ip || '').toLowerCase().indexOf(q) >= 0 ||
						(d.mac || '').toLowerCase().indexOf(q) >= 0;
				});
			}
			function speedRef(d, dir) {
				var ref = speedCells[d.mac];
				if (!ref)
					ref = speedCells[d.mac] = {};
				return ref;
			}
			function rebuild(q) {
				while (tableHolder.firstChild)
					tableHolder.removeChild(tableHolder.firstChild);
				speedCells = {};
				tableHolder.appendChild(makeTable([
					{ label: _('主机名称'), prop: 'hostname' },
					{ label: _('IP地址'), prop: 'ip' },
					{ label: _('MAC地址'), prop: 'mac' },
					{
						label: _('上传速度'),
						render: function(d) {
							var el = E('span', {}, d.uploadSpeedStr || '0 B/s');
							speedRef(d).up = el;
							return el;
						}
					},
					{
						label: _('下载速度'),
						render: function(d) {
							var el = E('span', {}, d.downloadSpeedStr || '0 B/s');
							speedRef(d).down = el;
							return el;
						}
					},
					{ label: _('标签'), render: function(d) { return deviceTagText(d); } },
					{
						label: _('操作'),
						render: function(d) {
							return E('button', {
								'type': 'button',
								'class': 'btn cbi-button cbi-button-edit',
								'click': function() {
									openSpeedModal({
										title: _('限速设置'),
										locked: true,
										config: speedConfigFromDevice(d),
										onSaved: function() { loadDevicesTab(); }
									});
								}
							}, _('限速'));
						}
					}
				], filtered(q), _('暂无设备')));
			}
			function applySpeeds(rows) {
				rows.forEach(function(d) {
					var ref = speedCells[d.mac];
					if (!ref)
						return;
					if (ref.up)
						ref.up.textContent = d.uploadSpeedStr || '0 B/s';
					if (ref.down)
						ref.down.textContent = d.downloadSpeedStr || '0 B/s';
				});
			}
			function pollDevices() {
				if (!document.body.contains(box)) {
					stopDevicesPoll();
					return;
				}
				S.callLan('listDevices').then(function(res) {
					if (!document.body.contains(box))
						return;
					var rows = (res && res.devices) || [];
					var key = deviceKey(rows);
					list = rows;
					if (key !== tableKey) {
						tableKey = key;
						rebuild(tabState.search[0]);
					}
					else {
						applySpeeds(rows);
					}
				}).catch(function() {});
			}
			box.appendChild(toolbar({
				search: tabState.search[0],
				onSearch: function(v) { tabState.search[0] = v; rebuild(v); },
				onRefresh: loadDevicesTab
			}));
			box.appendChild(tableHolder);
			tableKey = deviceKey(list);
			rebuild(tabState.search[0]);
			setContent([ box ]);
			stopDevicesPoll();
			devicesPollTimer = setInterval(pollDevices, 2000);
		}

		/* ---- speed limited list ---- */

		function loadSpeedTab() {
			showLoading();
			S.callLan('listSpeedLimitedDevices').then(function(list) {
				renderSpeedTab(Array.isArray(list) ? list : []);
			}).catch(showLoadError);
		}

		function renderSpeedTab(list) {
			var box = E('div', {});
			function filtered(q) {
				q = (q || '').toLowerCase();
				if (!q)
					return list;
				return list.filter(function(d) {
					return (d.hostname || '').toLowerCase().indexOf(q) >= 0 ||
						(d.ip || '').toLowerCase().indexOf(q) >= 0 ||
						(d.mac || '').toLowerCase().indexOf(q) >= 0;
				});
			}
			var tableHolder = E('div', {});
			function rebuild(q) {
				while (tableHolder.firstChild)
					tableHolder.removeChild(tableHolder.firstChild);
				function fmtSpeed(v) { return (v != null && v !== '' && Number(v) > 0) ? (v + ' Mbit/s') : '-'; }
				tableHolder.appendChild(makeTable([
					{ label: _('主机名称'), prop: 'hostname' },
					{ label: _('IP地址'), prop: 'ip' },
					{ label: _('MAC地址'), prop: 'mac' },
					{ label: _('限速启用'), render: function(r) { return r.enabled ? _('是') : _('否'); } },
					{ label: _('禁止网络访问'), render: function(r) { return r.networkAccess === false ? _('是') : _('否'); } },
					{ label: _('上传限速'), render: function(r) { return fmtSpeed(r.uploadSpeed); } },
					{ label: _('下载限速'), render: function(r) { return fmtSpeed(r.downloadSpeed); } },
					{ label: _('上网时间'), render: function(r) { return r.timeEnabled ? _('已设置') : _('未设置'); } },
					{ label: _('备注'), prop: 'comment', cls: 'sbe-dm-wrap-cell' },
					{
						label: _('操作'),
						render: function(r) {
							return E('button', {
								'type': 'button',
								'class': 'btn cbi-button cbi-button-remove',
								'click': function() {
									if (!confirm(_('温馨提示：删除设备的限速设置可能影响此设备的带宽，请谨慎操作！')))
										return;
									S.callLan('speedLimitConfig', {
										ip: r.ip || '',
										mac: r.mac || '',
										action: 'delete'
									}).then(function() {
										S.notify(_('删除成功'), 'info');
										loadSpeedTab();
									}).catch(function(e) {
										S.notify(_('删除失败：') + S.errorText(e), 'error');
									});
								}
							}, _('删除'));
						}
					}
				], filtered(q), _('暂无数据')));
			}
			var tb = toolbar({
				addLabel: _('添加'),
				search: tabState.search[1],
				onAdd: function() {
					openSpeedModal({
						title: _('限速设置'),
						locked: false,
						config: {
							ip: '',
							mac: '',
							blocked: false,
							uploadSpeed: '',
							downloadSpeed: '',
							comment: '',
							days: [ 1, 2, 3, 4, 5, 6, 7 ],
							slots: [],
							action: 'add'
						},
						onSaved: loadSpeedTab
					});
				},
				onSearch: function(v) { tabState.search[1] = v; rebuild(v); },
				onRefresh: loadSpeedTab
			});
			box.appendChild(tb);
			box.appendChild(tableHolder);
			rebuild(tabState.search[1]);
			setContent([ box ]);
		}

		/* ---- DHCP settings tab ---- */

		function loadDhcpTab() {
			showLoading();
			S.callLan('globalConfigs').then(function(res) {
				renderDhcpTab(res || {});
			}).catch(showLoadError);
		}

		function renderDhcpTab(res) {
			var global = res.dhcpGlobal || {};
			var tags = Array.isArray(res.dhcpTags) ? res.dhcpTags : [];
			var box = E('div', {});

			// DHCP service card
			var dhcpCb = E('input', { 'type': 'checkbox' });
			dhcpCb.checked = !!global.dhcpEnabled;
			dhcpCb.addEventListener('change', function() {
				if (!dhcpCb.checked && !confirm(_('温馨提示：关闭DHCP可能影响局域网内设备的IP分配和联网，请谨慎操作！')))
					dhcpCb.checked = true;
			});
			var sels = Array.isArray(global.gatewaySels) ? global.gatewaySels.slice() : [];
			if (global.dhcpGateway && !sels.some(function(s) { return s.gateway == global.dhcpGateway; }))
				sels.push({ gateway: global.dhcpGateway, title: '' });
			var gwSel = E('select', { 'class': 'cbi-input-select' }, sels.map(function(s) {
				var label = tagLabel(s.title) || s.title || '';
				label = label ? (label + ' (' + s.gateway + ')') : s.gateway;
				return E('option', { 'value': s.gateway }, label);
			}));
			if (global.dhcpGateway)
				gwSel.value = global.dhcpGateway;
			else if (sels.length)
				gwSel.value = sels[0].gateway;
			var gatewaySelectHost = E('div', { 'class': 'sbe-dm-form-field' }, [ gwSel ]);
			function syncGatewaySelect() {
				gatewaySelectHost.style.display = dhcpCb.checked ? '' : 'none';
			}
			dhcpCb.addEventListener('change', syncGatewaySelect);
			syncGatewaySelect();

			var saveDhcpBtn = E('button', { 'type': 'button', 'class': 'btn cbi-button cbi-button-apply' }, _('保存'));
			var dhcpErr = E('div', { 'class': 'sbe-dm-msg is-error', 'style': 'display:none' });
			saveDhcpBtn.addEventListener('click', function() {
				dhcpErr.style.display = 'none';
				if (dhcpCb.checked && !S.isIPv4(gwSel.value)) {
					S.showErr(dhcpErr, _('请选择网关地址'));
					return;
				}
				saveDhcpBtn.disabled = true;
				S.callLan('dhcpGatewayConfig', {
					dhcpEnabled: !!dhcpCb.checked,
					dhcpGateway: gwSel.value || (global.dhcpGateway || '')
				}).then(function() {
					S.notify(_('保存成功'), 'info');
					loadDhcpTab();
				}).catch(function(e) {
					saveDhcpBtn.disabled = false;
					S.showErr(dhcpErr, _('保存失败：') + S.errorText(e));
				});
			});

			box.appendChild(E('div', { 'class': 'sbe-dm-card' }, [
				E('div', { 'class': 'sbe-dm-card-head' }, [
					E('h2', { 'class': 'sbe-dm-card-title' }, _('DHCP 服务'))
				]),
				E('div', { 'class': 'sbe-dm-form-row' }, [
					E('div', { 'class': 'sbe-dm-form-label' }, _('DHCP 服务：')),
					E('div', { 'class': 'sbe-dm-form-field' }, [
						E('label', { 'class': 'sbe-dm-check' }, [ dhcpCb, ' ', E('span', {}, _('启用 DHCP 服务')) ])
					])
				]),
				E('div', { 'class': 'sbe-dm-form-row' }, [
					E('div', { 'class': 'sbe-dm-form-label' }, _('DHCP 网关：')),
					gatewaySelectHost
				]),
				dhcpErr,
				E('div', { 'class': 'sbe-dm-form-row' }, [
					E('div', { 'class': 'sbe-dm-form-label' }, ''),
					E('div', { 'class': 'sbe-dm-form-field' }, [ saveDhcpBtn ])
				])
			]));

			// DHCP tags card
			var tagTableHost = E('div', {});
			function renderTagTable() {
				while (tagTableHost.firstChild)
					tagTableHost.removeChild(tagTableHost.firstChild);
				tagTableHost.appendChild(makeTable([
					{ label: _('标题'), prop: 'tagTitle' },
					{ label: _('ID'), prop: 'tagName' },
					{ label: _('网关'), prop: 'gateway' },
					{
						label: _('操作'),
						render: function(t) {
							var isAuto = (t.tagName == 't_auto');
							var editBtn = E('button', {
								'type': 'button',
								'class': 'btn cbi-button cbi-button-edit',
								'click': function() {
									if (isAuto)
										return;
									openTagModal(t, true, loadDhcpTab);
								}
							}, _('编辑'));
							if (isAuto)
								editBtn.disabled = true;
							var actions = [ editBtn ];
							var delBtn = E('button', {
								'type': 'button',
								'class': 'btn cbi-button cbi-button-remove',
								'click': function() {
									if (isAuto)
										return;
									if (!confirm(_('温馨提示：删除网关标签可能影响正在使用此标签的设备，请谨慎操作！')))
										return;
									S.callLan('dhcpTagsConfig', {
										action: 'delete',
										tagTitle: t.tagTitle || '',
										tagName: t.tagName || '',
										dhcpOption: t.dhcpOption || []
									}).then(function() {
										S.notify(_('删除成功'), 'info');
										loadDhcpTab();
									}).catch(function(e) {
										S.notify(_('删除失败：') + S.errorText(e), 'error');
									});
								}
							}, _('删除'));
							if (isAuto)
								delBtn.disabled = true;
							actions.push(delBtn);
							return E('div', { 'class': 'sbe-dm-actions' }, actions);
						}
					}
				], tags, _('暂无标签')));
			}
			renderTagTable();

			box.appendChild(E('div', { 'class': 'sbe-dm-card' }, [
				E('div', { 'class': 'sbe-dm-card-head' }, [
					E('h2', { 'class': 'sbe-dm-card-title' }, _('DHCP 标签（网关标签）')),
					E('button', {
						'type': 'button',
						'class': 'btn cbi-button cbi-button-apply',
						'click': function() {
							openTagModal({ tagTitle: '', tagName: '', gateway: global.dhcpGateway || '' }, false, loadDhcpTab);
						}
					}, _('添加标签'))
				]),
				tagTableHost
			]));

			setContent([ box ]);
		}

		renderTabs();
		loadTab();
		return root;
	},

	handleSave: null,
	handleSaveApply: null,
	handleReset: null
});
