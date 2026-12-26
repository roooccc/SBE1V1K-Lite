#!/usr/bin/ucode
'use strict';

import { readfile, writefile, access, unlink, stat, lstat, glob } from 'fs';
import { fetch_mesh_main, sync_token_from_key } from 'sbelite';

let dir = getenv('TEST_MESH_DIR') || '';
if (dir == '') {
	print("TEST_MESH_DIR not set\n");
	exit(1);
}

if (getenv('TEST_MESH_WRITE_FAIL')) {
	let tok = '';
	let threw = false;
	try {
		tok = sync_token_from_key('secret');
	} catch (e) {
		threw = true;
	}
	if (threw || tok !== '') {
		print(sprintf("FAIL: temp write failure must return empty (threw=%s tok=%s)\n", threw, tok));
		exit(1);
	}
	print("PASS temp write failure is fail-closed\n");
	exit(0);
}

if (getenv('TEST_MESH_SHA_FAIL')) {
	let tok = '';
	let threw = false;
	try {
		tok = sync_token_from_key('secret');
	} catch (e) {
		threw = true;
	}
	if (threw || tok !== '') {
		print(sprintf("FAIL: sha256sum failure must return empty (threw=%s tok=%s)\n", threw, tok));
		exit(1);
	}
	print("PASS sha256sum failure is fail-closed\n");
	exit(0);
}

let cache = dir + '/leases.json';
let curl_log = dir + '/curl.log';
let fails = 0;
let total = 0;

function check(name, cond) {
	total++;
	if (!cond) {
		fails++;
		print("FAIL: " + name + "\n");
	}
}

function curl_count() {
	let raw = readfile(curl_log) || '';
	let n = 0;
	for (let line in split(raw, '\n'))
		if (length(line) > 0)
			n++;
	return n;
}

