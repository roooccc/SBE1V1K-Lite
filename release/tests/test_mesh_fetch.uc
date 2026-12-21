#!/usr/bin/ucode
'use strict';

import { readfile, writefile, access, unlink } from 'fs';
import { fetch_mesh_main, sync_token_from_key } from 'sbelite';

let dir = getenv('TEST_MESH_DIR') || '';
if (dir == '') {
	print("TEST_MESH_DIR not set\n");
	exit(1);
}
let cache = dir + '/leases.json';
let wget_log = dir + '/wget.log';
let fails = 0;
let total = 0;

function check(name, cond) {
	total++;
	if (!cond) {
		fails++;
		print("FAIL: " + name + "\n");
	}
}

function wget_count() {
	let raw = readfile(wget_log) || '';
	let n = 0;
	for (let line in split(raw, '\n'))
		if (length(line) > 0)
			n++;
	return n;
}

function wait_for(fn) {
	for (let i = 0; i < 60; i++) {
		if (fn())
			return true;
		system('sleep 0.1');
	}
	return false;
}

let token = sync_token_from_key('secret');
check('token length/hex', length(token) == 64 && match(token, /^[0-9a-f]{64}$/) != null);

// 1. Cold cache: returns immediately and refreshes in background.
let r0 = fetch_mesh_main('192.168.30.1', cache, 30, token);
check('cold cache returns object immediately', type(r0) == 'object');
check('background refresh completes',
	wait_for(function() { return access(cache) && !access(cache + '.pending'); }));
check('cold cache spawned one wget', wget_count() == 1);
check('temp file cleaned', !access(cache + '.tmp'));
check('failure marker absent', !access(cache + '.fail'));
let r1 = fetch_mesh_main('192.168.30.1', cache, 30, token);
check('cached device parsed', r1['aa:bb:cc:dd:ee:ff'] && r1['aa:bb:cc:dd:ee:ff'].ip == '192.168.30.5');

// 2. Fresh cache: no background work.
fetch_mesh_main('192.168.30.1', cache, 30, token);
check('fresh cache does not refetch', wget_count() == 1);

// 3. Stale cache + upstream failure: returns stale data, records failure, backs off.
writefile(dir + '/fail-mode', '1');
system("touch -d '2 minutes ago' '" + cache + "'");
let r2 = fetch_mesh_main('192.168.30.1', cache, 30, token);
check('stale cache still returns old device',
	r2['aa:bb:cc:dd:ee:ff'] && r2['aa:bb:cc:dd:ee:ff'].ip == '192.168.30.5');
check('failed refresh marker recorded',
	wait_for(function() { return access(cache + '.fail') && !access(cache + '.pending'); }));
check('failed refresh spawned wget', wget_count() == 2);
check('failed refresh temp cleaned', !access(cache + '.tmp'));
fetch_mesh_main('192.168.30.1', cache, 30, token);
check('failure backoff suppresses retry', wget_count() == 2);

// 4. Retry after backoff succeeds and clears the failure marker.
unlink(dir + '/fail-mode');
system("touch -d '2 minutes ago' '" + cache + ".fail'");
fetch_mesh_main('192.168.30.1', cache, 30, token);
check('retry after backoff succeeds',
	wait_for(function() { return !access(cache + '.fail') && !access(cache + '.pending'); }));
check('retry after backoff spawned wget', wget_count() == 3);

// 5. A recent pending marker prevents duplicate in-flight fetches.
system("touch -d '2 minutes ago' '" + cache + "'");
writefile(cache + '.pending', '');
fetch_mesh_main('192.168.30.1', cache, 30, token);
check('pending marker suppresses duplicate spawn', wget_count() == 3);
unlink(cache + '.pending');

print(`${total - fails} PASS / ${fails} FAIL (total ${total})\n`);
exit(fails ? 1 : 0);
