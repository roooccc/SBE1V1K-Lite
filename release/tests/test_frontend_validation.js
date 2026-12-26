#!/usr/bin/env node
'use strict';

// Executable front-end validation checks for AUDIT-F5.
// Usage: node release/tests/test_frontend_validation.js <validation.js> <network.js> <common.js>
//
// The first two arguments are the target LuCI feed files (or copies of them
// verified by sha256). We execute the real parseIPv4 / maskToPrefix source from
// those files instead of reimplementing them, then load the repository common.js
// wrapper with minimal stubs and assert its boundary behavior.

const fs = require('fs');

let total = 0;
let fails = 0;

function check(name, cond) {
	total++;
	if (!cond) {
		fails++;
		console.log('FAIL: ' + name);
	}
}

function eq(name, got, want) {
	check(name + ' (got ' + JSON.stringify(got) + ')', got === want);
}

function eqArr(name, got, want) {
	check(name + ' (got ' + JSON.stringify(got) + ')',
		Array.isArray(got) && Array.isArray(want) &&
		got.length === want.length && got.every((v, i) => v === want[i]));
}

function die(msg) {
	console.log('FAIL: ' + msg);
	process.exit(1);
}

const args = process.argv.slice(2);
if (args.length < 3) {
	console.log('usage: node test_frontend_validation.js <validation.js> <network.js> <common.js>');
	process.exit(2);
}
const [validationPath, networkPath, commonPath] = args;

for (const p of [validationPath, networkPath, commonPath]) {
	if (!fs.existsSync(p))
		die('missing input file: ' + p);
}

const validationSrc = fs.readFileSync(validationPath, 'utf8');
const networkSrc = fs.readFileSync(networkPath, 'utf8');
const commonSrc = fs.readFileSync(commonPath, 'utf8');

