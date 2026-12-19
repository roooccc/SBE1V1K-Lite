#!/usr/bin/ucode
'use strict';

// Pure unit tests for the shared SBE1V1K-Lite ucode library.
// Run with: ucode -L package/sbe1v1k-lite-defaults/files/usr/share/ucode release/tests/test_sbelite.uc

import {
	trim, as_list, valid_ipv4, ip4_int, int_ip4, mask_prefix, prefix_mask,
	valid_mask, pool_bounds, parse_json_body,
	soft_find_by_url, soft_current_from_raw, rewrite_url, rewrite_feed_line,
	rewrite_feed_content, parse_leases, parse_arp, is_random_mac,
	line_url, arr_has, sync_token_from_key
} from 'sbelite';

let fails = 0;
let total = 0;

function eq(name, got, want) {
	total++;
	if (type(got) == 'array' || type(want) == 'array' || type(got) == 'object' || type(want) == 'object')
		got = sprintf('%J', got);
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

eq('trim spaces', trim('  abc \n'), 'abc');
eq('trim null', trim(null), '');
let al1 = as_list('x');
eq('as_list scalar', type(al1) == 'array' && length(al1) == 1 && al1[0] == 'x', true);
let al2 = as_list([ 'a', 'b' ]);
eq('as_list array', type(al2) == 'array' && length(al2) == 2 && al2[1] == 'b', true);
ok('arr_has', arr_has([ 'a', 'b' ], 'b') && !arr_has([ 'a' ], 'c'));

eq('valid ipv4', valid_ipv4('192.168.30.1'), true);
eq('invalid ipv4 octet', valid_ipv4('192.168.30.256'), false);
eq('invalid ipv4 short', valid_ipv4('1.2.3'), false);
eq('ip4_int', ip4_int('192.168.30.1'), 3232243201);
eq('int_ip4', int_ip4(3232243201), '192.168.30.1');
eq('mask prefix 24', mask_prefix('255.255.255.0'), 24);
eq('mask prefix 30', mask_prefix('255.255.255.252'), 30);
eq('mask prefix invalid', mask_prefix('255.0.255.0'), -1);
eq('prefix mask 24', prefix_mask(24), '255.255.255.0');
eq('prefix mask 25', prefix_mask(25), '255.255.255.128');
eq('valid_mask', valid_mask('255.255.255.0'), true);
eq('valid_mask rejects 0', valid_mask('0.0.0.0'), false);

let p1 = pool_bounds('192.168.30.1', '255.255.255.0', 100, 150);
eq('pool /24 start', int_ip4(p1.start), '192.168.30.100');
eq('pool /24 end', int_ip4(p1.end), '192.168.30.249');
let p2 = pool_bounds('192.168.30.1', '255.255.255.128', 100, 150);
eq('pool /25 start', int_ip4(p2.start), '192.168.30.100');
eq('pool /25 end capped', int_ip4(p2.end), '192.168.30.126');
eq('pool invalid mask', pool_bounds('192.168.30.1', '255.255.255.255', 100, 150), null);

let jb0 = parse_json_body('');
eq('json body empty', type(jb0) == 'object' && length(jb0) == 0, true);
eq('json body object', parse_json_body('{"a":1}').a, 1);
eq('json body invalid', parse_json_body('not-json'), null);

// software source logic
let src = soft_find_by_url('https://mirrors.tuna.tsinghua.edu.cn/openwrt/releases/24.10.4/packages/x/base');
eq('soft find tuna', src.identity, 'tuna');
eq('soft find default https', soft_find_by_url('https://downloads.openwrt.org/releases/24.10.4/x').identity, 'openwrt');
eq('soft find default http', soft_find_by_url('http://downloads.openwrt.org/releases/x').identity, 'openwrt');
eq('soft find unknown', soft_find_by_url('https://example.com/feeds'), null);

let feed = join('\n', [
	'src/gz sbe_core file:///usr/lib/sbe-core-feed',
	'src/gz openwrt_base https://downloads.openwrt.org/releases/24.10.4/packages/aarch64_cortex-a53/base',
	'src/gz openwrt_luci https://downloads.openwrt.org/releases/24.10.4/packages/aarch64_cortex-a53/luci',
	'# keep comment https://downloads.openwrt.org/x'
]) + '\n';
let base = 'https://mirrors.aliyun.com/openwrt/';
let rewritten = rewrite_feed_content(feed, base);
ok('rewrite keeps file feed', index(rewritten, 'src/gz sbe_core file:///usr/lib/sbe-core-feed') >= 0);
ok('rewrite replaces base', index(rewritten, 'src/gz openwrt_base https://mirrors.aliyun.com/openwrt/releases/24.10.4/packages/aarch64_cortex-a53/base') >= 0);
ok('rewrite replaces luci', index(rewritten, 'src/gz openwrt_luci https://mirrors.aliyun.com/openwrt/releases/24.10.4/packages/aarch64_cortex-a53/luci') >= 0);
ok('rewrite keeps comments', index(rewritten, '# keep comment https://downloads.openwrt.org/x') >= 0);
eq('soft current after rewrite', soft_current_from_raw(rewritten).identity, 'aliyun');
eq('line_url src/gz', line_url('src/gz openwrt_base https://downloads.openwrt.org/x'), 'https://downloads.openwrt.org/x');
eq('line_url plain', line_url('https://mirrors.ustc.edu.cn/openwrt/x'), 'https://mirrors.ustc.edu.cn/openwrt/x');
eq('line_url comment', line_url('# https://example.com'), '');
eq('rewrite unknown host leaves line', rewrite_feed_line('src/gz foo https://example.com/feeds', base), 'src/gz foo https://example.com/feeds');

// lease / arp parsing
let leases = parse_leases('1767225600 aa:bb:cc:dd:ee:ff 192.168.30.10 phone 01:aa:bb:cc:dd:ee:ff\n1767225600 11:22:33:44:55:66 192.168.30.11 * 01:11:22:33:44:55:66\n');
eq('leases ip', leases['aa:bb:cc:dd:ee:ff'].ip, '192.168.30.10');
eq('leases host', leases['aa:bb:cc:dd:ee:ff'].hostname, 'phone');
eq('leases star host', leases['11:22:33:44:55:66'].hostname, '');
let arp = parse_arp('IP address HW type Flags HW address Mask Device\n192.168.30.10 0x1 0x2 AA:BB:CC:DD:EE:FF * br-lan\n192.168.30.11 0x1 0x0 00:00:00:00:00:00 * br-lan\n');
eq('arp ip', arp['aa:bb:cc:dd:ee:ff'].ip, '192.168.30.10');
eq('arp intr', arp['aa:bb:cc:dd:ee:ff'].intr, 'br-lan');
eq('arp skip incomplete', arp['00:00:00:00:00:00'], null);
eq('random mac', is_random_mac('aa:bb:cc:dd:ee:ff'), true);
eq('global mac', is_random_mac('00:11:22:33:44:55'), false);

// sync token: must match sha256("wiro-mesh-sync:" + key)
eq('sync token empty', sync_token_from_key(''), '');
eq('sync token ascii', sync_token_from_key('secret'),
	'6e39068ad5d67f34dfdde586f7ca947727b67d7b29efac554c3a46e1e50b44c3');
eq('sync token utf8', sync_token_from_key('密码'),
	'da6055dc2cabd8139ebf0a2eada9ef38c82baaf152f47b8294de0f2ad123f7a7');
eq('sync token multi-block', sync_token_from_key('0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef'),
	'1afd7e335185f198191aba20526a50d3e233d7f30076276d92adcb296b1a9d59');
eq('sync token long utf8', sync_token_from_key('密码密码密码密码密码密码密码密码密码密码密码密码密码密码密码密码密码密码密码密码'),
	'24248b3a878ded669b7bfb5b8d53dfad78e97009d67743e465636db18bd57f3e');

print(`${total - fails} PASS / ${fails} FAIL (total ${total})\n`);
exit(fails ? 1 : 0);
