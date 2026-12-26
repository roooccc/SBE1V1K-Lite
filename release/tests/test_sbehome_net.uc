#!/usr/bin/ucode
'use strict';

// AUDIT-F15: rewrite_feed_file() uses fs.writefile + fs.rename and reports
// write/rename failures; apply_softsource() maps failures to fail().

import { rewrite_feed_file, apply_softsource } from 'sbehome_net';
import { writefile, readfile, access, mkdir, rmdir, unlink } from 'fs';

let fails = 0;
let total = 0;

function eq(name, got, want) {
	total++;
	if (got !== want) {
		fails++;
		print(`FAIL ${name}: got ${got} want ${want}\n`);
	}
}

function ok(name, cond) {
	total++;
	if (!cond) {
		fails++;
		print(`FAIL ${name}\n`);
	}
}

let work = getenv('TEST_WORK_DIR') || '';
if (work == '') {
	print('FAIL TEST_WORK_DIR is not set\n');
	exit(1);
}

let base = 'https://mirrors.aliyun.com/openwrt/';
let feed_raw = 'src/gz openwrt_core https://downloads.openwrt.org/releases/24.10.4/targets/x/packages\n'
	+ 'src/gz openwrt_luci https://downloads.openwrt.org/releases/24.10.4/packages/aarch64_cortex-a53/luci\n';
let feed_new = 'src/gz openwrt_core https://mirrors.aliyun.com/openwrt/releases/24.10.4/targets/x/packages\n'
	+ 'src/gz openwrt_luci https://mirrors.aliyun.com/openwrt/releases/24.10.4/packages/aarch64_cortex-a53/luci\n';

function rmrf_file(p) {
	try { unlink(p); } catch (e) {}
}
function rmrf_dir(p) {
	try { rmdir(p); } catch (e) {}
}

// success
let ok_path = work + '/distfeeds-ok.conf';
writefile(ok_path, feed_raw);
eq('rewrite success return', rewrite_feed_file(ok_path, base), true);
eq('rewrite success content', readfile(ok_path), feed_new);
ok('rewrite success no tmp file', !access(ok_path + '.sbe-new'));

// empty content: writefile() returns 0 bytes but must still count as success
let empty_path = work + '/distfeeds-empty.conf';
writefile(empty_path, '');
eq('rewrite empty return', rewrite_feed_file(empty_path, base), true);
eq('rewrite empty content', readfile(empty_path), '');
ok('rewrite empty no tmp file', !access(empty_path + '.sbe-new'));

// missing path
eq('rewrite missing path', rewrite_feed_file(work + '/no-such-distfeeds', base), false);

// deterministic write failure: tmp path is a directory
let blocked = work + '/distfeeds-blocked.conf';
writefile(blocked, feed_raw);
mkdir(blocked + '.sbe-new');
let orig = readfile(blocked);
eq('rewrite blocked return', rewrite_feed_file(blocked, base), false);
eq('rewrite blocked keeps original', readfile(blocked), orig);
rmrf_dir(blocked + '.sbe-new');
ok('rewrite blocked cleaned tmp', !access(blocked + '.sbe-new'));

// apply_softsource: success updates both files
let d1 = work + '/apply-dist.conf';
let a1 = work + '/apply-apk.list';
writefile(d1, feed_raw);
writefile(a1, feed_raw);
let res = apply_softsource(base, d1, a1);
eq('apply success code', res.success, 0);
eq('apply dist updated', readfile(d1), feed_new);
eq('apply apk updated', readfile(a1), feed_new);
ok('apply no tmp residue', !access(d1 + '.sbe-new') && !access(a1 + '.sbe-new'));

// apply_softsource: dist failure maps to fail('保存软件源失败')
let d2 = work + '/apply-dist-fail.conf';
let a2 = work + '/apply-apk-nochange.list';
writefile(d2, feed_raw);
writefile(a2, feed_raw);
mkdir(d2 + '.sbe-new');
res = apply_softsource(base, d2, a2);
eq('apply dist fail code', res.success, 1);
eq('apply dist fail error', res.error, '保存软件源失败');
eq('apply dist fail keeps original', readfile(d2), feed_raw);
eq('apply dist fail leaves apk', readfile(a2), feed_raw);
rmrf_dir(d2 + '.sbe-new');

// apply_softsource: apk failure maps to fail('保存软件源失败')
let d3 = work + '/apply-dist-ok2.conf';
let a3 = work + '/apply-apk-fail.list';
writefile(d3, feed_raw);
writefile(a3, feed_raw);
mkdir(a3 + '.sbe-new');
res = apply_softsource(base, d3, a3);
eq('apply apk fail code', res.success, 1);
eq('apply apk fail error', res.error, '保存软件源失败');
eq('apply apk fail keeps apk original', readfile(a3), feed_raw);
rmrf_dir(a3 + '.sbe-new');

// apply_softsource: absent apk path is skipped
let d4 = work + '/apply-dist-only.conf';
writefile(d4, feed_raw);
res = apply_softsource(base, d4, work + '/no-such-apk.list');
eq('apply absent apk code', res.success, 0);
eq('apply absent apk dist updated', readfile(d4), feed_new);

// apply_softsource: empty apk path argument is skipped
let d5 = work + '/apply-dist-blank-apk.conf';
writefile(d5, feed_raw);
res = apply_softsource(base, d5, '');
eq('apply blank apk code', res.success, 0);
eq('apply blank apk dist updated', readfile(d5), feed_new);

rmrf_file(ok_path);
rmrf_file(empty_path);
rmrf_file(blocked);
rmrf_file(d1);
rmrf_file(a1);
rmrf_file(d2);
rmrf_file(a2);
rmrf_file(d3);
rmrf_file(a3);
rmrf_file(d4);
rmrf_file(d5);

if (fails == 0) {
	print(`sbehome net tests: ${total} PASS\n`);
	exit(0);
}
print(`sbehome net tests: ${fails} FAIL / ${total}\n`);
exit(1);
