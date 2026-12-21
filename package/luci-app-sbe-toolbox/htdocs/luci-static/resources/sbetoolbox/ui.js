'use strict';
'require baseclass';

function injectStyle() {
	if (document.getElementById('sbe-ui-style'))
		return;
	var link = document.createElement('link');
	link.id = 'sbe-ui-style';
	link.rel = 'stylesheet';
	link.href = '/luci-static/resources/sbetoolbox/ui.css';
	document.head.appendChild(link);
}

function pill(text, tone) {
	return E('span', { 'class': 'sbe-pill', 'data-tone': tone || 'muted' }, text);
}

function signalInfo(rssi) {
	if (rssi == null || rssi === 0)
		return { text: _('未知'), tone: 'muted' };
	if (rssi >= -60)
		return { text: _('极佳') + ' (' + rssi + ' dBm)', tone: 'ok' };
	if (rssi >= -72)
		return { text: _('良好') + ' (' + rssi + ' dBm)', tone: 'info' };
	if (rssi >= -80)
		return { text: _('较弱') + ' (' + rssi + ' dBm)', tone: 'warn' };
	return { text: _('很弱') + ' (' + rssi + ' dBm)', tone: 'crit' };
}

function formatRate(raw) {
	if (!raw) return '-';
	var m = String(raw).match(/([\d.]+)\s*MBit\/s/i);
	if (!m) return raw;
	var mbps = parseFloat(m[1]);
	var speed = mbps >= 1000 ? (mbps / 1000).toFixed(2) + ' Gbps' : Math.round(mbps) + ' Mbps';
	var gen = '';
	if (/EHT-MCS/i.test(raw)) gen = 'Wi-Fi 7';
	else if (/HE-MCS/i.test(raw)) gen = 'Wi-Fi 6';
	else if (/VHT-MCS/i.test(raw)) gen = 'Wi-Fi 5';
	var bw = String(raw).match(/(\d+MHz)/i);
	var extra = [];
	if (gen) extra.push(gen);
	if (bw) extra.push(bw[1]);
	return extra.length ? (speed + ' (' + extra.join(' · ') + ')') : speed;
}

function formatDateCN(mmYYYY) {
	var m = String(mmYYYY || '').match(/^(\d{1,2})\/(\d{4})$/);
	if (m) return m[2] + ' ' + _('年') + ' ' + m[1] + ' ' + _('月');
	return mmYYYY || '-';
}

function sameLabel(a, b) {
	return String(a || '').replace(/\s+/g, '').toLowerCase() === String(b || '').replace(/\s+/g, '').toLowerCase();
}

return baseclass.extend({
	injectStyle: injectStyle,
	pill: pill,
	signalInfo: signalInfo,
	formatRate: formatRate,
	formatDateCN: formatDateCN,
	sameLabel: sameLabel
});
