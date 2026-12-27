'use strict';
'require view';
'require rpc';
'require ui';
'require sbetoolbox.ui as W';

var callStatus = rpc.declare({ object: 'sbe-toolbox', method: 'smarthome_status', expect: {} });
var callSetEnabled = rpc.declare({ object: 'sbe-toolbox', method: 'smarthome_set_enabled', params: ['enabled'], expect: {} });
var callInitData = rpc.declare({ object: 'sbe-toolbox', method: 'smarthome_init_data', params: ['confirm'], expect: {} });
var callAction = rpc.declare({ object: 'sbe-toolbox', method: 'smarthome_action', params: ['action'], expect: {} });
var callSyncProxies = rpc.declare({ object: 'sbe-toolbox', method: 'smarthome_sync_proxies', expect: {} });
var callSyncHomekit = rpc.declare({ object: 'sbe-toolbox', method: 'smarthome_sync_homekit', expect: {} });

function statCard(label, value, hint) {
	var node = E('div', { 'class': 'sbe-stat' }, [
		E('div', { 'class': 'sbe-stat-label' }, label),
		E('div', { 'class': 'sbe-stat-val' }, value)
	]);
	if (hint) node.appendChild(E('div', { 'class': 'sbe-stat-hint' }, hint));
	return node;
}

function notify(msg, type) {
	ui.addNotification(null, E('p', {}, msg), type || 'info');
}

var FID_KEY_PREFIX = 'sbe.smarthome.upload.fid:';

function newFid() {
	if (!window.crypto || !crypto.getRandomValues)
		throw new Error('浏览器不支持安全随机数');
	var a = new Uint8Array(16);
	crypto.getRandomValues(a);
	return Array.prototype.map.call(a, function(b) {
		return ('0' + b.toString(16)).slice(-2);
	}).join('');
}

function fidKey(file) {
	return FID_KEY_PREFIX + file.name + ':' + file.size + ':' + file.lastModified;
}

function loadFid(key) {
	try {
		var v = sessionStorage.getItem(key);
		return (v && /^[0-9a-f]{32}$/.test(v)) ? v : '';
	} catch (e) {
		return '';
	}
}

function saveFid(key, fid) {
	try {
		if (fid)
			sessionStorage.setItem(key, fid);
		else
			sessionStorage.removeItem(key);
	} catch (e) {}
}

function uploadPack(file, mode, onProgress) {
	var CHUNK = 8 * 1024 * 1024;
	var key = fidKey(file);
	var fid = loadFid(key);
	if (!fid) {
		fid = newFid();
		saveFid(key, fid);
	}
	function url(params) {
		var parts = ['fid=' + encodeURIComponent(fid), 'mode=' + encodeURIComponent(mode)];
		for (var k in params) parts.push(encodeURIComponent(k) + '=' + encodeURIComponent(params[k]));
		return '/cgi-bin/sbe-smarthome-upload?' + parts.join('&');
	}
	function parse(r) {
		return r.json().catch(function() { return null; }).then(function(res) {
			if (!r.ok)
				throw new Error((res && res.error) || ('HTTP ' + r.status));
			return res;
		});
	}
	function postChunk(offset, end) {
		return fetch(url({ action: 'chunk', offset: offset }), { method: 'POST', body: file.slice(offset, end) })
			.then(function(r) {
				return r.json().catch(function() { return null; }).then(function(res) {
					if (!r.ok || !res || !res.ok) {
						if (r.status === 409)
							saveFid(key, '');
						throw new Error((res && res.error) || '上传分片失败');
					}
					return res;
				});
			});
	}
	return fetch(url({ action: 'probe' })).then(function(r) { return parse(r); }).then(function(p) {
		var offset = (p && p.offset) || 0;
		function next() {
			if (offset >= file.size)
				return fetch(url({ action: 'finish' })).then(function(r) { return parse(r); }).then(function(res) {
					if (res && res.ok)
						saveFid(key, '');
					return res;
				});
			var end = Math.min(offset + CHUNK, file.size);
			return postChunk(offset, end).then(function(res) {
				if (typeof res.offset !== 'number')
					throw new Error('上传响应缺少偏移量');
				// The server only returns resync:true for the current fid.
				offset = res.offset;
				onProgress(Math.floor(offset * 100 / file.size));
				return next();
			});
		}
		return next();
	});
}

