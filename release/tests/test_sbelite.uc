#!/usr/bin/ucode
'use strict';

// Pure unit tests for the shared SBE1V1K-Lite ucode library.
// Run with: ucode -L package/sbe1v1k-lite-defaults/files/usr/share/ucode release/tests/test_sbelite.uc

import {
	trim, as_list, valid_ipv4, ip4_int, int_ip4, mask_prefix, prefix_mask,
	valid_mask, pool_bounds, pool_range, bool_true, bool_true_default,
	parse_json_body, soft_find_by_url, soft_current_from_raw, rewrite_url,
	rewrite_feed_line, rewrite_feed_content, parse_leases, parse_arp,
	is_random_mac, line_url, arr_has, sync_token_from_key,
	enrich_client_record, enrich_device_list, mesh_peer_allowed, token_matches,
	merge_client_sources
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

// merged client sources precedence (local lease/alias > ARP/static > main-router)
let merged = merge_client_sources(
	{ 'aa:bb:cc:dd:ee:ff': { ip: '192.168.30.10', hostname: 'phone' } },
	{ 'aa:bb:cc:dd:ee:ff': { ip: '192.168.30.99', intr: 'br-lan' },
	  '11:22:33:44:55:66': { ip: '192.168.30.11', intr: 'br-lan' },
	  '22:33:44:55:66:77': { ip: '192.168.30.1', intr: 'br-lan' } },
	{ '33:44:55:66:77:88': { ip: '192.168.30.12', host: 'nas' } },
	{ '11:22:33:44:55:66': { ip: '192.168.30.11', host: 'main-name', alias: '主别名', note: 'main-note' } },
	{ 'aa:bb:cc:dd:ee:ff': { alias: '手机', note: 'mine' } },
	{ gw: '192.168.30.1', gw_host: '主路由' }
);
eq('merge lease precedence', merged['aa:bb:cc:dd:ee:ff'].ip, '192.168.30.10');
eq('merge local alias precedence', merged['aa:bb:cc:dd:ee:ff'].alias, '手机');
eq('merge main host fallback', merged['11:22:33:44:55:66'].host, 'main-name');
eq('merge static host', merged['33:44:55:66:77:88'].host, 'nas');
eq('merge gw host', merged['22:33:44:55:66:77'].host, '主路由');
eq('merge invalid mac skipped', merged['not-a-mac'] || null, null);

// sync token: must match sha256("sbe-mesh-sync:" + key)
eq('sync token empty', sync_token_from_key(''), '');
eq('sync token whitespace empty', sync_token_from_key('   '), '');
eq('sync token ascii', sync_token_from_key('secret'),
	'fcd7ae4bcd16cd1cc03dcd6ba46ca96c055aad370ba9bfeb6f2e73d0c6f33f13');
eq('sync token trims key', sync_token_from_key(' secret '),
	'fcd7ae4bcd16cd1cc03dcd6ba46ca96c055aad370ba9bfeb6f2e73d0c6f33f13');
eq('sync token utf8', sync_token_from_key('密码'),
	'249e3bf59b9a9515311a4b4bb3c08a029b6ead1c4057b105f51b953af17b8868');
eq('sync token multi-block', sync_token_from_key('0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef'),
	'921b15f6b1df2d32171b8ebcd0cb67d4092ae7c743ea6c05011fd2b04368d49f');
eq('sync token long utf8', sync_token_from_key('密码密码密码密码密码密码密码密码密码密码密码密码密码密码密码密码密码密码密码密码'),
	'68d80f7eaf94361e46bf2df5010a6b15740386b0c257d4dbcb41e0d5eb2259dc');

// pool_range (shared by homepage JS/ucode)
let pr1 = pool_range('192.168.30.1', '255.255.255.0', '192.168.30.100', '192.168.30.249');
eq('pool_range /24 offset', pr1.startOffset, 100);
eq('pool_range /24 limit', pr1.limit, 150);
eq('pool_range rejects network start', pool_range('192.168.30.1', '255.255.255.0', '192.168.30.0', '192.168.30.9'), null);
eq('pool_range rejects broadcast end', pool_range('192.168.30.1', '255.255.255.0', '192.168.30.100', '192.168.30.255'), null);
eq('pool_range rejects inverted', pool_range('192.168.30.1', '255.255.255.0', '192.168.30.120', '192.168.30.100'), null);
eq('pool_range rejects bad ip', pool_range('192.168.30.300', '255.255.255.0', '192.168.30.100', '192.168.30.120'), null);

// bool helpers
eq('bool_true true', bool_true(true), true);
eq('bool_true 1', bool_true(1), true);
eq('bool_true string 1', bool_true('1'), true);
eq('bool_true string true', bool_true('true'), true);
eq('bool_true 0', bool_true(0), false);
eq('bool_true false', bool_true(false), false);
eq('bool_true_default null', bool_true_default(null, true), true);
eq('bool_true_default false', bool_true_default(false, true), false);

// client/device enrichment shared logic
let al = { 'aa:bb:cc:dd:ee:ff': { alias: '客厅电视', note: 'living' } };
let md = {
	'aa:bb:cc:dd:ee:ff': { ip: '192.168.30.20', host: 'tv', alias: 'main-tv', note: 'm' },
	'11:22:33:44:55:66': { ip: '192.168.30.21', host: 'phone', alias: '', note: '' }
};
let vend = { 'aa:bb:cc:dd:ee:ff': 'Xiaomi', '11:22:33:44:55:66': 'Apple' };
let c1 = { mac: 'AA:BB:CC:DD:EE:FF', hostname: 'old', vendor: '' };
enrich_client_record(c1, al, md, vend, '', { fill_meta: true, unknown_hostname: true });
eq('enrich alias wins', c1.hostname, '客厅电视');
eq('enrich ip from main', c1.ip, '192.168.30.20');
eq('enrich note', c1.note, 'living');
eq('enrich vendor', c1.vendor, 'Xiaomi');
eq('enrich device_name raw host', c1.device_name, 'old');
let c2 = { mac: '11:22:33:44:55:66', hostname: '', vendor: '' };
enrich_client_record(c2, {}, {}, vend, '', { fill_meta: true, unknown_hostname: true });
eq('enrich vendor fallback', c2.hostname, 'Apple');
let c3 = { mac: '22:33:44:55:66:77', hostname: '', vendor: '' };
enrich_client_record(c3, {}, {}, {}, '', { fill_meta: true, unknown_hostname: true });
eq('enrich unknown fallback', c3.hostname, '未知设备');
let dl = { result: { devices: [
	{ mac: 'aa:bb:cc:dd:ee:ff', ip: '192.168.30.20', hostname: 'old', vendor: '' },
	{ mac: '11:22:33:44:55:66', ip: '192.168.30.21', hostname: '*', vendor: '' }
] } };
enrich_device_list(dl, al, md, '192.168.30.1');
eq('enrich_device_list alias', dl.result.devices[0].hostname, '客厅电视');
eq('enrich_device_list main host', dl.result.devices[1].hostname, 'phone');

// mesh sync peers/token helpers
eq('mesh peer LAN v4', mesh_peer_allowed('192.168.30.10'), true);
eq('mesh peer 10/8', mesh_peer_allowed('10.1.2.3'), true);
eq('mesh peer 172.16', mesh_peer_allowed('172.20.1.1'), true);
eq('mesh peer 172.32 rejected', mesh_peer_allowed('172.32.1.1'), false);
eq('mesh peer mapped v4', mesh_peer_allowed('::ffff:192.168.30.10'), true);
eq('mesh peer public rejected', mesh_peer_allowed('8.8.8.8'), false);
eq('mesh peer empty allowed', mesh_peer_allowed(''), true);
eq('token match', token_matches('abcdef0123', 'abcdef0123'), true);
eq('token case-insensitive', token_matches('ABCDEF0123', 'abcdef0123'), true);
eq('token mismatch', token_matches('abcdef0124', 'abcdef0123'), false);
eq('token length mismatch', token_matches('abc', 'abcd'), false);
eq('token empty rejected', token_matches('', ''), false);

print(`${total - fails} PASS / ${fails} FAIL (total ${total})\n`);
exit(fails ? 1 : 0);
