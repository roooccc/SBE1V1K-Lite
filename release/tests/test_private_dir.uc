#!/usr/bin/ucode
'use strict';

// AUDIT-F9: private runtime dir helper, rollback arm/confirm/restore tests.
// Run via release/tests/test_private_dir.sh on a POSIX host (build machine).
import { lstat, readfile, writefile, access } from 'fs';
import {
	sbe_run_dir, private_dir_ok, ensure_private_dir,
	net_rollback_confirm, net_rollback_arm, rollback_restore_body
} from 'sbelite_core';

let dir = getenv('TEST_PRIVATE_DIR') || '';
let run = getenv('SBE_RUN_DIR') || '';
if (dir == '' || run == '') {
	print("TEST_PRIVATE_DIR and SBE_RUN_DIR must be set\n");
	exit(1);
}

let fails = 0;
let total = 0;
function ok(name, cond) {
	total++;
	if (!cond) {
		fails++;
		print(`FAIL ${name}\n`);
	}
}
function eq(name, got, want) {
	ok(name + ' (got ' + sprintf('%J', got) + ' want ' + sprintf('%J', want) + ')', got == want);
}
function mode_perm(path) {
	let st = lstat(path);
	return st ? (st.mode & 511) : -1;
}
function sh(cmd) {
	return system(cmd);
}
function marker_intact(path, want) {
	return access(path) && trim(readfile(path) || '') == want;
}
function rimraf(path) {
	sh(sprintf("rm -rf '%s'", path));
}

let rb = run + '/net-rollback';
let cfg = dir + '/config';
let marker = dir + '/marker';
let restored = dir + '/restored';

if (getenv('TEST_OWNER_MISMATCH') == '1') {
	// Wrapper runs this mode with a fake `id -u` returning 12345 while the
	// real 0700 dirs are owned by the test user: owner check must fail closed.
	ok('owner mismatch: private_dir_ok false', !private_dir_ok(run));
	ok('owner mismatch: ensure_private_dir false', !ensure_private_dir(run));
	eq('owner mismatch: restore body not executed', sh(rollback_restore_body(rb, sprintf("touch '%s'", restored), '', { test_silent: true })), 0);
	ok('owner mismatch: restored file not created', !access(restored));
	print(`private dir tests: ${total - fails} PASS / ${fails} FAIL (total ${total})\n`);
	exit(fails ? 1 : 0);
}

// ---- sbe_run_dir / private_dir_ok / ensure_private_dir ---------------------
eq('sbe_run_dir uses env', sbe_run_dir(), run);
ok('run dir initially missing', !private_dir_ok(run));
ok('ensure_private_dir creates base', ensure_private_dir(run));
ok('private_dir_ok base true', private_dir_ok(run));
eq('base mode 0700', mode_perm(run), 448);
ok('ensure_private_dir idempotent', ensure_private_dir(run));
ok('missing parent refused', !ensure_private_dir(dir + '/no-parent/child'));

// pre-planted symlink must be rejected untouched
let target = dir + '/rb-target';
sh(sprintf("mkdir '%s' && printf 'keep' > '%s/marker'", target, target));
sh(sprintf("ln -s '%s' '%s/link-dir'", target, dir));
let linkdir = dir + '/link-dir';
let lst = lstat(linkdir);
ok('link-dir is symlink', lst && lst.type == 'link');
ok('private_dir_ok rejects symlink', !private_dir_ok(linkdir));
ok('ensure_private_dir rejects symlink', !ensure_private_dir(linkdir));
ok('symlink target marker intact', marker_intact(target + '/marker', 'keep'));

// pre-planted file
let plain = dir + '/plain-file';
writefile(plain, 'keep-file\n');
ok('private_dir_ok rejects file', !private_dir_ok(plain));
ok('ensure_private_dir rejects file', !ensure_private_dir(plain));
eq('file content intact', readfile(plain), 'keep-file\n');

// wrong mode 0755
let d755 = dir + '/dir-755';
sh(sprintf("mkdir '%s' && chmod 755 '%s'", d755, d755));
ok('private_dir_ok rejects 0755', !private_dir_ok(d755));
ok('ensure_private_dir rejects 0755', !ensure_private_dir(d755));

// invalid path forms
ok('private_dir_ok rejects dotdot', !private_dir_ok(run + '/../x'));
ok('private_dir_ok rejects quote', !private_dir_ok(run + "'"));
ok('ensure_private_dir rejects dotdot', !ensure_private_dir(run + '/../x'));

// parent must be a real directory, not a symlink
let parent_link = dir + '/parent-link';
sh(sprintf("ln -s '%s' '%s'", target, parent_link));
ok('ensure_private_dir rejects symlink parent', !ensure_private_dir(parent_link + '/sub'));
ok('symlink parent subdir not created', !access(target + '/sub'));

