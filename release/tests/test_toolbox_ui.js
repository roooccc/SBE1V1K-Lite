#!/usr/bin/env node
'use strict';

// Behavior checks for toolbox ui.js formatRate() consuming normalized rate
// objects from sbetoolbox_mesh.uc (AUDIT-F7).
// Usage: node release/tests/test_toolbox_ui.js <path/to/ui.js>

const fs = require('fs');

let total = 0;
let fails = 0;

function eq(name, got, want) {
	total++;
	if (got !== want) {
		fails++;
		console.log('FAIL: ' + name + ' (got ' + JSON.stringify(got) + ' want ' + JSON.stringify(want) + ')');
	}
}

function die(msg) {
	console.log('FAIL: ' + msg);
	process.exit(1);
}

const args = process.argv.slice(2);
if (args.length < 1) {
	console.log('usage: node test_toolbox_ui.js <path/to/ui.js>');
	process.exit(2);
}
const uiPath = args[0];
if (!fs.existsSync(uiPath))
	die('missing input file: ' + uiPath);

const src = fs.readFileSync(uiPath, 'utf8');
let ui;
try {
	ui = new Function('baseclass', src)({ extend: o => o });
} catch (e) {
	die('cannot load ui.js: ' + e.message);
}
if (!ui || typeof ui.formatRate !== 'function')
	die('ui.js does not export formatRate');
const formatRate = ui.formatRate;

// Invalid / non-object inputs: old iw text no longer parsed.
eq('null', formatRate(null), '-');
eq('undefined', formatRate(undefined), '-');
eq('empty string', formatRate(''), '-');
eq('number', formatRate(0), '-');
eq('object without rate', formatRate({}), '-');
eq('zero rate', formatRate({ rate: 0, mhz: 80, he: 1 }), '-');
eq('negative rate', formatRate({ rate: -5, mhz: 80, he: 1 }), '-');
eq('null rate', formatRate({ rate: null, mhz: 80, he: 1 }), '-');
eq('legacy iw text string', formatRate('5764.0 MBit/s 320 MHz VHT-MCS 15 EHT-MCS 15'), '-');

// Object inputs emitted by sbetoolbox_mesh.uc rate_obj().
eq('Wi-Fi 7 EHT320',
	formatRate({ rate: 5764000, mhz: 320, mcs: 15, nss: 4, ht: 0, vht: 0, he: 0, eht: 1 }),
	'5.76 Gbps (Wi-Fi 7 · 320MHz)');
eq('Wi-Fi 6 HE80',
	formatRate({ rate: 1201000, mhz: 80, mcs: 11, nss: 2, ht: 0, vht: 0, he: 1, eht: 0 }),
	'1.20 Gbps (Wi-Fi 6 · 80MHz)');
eq('Wi-Fi 5 VHT80',
	formatRate({ rate: 866700, mhz: 80, mcs: 9, nss: 2, ht: 0, vht: 1, he: 0, eht: 0 }),
	'867 Mbps (Wi-Fi 5 · 80MHz)');
eq('HT40 has no generation label',
	formatRate({ rate: 286800, mhz: 40, mcs: 15, nss: 2, ht: 1, vht: 0, he: 0, eht: 0 }),
	'287 Mbps (40MHz)');
eq('rate only',
	formatRate({ rate: 1000000, mhz: 0, ht: 0, vht: 0, he: 0, eht: 0 }),
	'1.00 Gbps');
eq('rate only Mbps',
	formatRate({ rate: 100000, mhz: 0, ht: 0, vht: 0, he: 0, eht: 0 }),
	'100 Mbps');
eq('boundary 999500 stays Mbps',
	formatRate({ rate: 999500, mhz: 0, ht: 0, vht: 0, he: 0, eht: 0 }),
	'1000 Mbps');
eq('boundary 1000000 switches to Gbps',
	formatRate({ rate: 1000000, mhz: 0, ht: 0, vht: 0, he: 0, eht: 0 }),
	'1.00 Gbps');
eq('gen without bandwidth',
	formatRate({ rate: 5764000, mhz: 0, ht: 0, vht: 0, he: 0, eht: 1 }),
	'5.76 Gbps (Wi-Fi 7)');
eq('generation precedence eht > he > vht',
	formatRate({ rate: 1201000, mhz: 80, ht: 0, vht: 1, he: 1, eht: 1 }),
	'1.20 Gbps (Wi-Fi 7 · 80MHz)');
eq('generation precedence he > vht',
	formatRate({ rate: 1201000, mhz: 80, ht: 0, vht: 1, he: 1, eht: 0 }),
	'1.20 Gbps (Wi-Fi 6 · 80MHz)');
eq('mesh MLD tx rate',
	formatRate({ rate: 4324000, mhz: 320, mcs: 14, nss: 3, ht: 0, vht: 0, he: 0, eht: 1 }),
	'4.32 Gbps (Wi-Fi 7 · 320MHz)');

if (fails === 0) {
	console.log('toolbox ui tests: ' + total + ' PASS');
	process.exit(0);
}
console.log('toolbox ui tests: ' + (total - fails) + ' PASS / ' + fails + ' FAIL');
process.exit(1);
