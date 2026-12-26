#!/usr/bin/ucode
'use strict';

// AUDIT-F14: QoS qdisc stats parsed from `tc -j -s qdisc show dev` JSON.
// Run via release/tests/run.sh (or with mock_qos first on -L and TEST_QOS_*).

import { parse_qdisc_stats, get_qos_status } from 'sbetoolbox_qos';
import { writefile, readfile } from 'fs';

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

function stats_zero(name, st) {
	eq(name + '.active', st.active, false);
	eq(name + '.game_bytes', st.game_bytes, 0);
	eq(name + '.game_pkts', st.game_pkts, 0);
	eq(name + '.norm_bytes', st.norm_bytes, 0);
	eq(name + '.norm_pkts', st.norm_pkts, 0);
}

// Golden fixture: real `tc -j -s qdisc` field layout (qdisc object top-level
// bytes/packets), plus the captured `tc -j -s qdisc show dev lo` output from
// the build host (tc 6.1.0, 2026-12-26).
let lo_fixture = '[{"kind":"noqueue","handle":"0:","root":true,"refcnt":2,"options":{},"bytes":0,"packets":0,"drops":0,"overlimits":0,"requeues":0,"backlog":0,"qlen":0}]';
let golden = '['
	+ '{"kind":"noqueue","handle":"0:","root":true,"refcnt":2,"options":{},"bytes":0,"packets":0,"drops":0,"overlimits":0,"requeues":0,"backlog":0,"qlen":0},'
	+ '{"kind":"ppehtb","handle":"1:","root":true,"refcnt":2,"options":{},"bytes":100000,"packets":200,"drops":0,"overlimits":0,"requeues":0,"backlog":0,"qlen":0},'
	+ '{"kind":"ppepfifo","handle":"10:","parent":"1:10","refcnt":2,"options":{"limit":64},"bytes":1234,"packets":56,"drops":0,"overlimits":0,"requeues":0,"backlog":0,"qlen":0},'
	+ '{"kind":"ppepfifo","handle":"20:","parent":"1:20","refcnt":2,"options":{"limit":128},"bytes":7890,"packets":12,"drops":0,"overlimits":0,"requeues":0,"backlog":0,"qlen":0}'
	+ ']';

let st = parse_qdisc_stats(golden);
eq('golden active', st.active, true);
eq('golden game_bytes', st.game_bytes, 1234);
eq('golden game_pkts', st.game_pkts, 56);
eq('golden norm_bytes', st.norm_bytes, 7890);
eq('golden norm_pkts', st.norm_pkts, 12);

let golden_arr = json(golden);
let has_nested = false;
for (let q in golden_arr)
	if (q.stats != null) has_nested = true;
ok('golden fixture has top-level stats only', !has_nested);

stats_zero('lo fixture', parse_qdisc_stats(lo_fixture));

let top_wins = parse_qdisc_stats('[{"kind":"ppepfifo","handle":"10:","bytes":111,"packets":22,"stats":{"bytes":999,"packets":88}}]');
eq('top-level bytes precedence', top_wins.game_bytes, 111);
eq('top-level packets precedence', top_wins.game_pkts, 22);

let nested = parse_qdisc_stats('[{"kind":"ppepfifo","handle":"20:","stats":{"bytes":77,"packets":3}}]');
eq('nested fallback bytes', nested.norm_bytes, 77);
eq('nested fallback packets', nested.norm_pkts, 3);
eq('nested fallback active', nested.active, false);

stats_zero('empty string', parse_qdisc_stats(''));
stats_zero('old text format', parse_qdisc_stats('qdisc ppehtb 1: root\nqdisc ppepfifo 10: parent 1:10\n Sent 1234 bytes 56 pkt\nqdisc ppepfifo 20: parent 1:20\n Sent 7890 bytes 12 pkt\n'));
stats_zero('malformed json', parse_qdisc_stats('[{'));
stats_zero('object root', parse_qdisc_stats('{"kind":"ppehtb","handle":"1:","bytes":1,"packets":2}'));
stats_zero('non-object entries', parse_qdisc_stats('[null,1,"x",{"kind":"ppepfifo","handle":"10:"}]'));

let wrong = parse_qdisc_stats('[' 
	+ '{"kind":"htb","handle":"1:","bytes":1,"packets":2},'
	+ '{"kind":"ppehtb","handle":"2:","bytes":1,"packets":2},'
	+ '{"kind":"ppepfifo","handle":"1:","bytes":1,"packets":2},'
	+ '{"kind":"ppepfifo","handle":"30:","bytes":1,"packets":2}'
	+ ']');
stats_zero('wrong kind/handle', wrong);

// Integration: get_qos_status() runs `tc -j -s qdisc show dev <wan>` and maps
// parsed JSON into hw.*.
let json_file = getenv('TEST_QOS_TC_JSON_FILE') || '';
let cmd_log = getenv('TEST_QOS_CMD_LOG') || '';
if (json_file == '' || cmd_log == '') {
	print('FAIL TEST_QOS_TC_JSON_FILE / TEST_QOS_CMD_LOG not set\n');
	exit(1);
}
writefile(json_file, golden);
writefile(cmd_log, '');
let status = get_qos_status();
eq('get_qos_status wan_dev', status.hw.wan_dev, 'eth1');
eq('get_qos_status active', status.hw.active, true);
eq('get_qos_status game_bytes', status.hw.game_bytes, 1234);
eq('get_qos_status game_pkts', status.hw.game_pkts, 56);
eq('get_qos_status norm_bytes', status.hw.norm_bytes, 7890);
eq('get_qos_status norm_pkts', status.hw.norm_pkts, 12);
eq('get_qos_status command', readfile(cmd_log) || '', 'tc -j -s qdisc show dev eth1 2>/dev/null\n');

if (fails == 0) {
	print(`sbetoolbox qos tests: ${total} PASS\n`);
	exit(0);
}
print(`sbetoolbox qos tests: ${fails} FAIL / ${total}\n`);
exit(1);
