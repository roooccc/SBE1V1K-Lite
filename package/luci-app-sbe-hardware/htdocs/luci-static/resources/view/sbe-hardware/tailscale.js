'use strict';
'require view';
'require form';
'require uci';
'require fs';
'require ui';

return view.extend({
	load: function() {
		var self = this;
		return Promise.all([
			uci.load('sbe_tuning'),
			uci.load('tailscale')
		]).then(function() {
			self.enabled = (uci.get('sbe_tuning', 'tuning', 'tailscale_enabled') == '1');
			if (!self.enabled)
				return { enabled: false, ip: '', status: '' };
			return Promise.all([
				fs.exec('/usr/sbin/tailscale', [ 'ip', '-4' ]).catch(function(e) {
					return { code: 1, stdout: '', stderr: String(e) };
				}),
				fs.exec('/usr/sbin/tailscale', [ 'status' ]).catch(function(e) {
					return { code: 1, stdout: '', stderr: String(e) };
				})
			]).then(function(res) {
				return {
					enabled: true,
					ip: ((res[0] && res[0].stdout) || '').trim(),
					status: (((res[1] && res[1].stdout) || '') + ((res[1] && res[1].stderr) || '')).trim()
				};
			});
		});
	},

	render: function(data) {
		var m = new form.Map('tailscale', _('Tailscale'),
			_('WireGuard Mesh VPN。打开服务开关并完成登录授权后，可远程访问本机局域网。'));
		var s = m.section(form.NamedSection, 'settings', 'settings', _('Tailscale 设置'));
		var o;

		o = s.option(form.Value, 'port', _('监听端口'), _('默认 41641，仅修改 tailscaled 监听端口。'));
		o.datatype = 'port';
		o.placeholder = '41641';
		o.rmempty = true;

		o = s.option(form.ListValue, 'fw_mode', _('防火墙模式'), _('默认 nftables，无需修改。'));
		o.value('nftables', 'nftables');
		o.value('iptables', 'iptables');
		o.default = 'nftables';

		o = s.option(form.Value, 'hostname', _('设备名称'), _('在 Tailscale 管理后台显示的设备名；留空使用系统主机名。'));
		o.rmempty = true;

		o = s.option(form.Flag, 'accept_routes', _('接受上游路由'), _('接受 Tailscale 其他节点发布的路由。'));
		o.default = '0';
		o.rmempty = false;

		o = s.option(form.Flag, 'advertise_exit_node', _('作为出口节点'), _('允许 Tailscale 其他设备通过本机访问外网。'));
		o.default = '0';
		o.rmempty = false;

		o = s.option(form.Value, 'authkey', _('Auth Key'), _('首次登录或重新授权时填写 tskey-auth-...；已登录后修改其他选项可留空。'));
		o.password = true;
		o.placeholder = 'tskey-auth-...';
		o.rmempty = true;

		this.map = m;
		this.enabled = data.enabled;

		return Promise.resolve(m.render()).then(function(node) {
			if (!data.enabled) {
				var notice = E('div', { 'class': 'alert-message warning', 'style': 'margin-bottom:1em;' }, [
					E('strong', {}, _('Tailscale 服务未打开。')),
					E('span', {}, _('只有先在 ')),
					E('a', { 'href': '/cgi-bin/luci/admin/system/sbe-services' }, _('系统 → 服务开关')),
					E('span', {}, _(' 中打开 Tailscale 服务，才能正常图形化配置。'))
				]);
				var grey = E('div', { 'style': 'opacity:.55;filter:grayscale(1);pointer-events:none;user-select:none;' }, [ node ]);
				grey.querySelectorAll('input, select, textarea, button').forEach(function(el) {
					el.disabled = true;
				});
				return E('div', {}, [ notice, grey ]);
			}
			var status = E('div', { 'class': 'cbi-section', 'style': 'margin-bottom:1em;' }, [
				E('h2', {}, _('运行状态')),
				E('div', {}, _('Tailscale IP：') + (data.ip || _('未登录或未获取到 IP'))),
				E('pre', { 'style': 'white-space:pre-wrap;max-height:18em;overflow:auto;margin:.5em 0 0;' },
					data.status || _('暂无状态信息'))
			]);
			return E('div', {}, [ status, node ]);
		});
	},

	handleSave: function(ev) {
		if (!this.enabled || !this.map)
			return Promise.resolve();
		return this.map.save();
	},

	handleSaveApply: function(ev, mode) {
		if (!this.enabled || !this.map)
			return Promise.resolve();
		return this.map.save().then(function() {
			var hostname = (uci.get('tailscale', 'settings', 'hostname') || '').trim();
			var authkey = (uci.get('tailscale', 'settings', 'authkey') || '').trim();
			var accept = (uci.get('tailscale', 'settings', 'accept_routes') == '1');
			var exit = (uci.get('tailscale', 'settings', 'advertise_exit_node') == '1');
			var args;
			if (authkey) {
				args = [ 'up' ];
				if (hostname) args.push('--hostname=' + hostname);
				args.push('--accept-routes=' + (accept ? 'true' : 'false'));
				args.push('--advertise-exit-node=' + (exit ? 'true' : 'false'));
				args.push('--authkey=' + authkey);
			} else {
				args = [ 'set' ];
				if (hostname) args.push('--hostname=' + hostname);
				args.push('--accept-routes=' + (accept ? 'true' : 'false'));
				args.push('--advertise-exit-node=' + (exit ? 'true' : 'false'));
			}
			return fs.exec('/etc/init.d/sbe-services', [ 'sync' ]).catch(function() {}).then(function() {
				return fs.exec('/etc/init.d/tailscale', [ 'restart' ]).catch(function(e) {
					return { code: 1, stderr: String(e) };
				});
			}).then(function(res) {
				if (res && res.code)
					return res;
				return new Promise(function(resolve) {
					window.setTimeout(resolve, 1500);
				}).then(function() {
					return fs.exec('/usr/sbin/tailscale', args).catch(function(e) {
						return { code: 1, stderr: String(e) };
					});
				});
			});
		}).then(function(res) {
			if (res && res.code) {
				ui.addNotification(null, E('p', {},
					_('Tailscale 应用失败：') + (res.stderr || res.stdout || res.code)), 'error');
			} else {
				ui.addNotification(null, E('p', {}, _('Tailscale 配置已应用。')), 'info');
			}
			ui.changes.apply(mode == '0');
		});
	}
});
