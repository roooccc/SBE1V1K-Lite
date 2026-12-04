'use strict';
'require view';
'require form';
'require uci';
'require fs';
'require ui';

function parseStatus(text) {
	var out = {};

	(text || '').split('\n').forEach(function(line) {
		var p = line.indexOf('=');
		if (p > 0)
			out[line.slice(0, p)] = line.slice(p + 1);
	});

	return out;
}

return view.extend({
	load: function() {
		return Promise.all([
			uci.load('sbe_fan'),
			fs.exec('/usr/sbin/sbe-fan', [ 'status' ]).catch(function() {
				return { stdout: '' };
			})
		]);
	},

	render: function(data) {
		var st = parseStatus(data[1] && data[1].stdout);
		var m = new form.Map('sbe_fan', _('风扇'),
			_('auto 使用内核 step_wise 温控；自定义模式使用 user_space 策略，内核 110°C critical 仍然生效。'));
		var s = m.section(form.NamedSection, 'fan', 'fan', _('设置'));
		var o;

		o = s.option(form.ListValue, 'mode', _('模式'));
		o.value('auto', _('自动（推荐）'));
		o.value('quiet', _('安静'));
		o.value('balanced', _('均衡'));
		o.value('performance', _('性能'));
		o.value('manual', _('手动档位'));
		o.default = 'auto';

		o = s.option(form.Value, 'level', _('手动档位'), _('0–3，0 最慢'));
		o.datatype = 'range(0,3)';
		o.depends('mode', 'manual');
		o.default = '0';

		o = s.option(form.Value, 'interval', _('采样间隔 (秒)'), _('2–60'));
		o.datatype = 'range(2,60)';
		o.default = '5';

		this.map = m;

		var temp = st.temp ? (Number(st.temp) / 1000).toFixed(1) + ' °C' : '—';
		var rpm = st.rpm ? st.rpm + ' rpm' : '—';
		var level = (st.level !== undefined && st.level !== '') ? st.level : '—';
		var max = (st.max !== undefined && st.max !== '') ? st.max : '—';
		var policy = st.policy || '—';
		var avail = (st.available === '1');

		function row(label, value) {
			return E('tr', { 'class': 'tr' }, [
				E('td', { 'class': 'td', 'width': '35%' }, label),
				E('td', { 'class': 'td' }, value)
			]);
		}

		return Promise.resolve(m.render()).then(function(node) {
			var box = E('div', { 'class': 'cbi-section' }, [
				E('h3', {}, _('当前状态')),
				E('table', { 'class': 'table' }, [
					row(_('温度'), temp),
					row(_('转速'), rpm),
					row(_('当前档位'), level + ' / ' + max),
					row(_('温控策略'), policy),
					row(_('user_space 可用'), avail ? _('是') : _('否'))
				]),
				avail ? '' : E('p', { 'class': 'cbi-section-descr' },
					_('当前内核不支持 user_space，自定义模式会回退到 auto。'))
			]);
			return E('div', {}, [ box, node ]);
		});
	},

	handleSave: function(ev) {
		return this.map.save();
	},

	handleSaveApply: function(ev, mode) {
		return this.handleSave(ev).then(function() {
			return fs.exec('/etc/init.d/sbe-fan', [ 'reload' ]);
		}).then(function(res) {
			if (res && res.code) {
				ui.addNotification(null, E('p', {},
					_('应用失败：') + (res.stderr || res.code)), 'error');
			}
			ui.changes.apply(mode == '0');
		});
	}
});
