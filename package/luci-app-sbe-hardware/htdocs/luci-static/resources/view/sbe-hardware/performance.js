'use strict';
'require view';
'require form';
'require uci';
'require fs';
'require ui';

return view.extend({
	load: function() {
		return uci.load('sbe_tuning');
	},

	render: function() {
		var m1 = new form.Map('sbe_tuning', _('Wi-Fi / CPU 性能选项'),
			_('所有选项默认保持稳定优先。开启 Wi-Fi 性能模式会新增一个 WPA3-SAE MLO SSID（5G+6G）；原来的开放/OWE 网络保留给老设备。NAT/加速设置请在「网络 → Turbo ACC 网络加速」中管理。'));
		var s1 = m1.section(form.NamedSection, 'tuning', 'tuning', _('Wi-Fi 7 / CPU / 网络调优'));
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

		o = s1.option(form.Value, 'cpufreq_sampling_rate', _('CPU 采样间隔（微秒）'),
			_('仅 CPU 调频为 ondemand 时生效；默认 100000（100 ms）。'));
		o.datatype = 'range(10000,1000000)';
		o.default = '100000';
		o.placeholder = '100000';
		o.rmempty = false;

		o = s1.option(form.Value, 'cpufreq_up_threshold', _('CPU 上调负载阈值（%）'),
			_('仅 CPU 调频为 ondemand 时生效；负载超过该百分比时升频，默认 30。'));
		o.datatype = 'range(1,100)';
		o.default = '30';
		o.placeholder = '30';
		o.rmempty = false;

		o = s1.option(form.ListValue, 'mesh_fast_xmit', _('Mesh fast_xmit 策略'),
			_('auto 只在存在已启用的 802.11s mesh 接口时关闭 ECM fast_xmit；off 始终关闭；on 不修改。'));
		o.value('auto', _('auto（按 mesh 接口自动）'));
		o.value('off', _('off（始终关闭）'));
		o.value('on', _('on（不修改）'));
		o.default = 'auto';
		o.rmempty = false;

		o = s1.option(form.Value, 'conntrack_max', _('nf_conntrack_max 下限'),
			_('作为 nf_conntrack_max 的下限，默认 65536；内核/板级当前值更大时不会下调。'));
		o.datatype = 'range(1024,1048576)';
		o.default = '65536';
		o.placeholder = '65536';
		o.rmempty = false;

		this.maps = [ m1 ];
		return m1.render();
	},

	handleSave: function(ev) {
		return Promise.all(this.maps.map(function(m) { return m.save(); }));
	},

	handleSaveApply: function(ev, mode) {
		return this.handleSave(ev).then(function() {
			return Promise.all([
				fs.exec('/etc/init.d/sbe-wifi-performance', [ 'apply' ]),
				fs.exec('/etc/init.d/sbe-cpufreq', [ 'restart' ]),
				fs.exec('/etc/init.d/sbe-mesh-accel', [ 'restart' ]),
				fs.exec('/etc/init.d/sbe-net-tune', [ 'restart' ])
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