function any_line(path, re) {
	for (let line in split(readfile(path) || '', '\n'))
		if (length(line) > 0 && match(line, re))
			return true;
	return false;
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
check('sha256sum argv has no key', !match(readfile(dir + '/sha-argv.log') || '', /secret|sbe-mesh-sync/));
check('sha256sum stdin has key', match(readfile(dir + '/sha-stdin.log') || '', /sbe-mesh-sync:secret/) != null);
check('no sbe-sha tmp residue', length(glob('/tmp/sbe-sha-*')) == 0);
check('no sbe-hdr tmp residue', length(glob('/tmp/sbe-hdr-*')) == 0);

// 1. Cold cache: returns immediately and refreshes in background.
let r0 = fetch_mesh_main('192.168.30.1', cache, 30, token);
check('cold cache returns object immediately', type(r0) == 'object');
check('background refresh completes',
	wait_for(function() { return access(cache) && !access(cache + '.pending'); }));
check('cold cache spawned one curl', curl_count() == 1);
check('header contains token', index(readfile(dir + '/curl-header.log') || '', 'X-SBE-Token: ' + token) >= 0);
check('curl args contain no token', index(readfile(dir + '/curl-args.log') || '', token) < 0);
check('curl -H reads from proc fd', any_line(dir + '/curl-harg.log', /^@\/proc\/self\/fd\/[0-9]+$/));
check('temp file cleaned', !access(cache + '.tmp'));
check('no sbe-hdr tmp residue after fetch', length(glob('/tmp/sbe-hdr-*')) == 0);
check('failure marker absent', !access(cache + '.fail'));
let r1 = fetch_mesh_main('192.168.30.1', cache, 30, token);
check('cached device parsed', r1['aa:bb:cc:dd:ee:ff'] && r1['aa:bb:cc:dd:ee:ff'].ip == '192.168.30.5');

// 2. Fresh cache: no background work.
fetch_mesh_main('192.168.30.1', cache, 30, token);
check('fresh cache does not refetch', curl_count() == 1);

// 3. Stale cache + upstream failure: returns stale data, records failure, backs off.
writefile(dir + '/fail-mode', '1');
system("touch -d '2 minutes ago' '" + cache + "'");
let r2 = fetch_mesh_main('192.168.30.1', cache, 30, token);
check('stale cache still returns old device',
	r2['aa:bb:cc:dd:ee:ff'] && r2['aa:bb:cc:dd:ee:ff'].ip == '192.168.30.5');
check('failed refresh marker recorded',
	wait_for(function() { return access(cache + '.fail') && !access(cache + '.pending'); }));
check('failed refresh spawned curl', curl_count() == 2);
check('failed refresh temp cleaned', !access(cache + '.tmp'));
fetch_mesh_main('192.168.30.1', cache, 30, token);
check('failure backoff suppresses retry', curl_count() == 2);

// 4. Retry after backoff succeeds and clears the failure marker.
unlink(dir + '/fail-mode');
system("touch -d '2 minutes ago' '" + cache + ".fail'");
fetch_mesh_main('192.168.30.1', cache, 30, token);
check('retry after backoff succeeds',
	wait_for(function() { return !access(cache + '.fail') && !access(cache + '.pending'); }));
check('retry after backoff spawned curl', curl_count() == 3);

// 5. A recent pending marker prevents duplicate in-flight fetches.
system("touch -d '2 minutes ago' '" + cache + "'");
writefile(cache + '.pending', '');
fetch_mesh_main('192.168.30.1', cache, 30, token);
check('pending marker suppresses duplicate spawn', curl_count() == 3);
unlink(cache + '.pending');

// 6. Empty / invalid tokens must not spawn curl or create markers on a stale cache.
let cache_bad = dir + '/leases-badtoken.json';
writefile(cache_bad, '{"devices":{"aa:bb:cc:dd:ee:ff":{"ip":"192.168.30.5"}}}\n');
system("touch -d '2 minutes ago' '" + cache_bad + "'");
unlink(cache_bad + '.pending');
unlink(cache_bad + '.fail');
let bad_st = stat(cache_bad);
check('bad-token cache is stale', bad_st && (time() - bad_st.mtime) > 30);
let count_before_bad = curl_count();
let rb0 = fetch_mesh_main('192.168.30.1', cache_bad, 30, '');
let rb1 = fetch_mesh_main('192.168.30.1', cache_bad, 30, 'not-a-token');
check('empty token returns cached device', rb0['aa:bb:cc:dd:ee:ff'] && rb0['aa:bb:cc:dd:ee:ff'].ip == '192.168.30.5');
check('invalid token returns cached device', rb1['aa:bb:cc:dd:ee:ff'] && rb1['aa:bb:cc:dd:ee:ff'].ip == '192.168.30.5');
check('empty/invalid token no curl', curl_count() == count_before_bad);
check('empty/invalid token leaves no pending', !access(cache_bad + '.pending'));
check('empty/invalid token leaves no fail', !access(cache_bad + '.fail'));
fetch_mesh_main('192.168.30.1', cache_bad, 30, token);
check('valid token positive control spawns curl',
	wait_for(function() { return curl_count() == count_before_bad + 1 && !access(cache_bad + '.pending'); }));

// 7. Header temp-file creation failure: clean pending, mark fail, do not spawn curl.
let cache_null = dir + '/leases-hdr-null.json';
writefile(cache_null, '{"devices":{"aa:bb:cc:dd:ee:ff":{"ip":"192.168.30.5"}}}\n');
system("touch -d '2 minutes ago' '" + cache_null + "'");
unlink(cache_null + '.pending');
unlink(cache_null + '.fail');
let count_null = curl_count();
let mkcalls = 0;
let rn = fetch_mesh_main('192.168.30.1', cache_null, 30, token, {
	mkstemp: () => { mkcalls++; return null; }
});
check('hdr mkstemp failure called once', mkcalls == 1);
check('hdr mkstemp failure returns cached device', rn['aa:bb:cc:dd:ee:ff'] && rn['aa:bb:cc:dd:ee:ff'].ip == '192.168.30.5');
check('hdr mkstemp failure cleans pending', !access(cache_null + '.pending'));
check('hdr mkstemp failure creates fail', access(cache_null + '.fail'));
check('hdr mkstemp failure no curl', curl_count() == count_null);

// 8. Header short-write failure: same cleanup, with refreshed fail marker.
let cache_short = dir + '/leases-hdr-short.json';
writefile(cache_short, '{"devices":{"aa:bb:cc:dd:ee:ff":{"ip":"192.168.30.5"}}}\n');
system("touch -d '2 minutes ago' '" + cache_short + "'");
system("touch -d '2 minutes ago' '" + cache_short + ".fail'");
unlink(cache_short + '.pending');
let old_fail = stat(cache_short + '.fail');
let count_short = curl_count();
let wcalls = 0;
let fakes = {
	write: () => { wcalls++; return 0; },
	flush: () => true,
	fileno: () => 9,
	close: () => {}
};
let rs = fetch_mesh_main('192.168.30.1', cache_short, 30, token, {
	mkstemp: () => fakes
});
check('hdr short write called once', wcalls == 1);
check('hdr short write returns cached device', rs['aa:bb:cc:dd:ee:ff'] && rs['aa:bb:cc:dd:ee:ff'].ip == '192.168.30.5');
check('hdr short write cleans pending', !access(cache_short + '.pending'));
let new_fail = stat(cache_short + '.fail');
check('hdr short write refreshes fail', new_fail && old_fail && new_fail.mtime > old_fail.mtime);
check('hdr short write no curl', curl_count() == count_short);

// 9. Header readback mismatch (write reports full length but fd has no content).
let cache_mismatch = dir + '/leases-hdr-mismatch.json';
writefile(cache_mismatch, '{"devices":{"aa:bb:cc:dd:ee:ff":{"ip":"192.168.30.5"}}}\n');
system("touch -d '2 minutes ago' '" + cache_mismatch + "'");
unlink(cache_mismatch + '.pending');
unlink(cache_mismatch + '.fail');
let count_mismatch = curl_count();
let hwcalls = 0;
let fake_full = {
	write: (s) => { hwcalls++; return length(s); },
	flush: () => true,
	seek: () => true,
	fileno: () => 999,
	close: () => {}
};
let rm = fetch_mesh_main('192.168.30.1', cache_mismatch, 30, token, {
	mkstemp: () => fake_full
});
check('hdr mismatch wrote once', hwcalls == 1);
check('hdr mismatch returns cached device', rm['aa:bb:cc:dd:ee:ff'] && rm['aa:bb:cc:dd:ee:ff'].ip == '192.168.30.5');
check('hdr mismatch cleans pending', !access(cache_mismatch + '.pending'));
check('hdr mismatch creates fail', access(cache_mismatch + '.fail'));
check('hdr mismatch no curl', curl_count() == count_mismatch);

// 10. F9: cache parent directory must be a private 0700 current-uid dir.
let open_dir = dir + '/open';
system("mkdir -p '" + open_dir + "' && chmod 755 '" + open_dir + "'");
let r_open = fetch_mesh_main('192.168.30.1', open_dir + '/leases.json', 30, token);
check('0755 cache parent returns empty', length(keys(r_open)) == 0);
check('0755 cache parent not written', !access(open_dir + '/leases.json') && !access(open_dir + '/leases.json.pending'));

let target_dir = dir + '/target';
system("mkdir -p '" + target_dir + "' && chmod 700 '" + target_dir + "'");
let link_dir = dir + '/linkdir';
system("ln -s '" + target_dir + "' '" + link_dir + "'");
let lst = lstat(link_dir);
check('cache symlink parent is symlink', lst && lst.type == 'link');
let r_link = fetch_mesh_main('192.168.30.1', link_dir + '/leases.json', 30, token);
check('symlink cache parent returns empty', length(keys(r_link)) == 0);
check('symlink cache parent not written', !access(target_dir + '/leases.json') && !access(target_dir + '/leases.json.pending'));

print(`${total - fails} PASS / ${fails} FAIL (total ${total})\n`);
exit(fails ? 1 : 0);
