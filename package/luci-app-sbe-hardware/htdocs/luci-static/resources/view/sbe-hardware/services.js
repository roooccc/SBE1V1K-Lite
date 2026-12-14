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
			_('默认只开启 OpenClash。PassWall、PassWall 服务端、Tailscale、ZeroTier 和 HAProxy 默认关闭，需要时再打开。修改后点“保存并应用”立即生效。'));
		var s = m.section(form.NamedSection, 'tuning', 'tuning', _('开机服务'));
		var o;

		o = s.option(form.Flag, 'openclash_enabled', _('OpenClash'),
			_('默认代理。未配置订阅时不会产生代理流量。'));
		o.default = '1';
		o.rmempty = false;

		o = s.option(form.Flag, 'passwall_enabled', _('PassWall'),
			_('与 OpenClash 二选一；默认关闭，避免两套透明代理规则同时运行。'));
		o.default = '0';
		o.rmempty = false;

		o = s.option(form.Flag, 'passwall_server_enabled', _('PassWall 服务端'),
			_('仅把本机作为代理服务端时开启；默认关闭。'));
		o.default = '0';
		o.rmempty = false;

		o = s.option(form.Flag, 'tailscale_enabled', _('Tailscale'),
			_('WireGuard Mesh VPN，用于远程访问局域网；默认关闭。'));
		o.default = '0';
		o.rmempty = false;

		o = s.option(form.Flag, 'zerotier_enabled', _('ZeroTier'),
			_('虚拟组网/VPN，用于异地设备互通；默认关闭。'));
		o.default = '0';
		o.rmempty = false;

		o = s.option(form.Flag, 'haproxy_enabled', _('HAProxy'),
			_('反向代理/负载均衡，不是 VPN；只有 PassWall 多节点或多后端才需要。开启前请先配置 /etc/haproxy.cfg。'));
		o.default = '0';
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
