'use strict';
'require view';
'require fs';
'require ui';
'require sbelite.common as S';
'require sbelite.home-modals as HM';

var HOME_CMD = '/usr/libexec/sbe-home.uc';
var URL_WIZARD = '/cgi-bin/luci/admin/network/sbe-network-wizard';
var URL_DEVICES = '/cgi-bin/luci/admin/network/sbe-device-management';
var URL_STORE = '/cgi-bin/luci/admin/store/pages/store';
var URL_NETWORK = '/cgi-bin/luci/admin/network/network';

var SVG_NAV = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M21 3 10 14"/><path d="M21 3 14 21l-4-7-7-4z"/></svg>';
var SVG_TOPO = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect x="9" y="2" width="6" height="5" rx="1"/><rect x="2" y="17" width="6" height="5" rx="1"/><rect x="16" y="17" width="6" height="5" rx="1"/><path d="M12 7v5"/><path d="M5 17v-3h14v3"/></svg>';
var SVG_STORE = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M6 8h12l1 12H5z"/><path d="M9 8V6a3 3 0 0 1 6 0v2"/></svg>';
var SVG_PORT = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M7 4v7a3 3 0 0 0 3 3h4a3 3 0 0 1 3 3v3"/><path d="M4 7l3-3 3 3"/><path d="M17 14l3 3-3 3"/></svg>';
var SVG_GEAR = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.7 1.7 0 0 0 .34 1.87l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.7 1.7 0 0 0-1.87-.34 1.7 1.7 0 0 0-1.03 1.56V21a2 2 0 1 1-4 0v-.09a1.7 1.7 0 0 0-1.11-1.56 1.7 1.7 0 0 0-1.87.34l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06A1.7 1.7 0 0 0 4.6 15a1.7 1.7 0 0 0-1.56-1.03H3a2 2 0 1 1 0-4h.09A1.7 1.7 0 0 0 4.6 8.9a1.7 1.7 0 0 0-.34-1.87l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06A1.7 1.7 0 0 0 8.96 4.6 1.7 1.7 0 0 0 10 3.04V3a2 2 0 1 1 4 0v.09a1.7 1.7 0 0 0 1.03 1.56 1.7 1.7 0 0 0 1.87-.34l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06A1.7 1.7 0 0 0 19.4 8.9c.24.63.84 1.05 1.51 1.06H21a2 2 0 1 1 0 4h-.09c-.67.01-1.27.43-1.51 1.04z"/></svg>';
var SVG_ARROW = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="m9 6 6 6-6 6"/></svg>';
var SVG_LAN = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect x="9" y="2" width="6" height="5" rx="1"/><rect x="2" y="17" width="6" height="5" rx="1"/><rect x="16" y="17" width="6" height="5" rx="1"/><path d="M12 7v5"/><path d="M5 17v-3h14v3"/></svg>';
var SVG_GLOBE = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="9"/><path d="M3 12h18"/><path d="M12 3a15 15 0 0 1 0 18a15 15 0 0 1 0-18z"/></svg>';
var SVG_BOX = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="m12 3 8 4.5v9L12 21l-8-4.5v-9z"/><path d="m4 7.5 8 4.5 8-4.5"/><path d="M12 12v9"/></svg>';
var SVG_SWITCH = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M4 8h14"/><path d="m15 5 3 3-3 3"/><path d="M20 16H6"/><path d="m9 13-3 3 3 3"/></svg>';

function iconSpan(svg, cls) {
	var el = E('span', { 'class': cls || '' });
	el.innerHTML = svg;
	return el;
}


function actionCard(title, subtitle, tag, href, svg) {
	return E('a', { 'class': 'btn cbi-button sbe-home-action', 'href': href }, [
		E('div', { 'class': 'sbe-home-action-main' }, [
			iconSpan(svg, 'sbe-home-action-icon'),
			E('div', { 'class': 'sbe-home-action-text' }, [
				E('h2', { 'class': 'sbe-home-action-title' }, title),
				E('div', { 'class': 'sbe-home-action-sub' }, subtitle),
				tag ? E('div', { 'class': 'sbe-home-action-tags' }, [
					E('span', { 'class': 'sbe-home-tag' }, tag)
				]) : ''
			])
		]),
		iconSpan(SVG_ARROW, 'sbe-home-arrow')
	]);
}

function tile(title, svg, onclick) {
	return E('button', {
		'type': 'button',
		'class': 'btn cbi-button sbe-home-tile',
		'click': onclick
	}, [
		iconSpan(svg, 'sbe-home-tile-icon'),
		E('span', {}, title)
	]);
}

/* ---------------- ports ---------------- */

