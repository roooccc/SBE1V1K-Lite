#!/usr/bin/ucode
'use strict';

import { fmt_rate, parse_conntrack, compute_rates } from 'sbelanctrl_speed';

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

// format_rate
eq('fmt 0', fmt_rate(0), '0 B/s');
eq('fmt bytes', fmt_rate(512), '512 B/s');
eq('fmt 1KB', fmt_rate(1024), '1.0 KB/s');
eq('fmt 1.5KB', fmt_rate(1536), '1.5 KB/s');
eq('fmt 2KB', fmt_rate(2048), '2.0 KB/s');
eq('fmt 1.5MB', fmt_rate(1572864), '1.5 MB/s');
eq('fmt 1GB', fmt_rate(1073741824), '1.0 GB/s');
eq('fmt negative', fmt_rate(-10), '0 B/s');

let sample = 'ipv4     2 udp      17 77 src=192.168.30.107 dst=36.159.232.47 sport=8567 dport=17909 packets=8 bytes=768 src=36.159.232.47 dst=192.168.2.12 sport=17909 dport=8567 packets=4 bytes=349 [ASSURED] mark=0 zone=0 use=2\n'
	+ 'ipv4     2 tcp      6 39 TIME_WAIT src=192.168.30.141 dst=2.22.242.123 sport=44354 dport=80 packets=6 bytes=509 src=2.22.242.123 dst=192.168.2.12 sport=80 dport=44354 packets=4 bytes=421 [ASSURED] mark=0 zone=0 use=2\n'
	+ 'ipv6    10 udp      17 154 src=fdb1:dd1a:e8b1:0000:75b7:c870:44b8:a99d dst=fdb1:dd1a:e8b1:0000:0000:0000:0000:0001 sport=51020 dport=53 packets=10 bytes=834 src=fdb1:dd1a:e8b1:0000:0000:0000:0000:0001 dst=fdb1:dd1a:e8b1:0000:75b7:c870:44b8:a99d sport=53 dport=51020 packets=10 bytes=1558 [ASSURED] mark=0 zone=0 use=2\n';
let flows = parse_conntrack(sample);
ok('parse has 3 flows', length(keys(flows)) == 3);
let f1, f2, f3;
for (let k, f in flows) {
	if (f.s1 == '192.168.30.107')
		f1 = f;
	else if (f.s1 == '192.168.30.141')
		f2 = f;
	else
		f3 = f;
}
ok('parse ipv4 flow', f1 != null);
eq('flow1 s1', f1.s1, '192.168.30.107');
eq('flow1 b1', f1.b1, 768);
eq('flow1 b2', f1.b2, 349);
eq('flow2 s2', f2.s2, '2.22.242.123');
eq('flow3 ipv6', f3.s1, 'fdb1:dd1a:e8b1:0000:75b7:c870:44b8:a99d');

// compute_rates: deltas between snapshots, both directions plus new flows.
let f1_next = { s1: f1.s1, s2: f1.s2, b1: 1768, b2: 5349 };
let f2_next = { s1: f2.s1, s2: f2.s2, b1: 509, b2: 421 };
let fnew = { s1: '192.168.30.50', s2: '10.0.0.1', b1: 1000, b2: 2000 };
let next = {};
for (let k, f in flows)
	next[k] = f;
// replace the first flow by key lookup
for (let k, f in flows) {
	if (f.s1 == '192.168.30.107')
		next[k] = f1_next;
	else if (f.s1 == '192.168.30.141')
		next[k] = f2_next;
}
next['new'] = fnew;
let rates = compute_rates(flows, next, 2000);
eq('rate phone up', rates['192.168.30.107'].up, 500);
eq('rate phone down', rates['192.168.30.107'].down, 2500);
eq('rate pc up', rates['192.168.30.141'].up, 0);
eq('rate pc down', rates['192.168.30.141'].down, 0);
eq('rate new up', rates['192.168.30.50'].up, 500);
eq('rate new down', rates['192.168.30.50'].down, 1000);
eq('no initial burst', length(keys(compute_rates(null, flows, 2000))), 0);
eq('no zero interval', length(keys(compute_rates(flows, flows, 0))), 0);

print(`sbelanctrl speed: ${total - fails} PASS / ${fails} FAIL (total ${total})\n`);
exit(fails ? 1 : 0);