// ---- rollback confirm ------------------------------------------------------
if (access(rb)) rimraf(rb);
sh(sprintf("ln -s '%s' '%s'", target, rb));
ok('confirm refuses symlink dir', !net_rollback_confirm());
ok('confirm symlink target intact', marker_intact(target + '/marker', 'keep'));

sh(sprintf("rm -f '%s'", rb));
writefile(rb, 'keep-rb\n');
ok('confirm refuses file', !net_rollback_confirm());
eq('confirm file intact', readfile(rb), 'keep-rb\n');
sh(sprintf("rm -f '%s'", rb));

ok('ensure rollback dir', ensure_private_dir(rb));
writefile(rb + '/pid', '999999\n');
writefile(rb + '/dummy', 'x');
ok('confirm accepts safe dir', net_rollback_confirm());
ok('confirm removes safe dir', !access(rb));

// ---- rollback arm negative + positive -------------------------------------
sh(sprintf("mkdir -p '%s' && printf 'test-config\\n' > '%s/network'", cfg, cfg));
if (access(rb)) rimraf(rb);
sh(sprintf("ln -s '%s' '%s'", target, rb));
ok('arm refuses symlink dir', !net_rollback_arm([ 'network' ], 90, null, { config_dir: cfg }));
ok('arm symlink target intact', marker_intact(target + '/marker', 'keep'));
ok('arm symlink no pid', !access(target + '/pid'));

sh(sprintf("rm -f '%s'", rb));
writefile(rb, 'keep-rb\n');
ok('arm refuses file', !net_rollback_arm([ 'network' ], 90, null, { config_dir: cfg }));
eq('arm file intact', readfile(rb), 'keep-rb\n');
sh(sprintf("rm -f '%s'", rb));

sh(sprintf("mkdir -p '%s' && chmod 755 '%s'", rb, rb));
ok('arm refuses 755 dir', !net_rollback_arm([ 'network' ], 90, null, { config_dir: cfg }));
ok('arm 755 dir no pid', !access(rb + '/pid'));
rimraf(rb);

ok('arm refuses bad config_dir', !net_rollback_arm([ 'network' ], 90, null, { config_dir: cfg + "'/x" }));
ok('arm refuses dotdot config_dir', !net_rollback_arm([ 'network' ], 90, null, { config_dir: dir + '/../config' }));

ok('arm safe dir succeeds', net_rollback_arm([ 'network' ], 90, null, { config_dir: cfg }));
ok('arm rollback dir private 0700', private_dir_ok(rb) && mode_perm(rb) == 448);
eq('arm backup content', readfile(rb + '/network'), 'test-config\n');
let apid = trim(readfile(rb + '/pid') || '');
ok('arm pid numeric', match(apid, /^[0-9]+$/) != null);
eq('arm pid mode 0600', mode_perm(rb + '/pid'), 384);
ok('arm confirm cleans', net_rollback_confirm() && !access(rb));

// ---- rollback_restore_body validation -------------------------------------
let rest_cmd = sprintf("cp -f '%s/network' '%s'", rb, restored);
if (access(restored)) sh(sprintf("rm -f '%s'", restored));
sh(sprintf("rm -f '%s'", rb));
sh(sprintf("ln -s '%s' '%s'", target, rb));
ok('restore body runs', sh(rollback_restore_body(rb, rest_cmd, '', { test_silent: true })) == 0);
ok('restore refuses symlink dir', !access(restored));
ok('restore symlink marker intact', marker_intact(target + '/marker', 'keep'));
sh(sprintf("rm -f '%s'", rb));

sh(sprintf("mkdir -p '%s' && printf 'backup\\n' > '%s/network' && chmod 755 '%s'", rb, rb, rb));
ok('restore 755 body runs', sh(rollback_restore_body(rb, rest_cmd, '', { test_silent: true })) == 0);
ok('restore refuses 755 dir', !access(restored));
rimraf(rb);

// opts injection fields must be ignored and never spliced into the body.
ok('ensure restore dir', ensure_private_dir(rb));
writefile(rb + '/network', 'backup\n');
let evil1 = dir + '/evil1';
let evil2 = dir + '/evil2';
let evil3 = dir + '/evil3';
let evil_body = rollback_restore_body(rb, rest_cmd, '', {
	test_silent: true,
	reload_cmd: sprintf("touch '%s'", evil1),
	logger_cmd: sprintf("touch '%s'", evil2),
	sleep_cmd: sprintf("touch '%s'", evil3)
});
ok('opts injection not in body', index(evil_body, 'evil') < 0 && index(evil_body, 'touch') < 0);
sh(evil_body);
ok('opts injection not executed', !access(evil1) && !access(evil2) && !access(evil3));
eq('restore positive restored backup', readfile(restored), 'backup\n');
ok('restore positive removes dir', !access(rb));

// clean helper artifacts and print
sh(sprintf("rm -f '%s' '%s'", restored, marker));
print(`private dir tests: ${total - fails} PASS / ${fails} FAIL (total ${total})\n`);
exit(fails ? 1 : 0);