function renderPorts(container, ports) {
	while (container.firstChild)
		container.removeChild(container.firstChild);
	if (!ports || !ports.length) {
		container.appendChild(E('div', { 'class': 'sbe-home-empty' }, _('未检测到网络接口')));
		return;
	}
	ports.forEach(function(p) {
		var up = p.linkState && p.linkState != 'DOWN';
		var ifs = (p.interfaceNames && p.interfaceNames.length) ? ' (' + p.interfaceNames.join(',').toUpperCase() + ')' : '';
		var tip = (p.name || '') + (p.macAddress ? '\nMAC: ' + p.macAddress : '') +
			(p.rx_packets != null ? '\nRX: ' + p.rx_packets + '  TX: ' + p.tx_packets : '');
		container.appendChild(E('div', { 'class': 'sbe-home-port', 'title': tip }, [
			iconSpan(SVG_PORT, 'sbe-home-port-icon' + (up ? '' : ' is-down')),
			E('div', { 'class': 'sbe-home-port-info' }, [
				E('div', { 'class': 'sbe-home-port-name' }, [
					(p.name || '') + ifs,
					up ? '' : E('span', { 'class': 'sbe-home-port-down-tag' }, _('已断开'))
				]),
				E('div', { 'class': 'sbe-home-port-status' }, [
					E('span', { 'class': 'sbe-home-port-state' }, up ? _('已连接') : _('未连接')),
					(up && p.linkSpeed) ? E('span', { 'class': 'sbe-home-port-speed' }, p.linkSpeed) : ''
				])
			])
		]));
	});
}

/* ---------------- ipv4 helpers ---------------- */






/* ---------------- view ---------------- */

return view.extend({
	load: function() {
		S.ensureStyle('/luci-static/resources/sbelite.css', 'sbelite-style');
		S.callHome('net-confirm').catch(function() {});
		return S.callHome('ports').catch(function() { return { ports: [] }; });
	},

	render: function(data) {
		var portBox = E('div', { 'class': 'sbe-home-ports' });
		var ports = (data && data.ports) || [];
		var portsSig = JSON.stringify(ports);
		renderPorts(portBox, ports);

		var timer = null;
		if (window.__sbeHomeTimer) {
			clearInterval(window.__sbeHomeTimer);
			window.__sbeHomeTimer = null;
		}
		timer = setInterval(function() {
			if (document.hidden)
				return;
			S.callHome('ports').then(function(r) {
				var next = (r && r.ports) || [];
				var sig = JSON.stringify(next);
				if (sig === portsSig)
					return;
				portsSig = sig;
				renderPorts(portBox, next);
			}).catch(function() {});
		}, 30000);
		window.__sbeHomeTimer = timer;
		if (window.__sbeHomeUnload)
			window.removeEventListener('beforeunload', window.__sbeHomeUnload);
		window.__sbeHomeUnload = function() {
			if (window.__sbeHomeTimer) {
				clearInterval(window.__sbeHomeTimer);
				window.__sbeHomeTimer = null;
			}
		};
		window.addEventListener('beforeunload', window.__sbeHomeUnload);

		var actions = E('div', { 'class': 'sbe-home-actions' }, [
			actionCard(_('网络向导'), _('网络配置引导'), _('智能配置'), URL_WIZARD, SVG_NAV),
			actionCard(_('局域网设备管理'), _('管理网络中的所有设备'), '', URL_DEVICES, SVG_TOPO),
			actionCard(_('应用商店'), _('百款应用，自由选择'), '', URL_STORE, SVG_STORE)
		]);

		var netSection = E('div', { 'class': 'sbe-home-section' }, [
			E('div', { 'class': 'sbe-home-section-head' }, [
				E('div', { 'class': 'sbe-home-section-title' }, [
					iconSpan(SVG_PORT, 'sbe-home-section-icon'),
					E('h2', {}, _('网络接口状态'))
				]),
				E('a', { 'class': 'btn cbi-button sbe-home-netbtn', 'href': URL_NETWORK }, [
					iconSpan(SVG_GEAR, 'sbe-home-netbtn-icon'),
					E('span', {}, _('配置网络接口'))
				])
			]),
			portBox
		]);

		var config = E('div', { 'class': 'sbe-home-config' }, [
			tile(_('内网配置'), SVG_LAN, HM.openLanModal),
			tile(_('网口配置'), SVG_SWITCH, HM.openPortConfigModal),
			tile(_('DNS配置'), SVG_GLOBE, HM.openDnsModal),
			tile(_('软件源配置'), SVG_BOX, HM.openSoftSourceModal)
		]);

		return E('div', { 'class': 'sbe-home' }, [
			actions,
			netSection,
			config
		]);
	},

	handleSave: null,
	handleSaveApply: null,
	handleReset: null
});
