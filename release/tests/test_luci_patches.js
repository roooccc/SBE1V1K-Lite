#!/usr/bin/env node
'use strict';

// AUDIT-F8 behavior checks for the readable luci wireless patches.
// Extracts the new helper functions and add_dependency_permutations() from the
// new side of the 0004 unified diff hunks and evaluates them in a sandbox.
// Usage: node release/tests/test_luci_patches.js

const fs = require('fs');
const path = require('path');
const vm = require('vm');

let total = 0;
let fails = 0;

function eq(name, got, want) {
	total++;
	if (got !== want) {
		fails++;
		console.log('FAIL: ' + name + ' (got ' + JSON.stringify(got) + ' want ' + JSON.stringify(want) + ')');
	}
}

function ok(name, cond) {
	total++;
	if (!cond) {
		fails++;
		console.log('FAIL: ' + name);
	}
}

function die(msg) {
	console.log('FAIL: ' + msg);
	process.exit(1);
}

const root = path.resolve(__dirname, '..', '..');
const patchPath = path.join(root, 'release', 'patches', 'feeds', 'luci',
	'0004-sbe-wireless-ui-and-menu-cache.patch');
if (!fs.existsSync(patchPath))
	die('missing patch: ' + patchPath);
const patch = fs.readFileSync(patchPath, 'utf8').replace(/\r\n/g, '\n');
if (patch.includes('\r'))
	die('patch contains CR line endings');

// Reconstruct the new side of every hunk (context ' ' and added '+' lines).
const hunkTexts = [];
let cur = null;
for (const line of patch.split('\n')) {
	if (line.startsWith('@@ ')) {
		if (cur) hunkTexts.push(cur.join('\n'));
		cur = [];
		continue;
	}
	if (cur === null)
		continue;
	if (line.startsWith('diff --git ') || line.startsWith('--- ') || line.startsWith('+++ ')) {
		hunkTexts.push(cur.join('\n'));
		cur = null;
		continue;
	}
	if (line.startsWith(' ') || line.startsWith('+'))
		cur.push(line.slice(1));
	else if (line.startsWith('-') || line.startsWith('\\'))
		continue;
	else if (line === '') {
		// trailing split newline
	} else {
		die('unexpected diff line: ' + JSON.stringify(line.slice(0, 60)));
	}
}
if (cur && cur.length) hunkTexts.push(cur.join('\n'));
const newSide = hunkTexts.join('\n');

function extractFunction(name) {
	const marker = 'function ' + name + '(';
	const start = newSide.indexOf(marker);
	if (start < 0)
		die('function not found in patch new side: ' + name);
	const open = newSide.indexOf('{', start);
	if (open < 0)
		die('opening brace not found: ' + name);
	let depth = 0;
	let inStr = null;
	for (let i = open; i < newSide.length; i++) {
		const c = newSide[i];
		if (inStr) {
			if (c === '\\') { i++; continue; }
			if (c === inStr) inStr = null;
			continue;
		}
		if (c === "'" || c === '"' || c === '`') { inStr = c; continue; }
		if (c === '/' && newSide[i + 1] === '/') {
			while (i < newSide.length && newSide[i] !== '\n') i++;
			continue;
		}
		if (c === '/' && newSide[i + 1] === '*') {
			i += 2;
			while (i < newSide.length && !(newSide[i] === '*' && newSide[i + 1] === '/')) i++;
			i++;
			continue;
		}
		if (c === '{') depth++;
		else if (c === '}') {
			depth--;
			if (depth === 0)
				return newSide.slice(start, i + 1);
		}
	}
	die('unterminated function: ' + name);
}

const names = [
	'add_dependency_permutations',
	'get_radio_band_label',
	'get_radio_short_label',
	'get_radio_display_name'
];
const funcs = names.map(extractFunction);

const uciState = {};
const sandbox = {
	uci: {
		get: function(cfg, sid, opt) {
			return uciState[cfg + '|' + sid + '|' + opt];
		}
	},
	_: function(s) { return s; }
};
const code = `
String.prototype.format = function() {
	let i = 0, args = arguments;
	return this.replace(/%s/g, function() { return String(args[i++]); });
};
${funcs.join('\n\n')}
({
	add_dependency_permutations: add_dependency_permutations,
	get_radio_band_label: get_radio_band_label,
	get_radio_short_label: get_radio_short_label,
	get_radio_display_name: get_radio_display_name
});
`;
let api;
try {
	api = vm.runInNewContext(code, sandbox, { timeout: 1000 });
} catch (e) {
	die('cannot evaluate extracted functions: ' + e.message);
}

