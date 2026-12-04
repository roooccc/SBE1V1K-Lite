'use strict';
'require view';
'require form';
'require uci';
'require fs';
'require ui';

return view.extend({
	load: function() {
		return Promise.all([
			uci.load('sbe_leds'),
			fs.exec('/usr/sbin/sbe-leds', [ 'status' ]).catch(function() {
				return { stdout: '' };
			})
		]);
	},

	render: function(data) {
		var status = (data[1] && data[1].stdout) ? data[1].stdout.trim() : '';
		var m = new form.Map('sbe_leds', _('LED 状态灯'),
			_('仅控制 RGB 状态灯；前面板网口灯由 PHY 驱动，不在此处。原厂正常模式只使用红/绿/蓝/关；白/青等 PWM 混色不在 LuCI 提供。'));
		var s = m.section(form.NamedSection, 'leds', 'leds', _('设置'));
		var o;

		o = s.option(form.Flag, 'enabled', _('启用'));
		o.default = '1';
		o.rmempty = false;

		o = s.option(form.Value, 'brightness', _('亮度 (%)'), _('0–100'));
		o.datatype = 'range(0,100)';
		o.default = '100';

		o = s.option(form.ListValue, 'color', _('颜色'), _('原厂正常模式：红/绿/蓝/关'));
		o.value('red', _('红'));
		o.value('green', _('绿'));
		o.value('blue', _('蓝'));
		o.value('off', _('关闭'));
		o.default = 'blue';

		o = s.option(form.Flag, 'night', _('夜间模式'));
		o.default = '0';

		o = s.option(form.Value, 'night_start', _('夜间开始'), _('HH:MM'));
		o.placeholder = '22:00';
		o.depends('night', '1');

		o = s.option(form.Value, 'night_end', _('夜间结束'), _('HH:MM'));
		o.placeholder = '07:00';
		o.depends('night', '1');

		o = s.option(form.Value, 'night_brightness', _('夜间亮度 (%)'), _('0 表示关灯'));
		o.datatype = 'range(0,100)';
		o.default = '0';
		o.depends('night', '1');

		this.map = m;

		return Promise.resolve(m.render()).then(function(node) {
			var box = E('div', { 'class': 'cbi-section' }, [
				E('h3', {}, _('当前状态')),
				E('pre', { 'style': 'white-space:pre-wrap;margin:0' },
					status || _('无法读取状态'))
			]);
			return E('div', {}, [ box, node ]);
		});
	},

	handleSave: function(ev) {
		return this.map.save();
	},

	handleSaveApply: function(ev, mode) {
		return this.handleSave(ev).then(function() {
			return fs.exec('/usr/sbin/sbe-leds', [ 'apply' ]);
		}).then(function(res) {
			if (res && res.code) {
				ui.addNotification(null, E('p', {},
					_('应用失败：') + (res.stderr || res.code)), 'error');
			}
			ui.changes.apply(mode == '0');
		});
	}
});
