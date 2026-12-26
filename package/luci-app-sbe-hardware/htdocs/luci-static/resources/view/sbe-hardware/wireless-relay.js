'use strict';
'require view';
'require form';
'require uci';
'require fs';
'require ui';

function bandLabel(band) {
	return band == 0 ? '2.4G' : (band == 1 ? '5G' : '6G');
}

function mapEncryption(raw) {
	var s = (raw || '').toLowerCase();
	if (!s || s.indexOf('none') >= 0)
		return 'none';
	if (s.indexOf('802.1x') >= 0 || s.indexOf('eap') >= 0)
		return null;
	if (s.indexOf('sae') >= 0 && (s.indexOf('psk') >= 0 || s.indexOf('wpa2') >= 0))
		return 'sae-mixed';
	if (s.indexOf('sae') >= 0)
		return 'sae';
	if (s.indexOf('wpa') >= 0 || s.indexOf('psk') >= 0)
		return 'psk2';
	return 'psk2';
}

function parseScan(out) {
	var seen = {};
	var results = [];
	(out || '').split(/\r?\n/).forEach(function(line) {
		if (!line)
			return;
		var parts = line.split('\t');
		if (parts.length < 3)
			return;
		var band = parseInt(parts[0], 10);
		var ssid = parts[1] || '';
		var enc = mapEncryption(parts[2]);
		var sig = parseInt(parts[3], 10);
		if (!ssid || enc == null || isNaN(band) || (band != 0 && band != 1))
			return;
		if (isNaN(sig))
			sig = -999;
		var key = band + '|' + ssid;
		if (seen[key] == null) {
			var item = {
				band: band,
				ssid: ssid,
				enc: enc,
				signal: sig,
				bandLabel: bandLabel(band),
				key: band + '|' + enc + '|' + ssid
			};
			seen[key] = results.length;
			results.push(item);
		}
		else if (sig > results[seen[key]].signal) {
			results[seen[key]].signal = sig;
			results[seen[key]].enc = enc;
			results[seen[key]].key = band + '|' + enc + '|' + ssid;
		}
	});
	results.sort(function(a, b) {
		return (a.band - b.band) || (b.signal - a.signal) ||
			(a.ssid < b.ssid ? -1 : (a.ssid > b.ssid ? 1 : 0));
	});
	return results;
}

