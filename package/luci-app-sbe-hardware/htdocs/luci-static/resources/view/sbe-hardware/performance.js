'use strict';
'require view';
'require form';
'require uci';
'require fs';
'require ui';

return view.extend({
	load: function() {
		return Promise.all([
			uci.load('sbe_tuning'),
			uci.load('turboacc')
		]);
	},

	render: function() {
		var m1 = new form.Map('sbe_tuning', _('Wi-Fi / CPU 性能选项'),
			_('所有选项默认关闭，保持稳定优先。开启 Wi-Fi 性能模式会新增一个 WPA3-SAE MLO SSID（5G+6G）；原来的开放/OWE 网络保留给老设备。'));
		var s1 = m1.section(form.NamedSection, 'tuning', 'tuning', _('Wi-Fi 7'));
		var o;

		o = s1.option(form.Flag, 'wifi_performance', _('启用 Wi-Fi 7 性能模式'),
			_('新增 WPA3-SAE MLO SSID，5G+6G 组成 MLD；老设备仍可连原来的开放/OWE 网络。'));
		o.default = '0';
		o.rmempty = false;

		o = s1.option(form.Value, 'wifi_mlo_ssid', _('MLO SSID'), _('默认 SBE1V1K_MLO'));
		o.default = 'SBE1V1K_MLO';
		o.depends('wifi_performance', '1');

		o = s1.option(form.Value, 'wifi_mlo_key', _('MLO 密码 (WPA3-SAE)'),
			_('至少 8 位；开启性能模式前必须填写。'));
		o.password = true;
		o.depends('wifi_performance', '1');

		o = s1.option(form.Flag, 'wifi_2g_he40', _('2.4G 使用 HE40'),
			_('提升 2.4G 速率，但可能影响 IoT 兼容性；默认 HE20。'));
		o.default = '0';
		o.rmempty = false;

		o = s1.option(form.ListValue, 'cpufreq_governor', _('CPU 调频'),
			_('performance 可改善 WiFi/代理突发，但温度和功耗会上升。'));
		o.value('ondemand', _('ondemand（默认，省电）'));
		o.value('performance', _('performance（性能）'));
		o.default = 'ondemand';

		var m2 = new form.Map('turboacc', _('NAT'),
			_('Fullcone NAT 对主机游戏/P2P 有用；不需要时可关闭，减少 NAT 开销。'));
		var s2 = m2.section(form.NamedSection, 'config', 'turboacc', _('NAT 设置'));
		o = s2.option(form.Flag, 'fullcone_nat', _('Fullcone NAT'),
			_('默认开启。关闭后对称 NAT 更省 CPU，但可能影响部分游戏/P2P。'));
		o.default = '1';
		o.rmempty = false;

		this.maps = [ m1, m2 ];
		return Promise.all([ m1.render(), m2.render() ]).then(function(nodes) {
			return E('div', {}, nodes);
		});
	},

	handleSave: function(ev) {
		var self = this;
		return Promise.all(this.maps.map(function(m) { return m.save(); }));
	},

	handleSaveApply: function(ev, mode) {
		return this.handleSave(ev).then(function() {
			return Promise.all([
				fs.exec('/etc/init.d/sbe-wifi-performance', [ 'apply' ]),
				fs.exec('/etc/init.d/sbe-cpufreq', [ 'restart' ]),
				fs.exec('/etc/init.d/turboacc', [ 'restart' ])
			]);
		}).then(function(res) {
			var bad = null;
			(res || []).forEach(function(r) {
				if (!bad && r && r.code)
					bad = r;
			});
			if (bad) {
				ui.addNotification(null, E('p', {},
					_('应用失败：') + (bad.stderr || bad.code)), 'error');
			}
			ui.changes.apply(mode == '0');
		});
	}
});