function radio(name) {
	return { getName: function() { return name; } };
}
function setup(uciBand, channels, sid) {
	for (const k of Object.keys(uciState))
		delete uciState[k];
	const id = sid || 'radio0';
	if (uciBand !== undefined)
		uciState['wireless|' + id + '|band'] = uciBand;
	if (channels !== undefined)
		uciState['wireless|' + id + '|channels'] = channels;
	return radio(id);
}

// ---- add_dependency_permutations(): undefined / array holes skipped --------
{
	const calls = [];
	const o = { depends: function(d) { calls.push(d); } };
	api.add_dependency_permutations(o, {
		mode: [ 'ap', 'ap-wds' ],
		encryption: [ 'wpa2', undefined, 'wpa3', 'wpa3-mixed', 'wpa3-192' ]
	});
	eq('undefined encryption skipped: call count', calls.length, 8);
	ok('no call has undefined encryption', calls.every(function(d) {
		for (const k of Object.keys(d))
			if (d[k] === undefined)
				return false;
		return true;
	}));
	eq('mode count ap', calls.filter(function(d) { return d.mode === 'ap'; }).length, 4);
	eq('mode count ap-wds', calls.filter(function(d) { return d.mode === 'ap-wds'; }).length, 4);
	eq('encryption values', Array.from(new Set(calls.map(function(d) { return d.encryption; }))).sort().join(','),
		[ 'wpa2', 'wpa3', 'wpa3-mixed', 'wpa3-192' ].sort().join(','));
}
{
	// The exact fixed ieee80211r dependency line from the patch.
	const calls = [];
	api.add_dependency_permutations({ depends: function(d) { calls.push(d); } }, {
		mode: [ 'ap', 'ap-wds' ],
		encryption: [ 'wpa2', 'wpa3', 'wpa3-mixed', 'wpa3-192' ]
	});
	eq('ieee80211r fixed list call count', calls.length, 8);
	ok('ieee80211r fixed list no undefined', calls.every(function(d) { return d.encryption !== undefined; }));
}
{
	const calls = [];
	api.add_dependency_permutations({ depends: function(d) { calls.push(d); } }, {
		mode: [ 'ap' ],
		encryption: [ undefined, undefined ]
	});
	eq('all-undefined list yields no depends()', calls.length, 0);
}
{
	const calls = [];
	api.add_dependency_permutations({ depends: function(d) { calls.push(d); } }, {
		mode: [ 'ap' ],
		encryption: 'not-an-array',
		ppsk: [ '1' ]
	});
	eq('non-array list ignored', calls.length, 1);
	eq('non-array list result', JSON.stringify(calls[0]), JSON.stringify({ mode: 'ap', ppsk: '1' }));
}
{
	const calls = [];
	api.add_dependency_permutations({ depends: function(d) { calls.push(d); } }, {
		mode: [ 'sta' ],
		encryption: [ 'psk2', 'sae' ]
	});
	eq('normal permutations unaffected', calls.length, 2);
}

// ---- radio band label helpers ----------------------------------------------
eq('band 2g', api.get_radio_band_label(setup('2g')), '2.4G');
eq('band 5g', api.get_radio_band_label(setup('5g')), '5G');
eq('band 6g', api.get_radio_band_label(setup('6g')), '6G');
eq('channels 1-11', api.get_radio_band_label(setup(undefined, '1-11')), '2.4G');
eq('channels 36-165', api.get_radio_band_label(setup(undefined, '36-165')), '5G');
eq('channels 36-177', api.get_radio_band_label(setup(undefined, '36-177')), '5G');
eq('channels 1-233', api.get_radio_band_label(setup(undefined, '1-233')), '6G');
eq('no band/channels', api.get_radio_band_label(setup(undefined, undefined)), null);
eq('empty channels', api.get_radio_band_label(setup(undefined, '')), null);
eq('unparsable channels', api.get_radio_band_label(setup(undefined, 'auto')), null);

eq('short label uses band', api.get_radio_short_label(setup('5g', undefined, 'phy1-ap0')), '5G');
eq('short label falls back to name', api.get_radio_short_label(setup(undefined, undefined, 'phy2-ap0')), 'phy2-ap0');
eq('display name uses band', api.get_radio_display_name(setup('6g')), '6G Wi-Fi');
eq('display name 2.4G', api.get_radio_display_name(setup('2g')), '2.4G Wi-Fi');
eq('display name falls back to Wireless', api.get_radio_display_name(setup(undefined, undefined)), 'Wireless');

if (fails === 0) {
	console.log('luci patch tests: ' + total + ' PASS');
	process.exit(0);
}
console.log('luci patch tests: ' + (total - fails) + ' PASS / ' + fails + ' FAIL');
process.exit(1);