// --- target LuCI validation.js: load the real ValidatorFactory -------------
check('validation.js exposes parseIPv4 method', /\bparseIPv4\s*\(/.test(validationSrc));
let VF;
try {
	VF = new Function('baseclass', '_', validationSrc)(
		{ extend: o => o },
		s => s
	);
} catch (e) {
	die('cannot load target validation.js: ' + e.message);
}
check('target validation exports parseIPv4', VF && typeof VF.parseIPv4 === 'function');
if (!VF || typeof VF.parseIPv4 !== 'function')
	die('target validation.js has no parseIPv4 export');
const parseIPv4 = VF.parseIPv4;

eqArr("parseIPv4('192.168.30.1')", parseIPv4('192.168.30.1'), [192, 168, 30, 1]);
eq("parseIPv4('999.1.1.1')", parseIPv4('999.1.1.1'), null);
eqArr("parseIPv4('255.0.255.0')", parseIPv4('255.0.255.0'), [255, 0, 255, 0]);
eq("parseIPv4('1.2.3')", parseIPv4('1.2.3'), null);
eqArr("parseIPv4('0.0.0.0')", parseIPv4('0.0.0.0'), [0, 0, 0, 0]);

// --- target LuCI network.js: extract the real maskToPrefix function --------
check('network.js exports maskToPrefix', /\bmaskToPrefix\s*:\s*maskToPrefix\b/.test(networkSrc));
function extractFunction(src, signature) {
	const start = src.indexOf(signature);
	if (start < 0)
		return null;
	let i = src.indexOf('{', start);
	if (i < 0)
		return null;
	const begin = start;
	let depth = 0;
	let quote = null;
	let lineComment = false;
	let blockComment = false;
	for (; i < src.length; i++) {
		const c = src[i];
		const n = src[i + 1];
		if (lineComment) {
			if (c === '\n') lineComment = false;
			continue;
		}
		if (blockComment) {
			if (c === '*' && n === '/') { blockComment = false; i++; }
			continue;
		}
		if (quote) {
			if (c === '\\') { i++; continue; }
			if (c === quote) quote = null;
			continue;
		}
		if (c === '/' && n === '/') { lineComment = true; i++; continue; }
		if (c === '/' && n === '*') { blockComment = true; i++; continue; }
		if (c === '"' || c === "'" || c === '`') { quote = c; continue; }
		if (c === '{') depth++;
		else if (c === '}') {
			depth--;
			if (depth === 0)
				return src.slice(begin, i + 1);
		}
	}
	return null;
}
const maskFnSrc = extractFunction(networkSrc, 'function maskToPrefix(mask, v6) {');
if (!maskFnSrc)
	die('cannot extract maskToPrefix from target network.js');
check('extracted maskToPrefix uses validation.parseIPv4', maskFnSrc.includes('validation.parseIPv4(mask)'));
let maskToPrefix;
try {
	maskToPrefix = new Function('validation', maskFnSrc + '\nreturn maskToPrefix;')({
		parseIPv4: parseIPv4,
		parseIPv6: () => null
	});
} catch (e) {
	die('cannot evaluate extracted maskToPrefix: ' + e.message);
}
check('target network maskToPrefix is callable', typeof maskToPrefix === 'function');
if (typeof maskToPrefix !== 'function')
	die('extracted maskToPrefix is not a function');

eq("maskToPrefix('0.0.0.0')", maskToPrefix('0.0.0.0'), 0);
eq("maskToPrefix('255.0.255.0')", maskToPrefix('255.0.255.0'), null);
eq("maskToPrefix('255.255.255.254')", maskToPrefix('255.255.255.254'), 31);
eq("maskToPrefix('255.255.255.255')", maskToPrefix('255.255.255.255'), 32);
eq("maskToPrefix('255.255.255.252')", maskToPrefix('255.255.255.252'), 30);
eq("maskToPrefix('255.255.255.0')", maskToPrefix('255.255.255.0'), 24);
eq("maskToPrefix('255.255.255.128')", maskToPrefix('255.255.255.128'), 25);

// --- repository common.js wrapper: execute the real module source ----------
let S;
try {
	S = new Function('validation', 'network', 'baseclass', 'fs', 'ui', '_', commonSrc)(
		{ parseIPv4: parseIPv4 },
		{ maskToPrefix: maskToPrefix },
		{ extend: o => o },
		{},
		{},
		s => s
	);
} catch (e) {
	die('cannot load common.js wrapper: ' + e.message);
}
check('common.js exports isIPv4', S && typeof S.isIPv4 === 'function');
check('common.js exports isValidMask', S && typeof S.isValidMask === 'function');
if (!S || typeof S.isIPv4 !== 'function' || typeof S.isValidMask !== 'function')
	die('common.js wrapper exports missing');
for (const removed of ['ip4ToInt', 'intToIp4', 'poolFromConfig', 'poolRange'])
	eq('common.js removed export ' + removed, S[removed], undefined);

const ipFalse = [null, undefined, '', 0, 123, '1.2.3', '999.1.1.1', 'a.b.c.d', '192.168.30.1.5', '   '];
const ipTrue = ['192.168.30.1', '0.0.0.0', '255.255.255.255', ' 192.168.30.1 '];
for (const v of ipFalse)
	eq('isIPv4(' + JSON.stringify(v) + ') false', S.isIPv4(v), false);
for (const v of ipTrue)
	eq('isIPv4(' + JSON.stringify(v) + ') true', S.isIPv4(v), true);

const maskFalse = [null, undefined, '', 0, 123, '0.0.0.0', '255.0.255.0',
	'255.255.255.254', '255.255.255.255', '255.255.255.1', 'not-a-mask', '255.255.255.0.0'];
const maskTrue = ['255.255.255.0', '255.255.255.128', '255.255.255.252',
	'255.255.0.0', ' 255.255.255.0 ', '255.255.255.192'];
for (const v of maskFalse)
	eq('isValidMask(' + JSON.stringify(v) + ') false', S.isValidMask(v), false);
for (const v of maskTrue)
	eq('isValidMask(' + JSON.stringify(v) + ') true', S.isValidMask(v), true);

if (fails === 0) {
	console.log('frontend validation tests: ' + total + ' PASS');
	process.exit(0);
}
console.log('frontend validation tests: ' + (total - fails) + ' PASS / ' + fails + ' FAIL');
process.exit(1);
