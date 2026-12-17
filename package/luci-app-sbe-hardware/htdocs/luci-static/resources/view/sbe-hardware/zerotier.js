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
			uci.load('zerotier')
		]).then(function() {
			self.enabled = (uci.get('sbe_tuning', 'tuning', 'zerotier_enabled') == '1');
			if (!self.enabled)
				return { enabled: false, info: '', networks: '' };
			return Promise.all([
				fs.exec('/usr/bin/zerotier-cli', [ 'info' ]).catch(function(e) {
					return { code: 1, stdout: '', stderr: String(e) };
				}),
				fs.exec('/usr/bin/zerotier-cli', [ 'listnetworks' ]).catch(function(e) {
					return { code: 1, stdout: '', stderr: String(e) };
				})
			]).then(function(res) {
				return {
					enabled: true,
					info: (((res[0] && res[0].stdout) || '') + ((res[0] && res[0].stderr) || '')).trim(),
					networks: (((res[1] && res[1].stdout) || '') + ((res[1] && res[1].stderr) || '')).trim()
				};
			});
		});
	},

	render: function(data) {
		var m = new form.Map('zerotier', _('ZeroTier'),
			_('虚拟组网/VPN。打开服务开关后，可在此加入并管理 ZeroTier 网络。'));
		var s = m.section(form.NamedSection, 'global', 'zerotier', _('ZeroTier 全局设置'));
		var o;

		o = s.option(form.Value, 'port', _('监听端口'), _('留空使用默认 9993。'));
		o.datatype = 'port';
		o.placeholder = '9993';
		o.rmempty = true;

		o = s.option(form.Value, 'local_conf_path', _('local.conf 路径'), _('可选：高级配置 local.conf 文件路径。'));
		o.rmempty = true;

		o = s.option(form.Value, 'config_path', _('持久化配置目录'), _('可选：持久化配置目录。'));
		o.rmempty = true;

		o = s.option(form.Flag, 'copy_config_path', _('复制配置目录'), _('启用后将配置目录复制到内存，避免写入闪存。'));
		o.default = '0';
		o.rmempty = false;

		var s2 = m.section(form.TypedSection, 'network', _('加入的 ZeroTier 网络'));
		s2.anonymous = false;
		s2.addremove = true;
		s2.addbtntitle = _('添加 ZeroTier 网络');

		o = s2.option(form.Value, 'id', _('Network ID'), _('16 位十六进制 Network ID。'));
		o.optional = false;
		o.rmempty = false;
		o.placeholder = '16 位 Network ID';
		o.validate = function(section_id, value) {
			if (!value)
				return true;
			if (!/^[0-9a-fA-F]{16}$/.test(value))
				return _('Network ID 必须是 16 位十六进制字符');
			return true;
		};

		o = s2.option(form.Flag, 'allow_managed', _('允许管理'), _('允许 ZeroTier 控制器下发 IP、路由等管理配置。'));
		o.default = '1';
		o.rmempty = false;

		o = s2.option(form.Flag, 'allow_global', _('允许全局地址'), _('允许分配全局 IP。'));
		o.default = '0';
		o.rmempty = false;

		o = s2.option(form.Flag, 'allow_default', _('允许默认路由'), _('允许下发默认路由（可能接管本机默认出口）。'));
		o.default = '0';
		o.rmempty = false;

		o = s2.option(form.Flag, 'allow_dns', _('允许 DNS'), _('允许下发 DNS 设置。'));
		o.default = '0';
		o.rmempty = false;

		this.map = m;
		this.enabled = data.enabled;

		return Promise.resolve(m.render()).then(function(node) {
			if (!data.enabled) {
				var notice = E('div', { 'class': 'alert-message warning', 'style': 'margin-bottom:1em;' }, [
					E('strong', {}, _('ZeroTier 服务未打开。')),
					E('span', {}, _('只有先在 ')),
					E('a', { 'href': '/cgi-bin/luci/admin/system/sbe-services' }, _('系统 → 服务开关')),
					E('span', {}, _(' 中打开 ZeroTier 服务，才能正常图形化配置。'))
				]);
				var grey = E('div', { 'style': 'opacity:.55;filter:grayscale(1);pointer-events:none;user-select:none;' }, [ node ]);
				grey.querySelectorAll('input, select, textarea, button').forEach(function(el) {
					el.disabled = true;
				});
				return E('div', {}, [ notice, grey ]);
			}
			var status = E('div', { 'class': 'cbi-section', 'style': 'margin-bottom:1em;' }, [
				E('h2', {}, _('运行状态')),
				E('div', {}, _('节点信息：') + (data.info || _('暂无节点信息'))),
				E('pre', { 'style': 'white-space:pre-wrap;max-height:18em;overflow:auto;margin:.5em 0 0;' },
					data.networks || _('暂无已加入网络'))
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
			return fs.exec('/etc/init.d/sbe-services', [ 'sync' ]).catch(function(e) {
				return { code: 1, stderr: String(e) };
			});
		}).then(function() {
			return fs.exec('/etc/init.d/zerotier', [ 'restart' ]).catch(function(e) {
				return { code: 1, stderr: String(e) };
			});
		}).then(function(res) {
			if (res && res.code) {
				ui.addNotification(null, E('p', {},
					_('ZeroTier 应用失败：') + (res.stderr || res.stdout || res.code)), 'error');
			} else {
				ui.addNotification(null, E('p', {}, _('ZeroTier 配置已应用。')), 'info');
			}
			ui.changes.apply(mode == '0');
		});
	}
});