function renderContent(sh, handlers) {
	sh = sh || {};
	var enabled = !!sh.enabled;
	var hk = sh.homekit || {};
	var tone = !enabled ? 'muted' : (sh.docker ? 'ok' : 'warn');
	var title = !enabled ? _('智能家居中枢已关闭') : _('智能家居中枢已开启');
	var sub = !enabled
		? _('默认关闭：蓝牙 hci0、Docker 与容器均不运行；需要时再开启并部署离线包。')
		: (sh.docker ? _('Docker 运行时已就绪，按需运行 Home Assistant / BLE 代理容器。') : _('Docker 尚未就绪，请检查 P42 数据盘与日志。'));
	var box = E('input', { 'type': 'checkbox' });
	box.checked = enabled;
	box.disabled = !!handlers.busy;
	box.addEventListener('change', function() { if (!handlers.busy) handlers.onToggle(box.checked); });
	var toggle = E('label', { 'class': 'sbe-toggle' }, [ box, E('span', {}, enabled ? _('已开启') : _('已关闭')) ]);

	var secOverview = E('div', { 'class': 'cbi-section' }, [
		E('h2', {}, _('智能家居中枢')),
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
					E('button', { 'class': 'btn cbi-button cbi-button-action sbe-btn-sm', 'click': handlers.onRefresh }, _('刷新状态'))
				])
			]),
			E('div', { 'class': 'sbe-stats' }, [
				statCard(_('数据盘 P42'), sh.data_ready ? _('已初始化') : (sh.data_mounted ? _('已挂载未初始化') : _('未初始化')),
					sh.data_device ? (sh.data_device + ' → ' + (sh.data_mount || '/srv/sbe-data')) : _('未找到 user_data 分区')),
				statCard(_('Docker 运行时'), sh.docker ? _('运行中') : _('已停止'), _('默认不启动，随中枢开关启停')),
				statCard(_('Home Assistant'), sh.ha_running ? _('运行中') : _('未运行'), sh.ha_url || 'http://192.168.30.1:8123'),
				statCard(_('BLE Mesh 代理'), sh.proxy_running ? _('运行中') : _('未运行'), _('端口 ') + (sh.proxy_port || '6053'))
			]),
			E('div', { 'class': 'sbe-pad', 'style': 'display:flex;gap:8px;flex-wrap:wrap;' }, [
				E('button', {
					'class': 'btn cbi-button cbi-button-action sbe-btn-sm',
					'disabled': (!sh.data_ready ? null : 'disabled'),
					'click': handlers.onInitData
				}, _('初始化 P42 数据盘（会格式化）')),
				E('button', { 'class': 'btn cbi-button sbe-btn-sm', 'click': function() { handlers.onAction('restart_ha'); } }, _('重启 HA')),
				E('button', { 'class': 'btn cbi-button sbe-btn-sm', 'click': function() { handlers.onAction('restart_proxy'); } }, _('重启代理')),
				E('button', { 'class': 'btn cbi-button sbe-btn-sm', 'click': handlers.onSyncProxies }, _('同步代理节点')),
				E('button', { 'class': 'btn cbi-button sbe-btn-sm', 'click': handlers.onSyncHomekit }, _('刷新 HomeKit 归类'))
			]),
			E('div', { 'class': 'sbe-note' }, [
				_('数据盘使用 eMMC P42 user_data（约 4.7 GiB），不改动 GPT / U-Boot / Chainloader / P29 overlay；初始化会清空该分区原有数据。'),
				' ',
				_('离线包只从公开上游自建，固件不包含 Home Assistant / 代理镜像；默认包仅含 Home Assistant + 小米集成，BLE 代理因许可证限制需 --with-exm 个人自用自建。')
			])
		])
	]);

	var fileInput = E('input', { 'type': 'file', 'accept': '.tar,.tar.gz,.tgz' });
	var modeSel = E('select', { 'class': 'cbi-input-select' }, [
		E('option', { 'value': 'hub' }, _('主中枢（Home Assistant；含代理的包同时启用 BLE 代理）')),
		E('option', { 'value': 'proxy' }, _('蓝牙扩展节点（仅 BLE 代理，需 --with-exm 自建包）'))
	]);
	modeSel.value = sh.mode || 'hub';
	var uploadBtn = E('button', { 'class': 'btn cbi-button cbi-button-apply sbe-btn-sm', 'click': function() {
		if (!fileInput.files || !fileInput.files[0]) { notify(_('请先选择离线包文件'), 'warning'); return; }
		handlers.onUpload(fileInput.files[0], modeSel.value);
	} }, _('上传并离线部署'));

	var secDeploy = E('div', { 'class': 'cbi-section' }, [
		E('h2', {}, _('离线包部署')),
		E('div', { 'class': 'sbe-pad' }, [
			E('div', { 'style': 'display:flex;gap:10px;flex-wrap:wrap;align-items:center;' }, [ fileInput, modeSel, uploadBtn ]),
			E('div', { 'class': 'sbe-note' }, _('当前部署状态：') + (sh.deploy_state || 'idle') + (handlers.progress ? (' · ' + handlers.progress) : ''))
		])
	]);

	var logText = sh.log || _('暂无日志');
	var secLog = E('div', { 'class': 'cbi-section' }, [
		E('h2', {}, _('部署日志')),
		E('div', { 'class': 'sbe-pad' }, [
			E('pre', { 'style': 'max-height:220px;overflow:auto;white-space:pre-wrap;font-size:12px;' }, logText)
		])
	]);

	var sections = [ secOverview ];
	if (sh.ha_running || sh.proxy_running || enabled) sections.push(secDeploy);
	if (hk.ready && !hk.paired && hk.qr_svg) {
		var qr = E('div', { 'style': 'max-width:220px;background:#fff;padding:8px;border-radius:8px;' });
		qr.innerHTML = hk.qr_svg;
		sections.push(E('div', { 'class': 'cbi-section' }, [
			E('h2', {}, _('苹果「家庭」配对')),
			E('div', { 'class': 'sbe-pad', 'style': 'display:flex;gap:16px;align-items:center;flex-wrap:wrap;' }, [
				qr,
				E('div', {}, [
					E('div', { 'style': 'font-size:15px;font-weight:600;' }, _('用 iPhone「家庭」App 扫码')),
					E('div', { 'style': 'margin-top:6px;' }, _('配对码：') + (hk.pincode || '--------'))
				])
			])
		]));
	} else if (hk.paired) {
		sections.push(E('div', { 'class': 'cbi-section' }, [
			E('h2', {}, _('苹果「家庭」配对')),
			E('div', { 'class': 'sbe-pad' }, _('已与苹果「家庭」配对。如需重新配对，请先在 iPhone 家庭 App 移除旧中枢，再重启 HA 生成新二维码。'))
		]));
	}
	sections.push(secLog);
	return E('div', {}, sections);
}