return view.extend({
	load: function() {
		return uci.load('sbe_tuning').then(function() {
			var enabled = (uci.get('sbe_tuning', 'relay', 'enabled') == '1');
			var curSel = (uci.get('sbe_tuning', 'relay', 'upstream_select') || '').trim();
			var curBand = (uci.get('sbe_tuning', 'relay', 'upstream_band') || '');
			var curSsid = (uci.get('sbe_tuning', 'relay', 'upstream_ssid') || '').trim();
			var curEnc = (uci.get('sbe_tuning', 'relay', 'upstream_encryption') || 'psk2').trim();
			var currentKey = curSel;
			var currentLabel = '';
			if (!currentKey && curSsid) {
				var b = parseInt(curBand, 10);
				if (!isNaN(b) && (b == 0 || b == 1))
					currentKey = b + '|' + curEnc + '|' + curSsid;
			}
			if (currentKey) {
				var p = currentKey.split('|');
				if (p.length >= 3) {
					var pb = parseInt(p[0], 10);
					currentLabel = p.slice(2).join('|') + ' (' + bandLabel(pb) + ')';
				}
			}
			return {
				enabled: enabled,
				currentKey: currentKey,
				currentLabel: currentLabel
			};
		});
	},

	render: function(data) {
		var m = new form.Map('sbe_tuning', _('无线中继模式'),
			_('点击“上游 Wi-Fi”后面的“扫描”按钮搜索附近 2.4G/5G Wi-Fi，选择要连接的上游网络（括号内为频段），本机将使用该频段连接上游，其余频段继续发射扩展 Wi-Fi，并通过 WAN 区域规则共享上游网络。'));
		var s = m.section(form.NamedSection, 'relay', 'relay', _('无线中继设置'));
		var o;

		o = s.option(form.ListValue, 'upstream_select', _('上游 Wi-Fi'),
			_('先点击后面的“扫描”按钮，等待扫描完成后从列表中选择上游 Wi-Fi；括号内显示 2.4G 或 5G 频段，加密方式自动识别。'));
		o.value(data.currentKey || '', data.currentLabel || _('请点击“扫描”按钮搜索附近 Wi-Fi'));
		o.rmempty = false;

		o = s.option(form.Value, 'upstream_key', _('上游 Wi-Fi 密码'), _('加密方式不是“开放”时必填（至少 8 位）。'));
		o.password = true;
		o.rmempty = true;

		o = s.option(form.Value, 'ext_ssid', _('扩展 Wi-Fi 名称'), _('留空则与上游 Wi-Fi 名称相同。'));
		o.rmempty = true;
		o.placeholder = _('留空则与上游 SSID 相同');

		o = s.option(form.Value, 'ext_key', _('扩展 Wi-Fi 密码'), _('留空则使用上游 Wi-Fi 密码；填写时至少 8 位。开放上游且未填写时，2.4G/5G 扩展网络保持开放；6GHz 扩展网络使用 WPA3-SAE，必须填写扩展密码。'));
		o.password = true;
		o.rmempty = true;

		this.map = m;

		return Promise.resolve(m.render()).then(function(node) {
			var notice = E('div', { 'class': 'alert-message ' + (data.enabled ? 'success' : 'info'), 'style': 'margin-bottom:1em;' }, [
				E('strong', {}, data.enabled ? _('当前状态：无线中继已启用') : _('当前状态：普通路由模式')),
				E('span', {}, data.enabled ? _(' 修改配置后点击“保存并应用”会重新加载 Wi-Fi 和网络。') : _(' 扫描并选择上游 Wi-Fi、填写密码后点击“保存并应用”即可启用无线中继。'))
			]);

			var select = node.querySelector('select[id$=".relay.upstream_select"]') ||
				node.querySelector('select[name$=".relay.upstream_select"]');

			if (select) {
				var scanBtn = E('button', { 'class': 'cbi-button cbi-button-action', 'type': 'button', 'style': 'white-space:nowrap;' },
					_('扫描'));

				var wrap = E('div', { 'style': 'display:flex;align-items:center;gap:8px;flex-wrap:wrap;' });
				select.parentNode.insertBefore(wrap, select);
				select.style.flex = '1 1 220px';
				wrap.appendChild(select);
				wrap.appendChild(scanBtn);

				var resetScanBtn = function(label, delay) {
					window.setTimeout(function() {
						scanBtn.textContent = label;
						scanBtn.disabled = false;
					}, delay);
				};

				scanBtn.addEventListener('click', function() {
					scanBtn.disabled = true;
					scanBtn.textContent = _('正在扫描');
					fs.exec('/usr/sbin/sbe-wireless-relay', [ 'scan' ]).catch(function(e) {
						return { code: 1, stdout: '', stderr: String(e) };
					}).then(function(res) {
						if (res && res.code) {
							scanBtn.textContent = _('扫描失败');
							resetScanBtn(_('扫描'), 1000);
							return;
						}
						var results = parseScan((res && res.stdout) || '');
						if (results.length) {
							var oldVal = select.value;
							select.innerHTML = '';
							results.forEach(function(r) {
								select.appendChild(E('option', { 'value': r.key }, r.ssid + ' (' + r.bandLabel + ')'));
							});
							var chosen = results.some(function(r) { return r.key == oldVal; }) ? oldVal : results[0].key;
							select.value = chosen;
							select.dispatchEvent(new Event('change', { bubbles: true }));
						}
						scanBtn.textContent = _('扫描完成');
						resetScanBtn(_('扫描'), 1000);
					});
				});
			}

			var btns = E('div', {});

			if (data.enabled) {
				var disableBtn = E('button', { 'class': 'cbi-button cbi-button-reset', 'type': 'button', 'style': 'margin-bottom:1em;' },
					_('关闭无线中继，恢复普通路由模式'));
				disableBtn.addEventListener('click', function() {
					if (!window.confirm(_('确定要关闭无线中继并恢复普通路由模式吗？')))
						return;
					disableBtn.disabled = true;
					fs.exec('/usr/sbin/sbe-wireless-relay', [ 'disable' ]).then(function(res) {
						if (res && res.code) {
							disableBtn.disabled = false;
							ui.addNotification(null, E('p', {},
								_('恢复普通路由模式失败：') + (res.stderr || res.stdout || res.code)), 'error');
						} else {
							location.reload();
						}
					}).catch(function(e) {
						disableBtn.disabled = false;
						ui.addNotification(null, E('p', {}, _('恢复普通路由模式失败：') + e), 'error');
					});
				});
				btns.appendChild(disableBtn);
			}

			return E('div', {}, [ notice, btns, node ]);
		});
	},

	handleSave: function(ev) {
		if (!this.map)
			return Promise.resolve();
		return this.map.save();
	},

	handleSaveApply: function(ev, mode) {
		if (!this.map)
			return Promise.resolve();
		return this.map.save().then(function() {
			return fs.exec('/usr/sbin/sbe-wireless-relay', [ 'apply' ]);
		}).then(function(res) {
			if (res && res.code) {
				ui.addNotification(null, E('p', {},
					_('无线中继配置失败：') + (res.stderr || res.stdout || res.code)), 'error');
			} else {
				ui.addNotification(null, E('p', {}, _('无线中继配置已应用，正在重新加载 Wi-Fi。')), 'info');
			}
			ui.changes.apply(mode == '0');
		});
	}
});
