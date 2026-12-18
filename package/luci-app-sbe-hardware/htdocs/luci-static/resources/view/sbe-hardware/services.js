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
		var m = new form.Map('sbe_tuning', _('服务开关'),
			_('Nikki（Mihomo）为默认代理服务。未在 Nikki 页面配置订阅/配置并启用前，不会产生代理流量。修改后点“保存并应用”立即生效。'));
		var s = m.section(form.NamedSection, 'tuning', 'tuning', _('开机服务'));
		var o;

		o = s.option(form.Flag, 'nikki_enabled', _('Nikki'),
			_('默认代理。未配置订阅时不会产生代理流量。'));
		o.default = '1';
		o.rmempty = false;

		this.map = m;
		return Promise.resolve(m.render());
	},

	handleSave: function(ev) {
		return this.map.save();
	},

	handleSaveApply: function(ev, mode) {
		return this.handleSave(ev).then(function() {
			return fs.exec('/etc/init.d/sbe-services', [ 'apply' ]);
		}).then(function(res) {
			if (res && res.code) {
				ui.addNotification(null, E('p', {},
					_('应用失败：') + (res.stderr || res.code)), 'error');
			}
			ui.changes.apply(mode == '0');
		});
	}
});