return view.extend({
	load: function() {
		W.injectStyle();
		return callStatus();
	},
	render: function(data) {
		var container = E('div', {});
		var state = { busy: false, progress: '' };
		var draw = function(sh) {
			container.innerHTML = '';
			container.appendChild(renderContent(sh, {
				busy: state.busy,
				progress: state.progress,
				onRefresh: function() {
					return callStatus().then(function(r) { draw(r && r.smarthome); });
				},
				onToggle: function(en) {
					if (state.busy) return;
					state.busy = true; draw(sh);
					callSetEnabled(en).then(function(res) {
						state.busy = false;
						notify((res && res.message) || (en ? _('已开启') : _('已关闭')), res && res.ok ? 'info' : 'error');
						draw(res && res.smarthome ? res.smarthome : sh);
					}).catch(function(err) {
						state.busy = false; draw(sh);
						notify(_('操作失败：') + (err && err.message ? err.message : err), 'error');
					});
				},
				onInitData: function() {
					if (state.busy) return;
					if (!window.confirm(_('确定要格式化 P42 user_data 并作为智能家居数据盘吗？该分区原有数据会被清空。'))) return;
					state.busy = true; draw(sh);
					callInitData(true).then(function(res) {
						state.busy = false;
						notify((res && res.message) || _('完成'), res && res.ok ? 'info' : 'error');
						draw(res && res.smarthome ? res.smarthome : sh);
					}).catch(function(err) {
						state.busy = false; draw(sh);
						notify(_('初始化失败：') + (err && err.message ? err.message : err), 'error');
					});
				},
				onAction: function(act) {
					callAction(act).then(function() { return callStatus(); }).then(function(r) { draw(r && r.smarthome); });
				},
				onSyncProxies: function() {
					state.busy = true; draw(sh);
					callSyncProxies().then(function(res) {
						state.busy = false;
						notify((res && res.output) || _('同步完成'), 'info');
						draw(res && res.smarthome ? res.smarthome : sh);
					}).catch(function(err) { state.busy = false; draw(sh); notify(_('同步失败：') + err, 'error'); });
				},
				onSyncHomekit: function() {
					state.busy = true; draw(sh);
					callSyncHomekit().then(function(res) {
						state.busy = false;
						notify((res && res.output) || _('归类完成'), 'info');
						draw(res && res.smarthome ? res.smarthome : sh);
					}).catch(function(err) { state.busy = false; draw(sh); notify(_('归类失败：') + err, 'error'); });
				},
				onUpload: function(file, mode) {
					if (state.busy) return;
					state.busy = true; state.progress = '0%'; draw(sh);
					Promise.resolve().then(function() {
						return uploadPack(file, mode, function(pct) { state.progress = pct + '%'; });
					}).then(function(res) {
						state.busy = false;
						state.progress = '';
						notify((res && res.ok) ? _('上传完成，已开始后台部署') : ((res && res.error) || _('上传失败')), (res && res.ok) ? 'info' : 'error');
						return callStatus().then(function(r) { draw(r && r.smarthome); });
					}).catch(function(err) {
						state.busy = false; state.progress = ''; draw(sh);
						notify(_('上传失败：') + (err && err.message ? err.message : err), 'error');
					});
				}
			}));
		};
		draw(data && data.smarthome);
		return container;
	},
	handleSave: null,
	handleSaveApply: null,
	handleReset: null
});
