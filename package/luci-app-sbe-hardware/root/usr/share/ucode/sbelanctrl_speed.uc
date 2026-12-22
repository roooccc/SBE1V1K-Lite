'use strict';

// Shared helper for per-device throughput accounting used by the device
// management page. Rates are computed from nf_conntrack byte counters
// (nf_conntrack_acct=1) sampled at a fixed interval.

export function fmt_rate(bps) {
	let v = int(bps || 0);
	if (v < 0)
		v = 0;
	if (v < 1024)
		return sprintf('%d B/s', v);
	if (v < 1024 * 1024) {
		let t = (v * 10 + 512) / 1024;
		return sprintf('%d.%d KB/s', t / 10, t % 10);
	}
	if (v < 1024 * 1024 * 1024) {
		let t = (v * 10 + 524288) / (1024 * 1024);
		return sprintf('%d.%d MB/s', t / 10, t % 10);
	}
	let t = (v * 10 + 536870912) / (1024 * 1024 * 1024);
	return sprintf('%d.%d GB/s', t / 10, t % 10);
};

function field(tok, prefix) {
	return substr(tok, 0, length(prefix)) == prefix ? substr(tok, length(prefix)) : null;
};

// Parse /proc/net/nf_conntrack into a map keyed by the original 5-tuple.
// Each entry keeps the original source (s1) and reply source (s2) plus the
// cumulative byte counters in both directions.
export function parse_conntrack(text) {
	let flows = {};
	if (!text)
		return flows;
	for (let line in split(text, '\n')) {
		line = trim(line);
		if (line == '')
			continue;
		let toks = split(line, /\s+/);
		if (length(toks) < 6)
			continue;
		let l3 = toks[0];
		if (l3 != 'ipv4' && l3 != 'ipv6')
			continue;
		let proto = toks[2];
		let dir = 0;
		let src = [ '', '' ];
		let dst = [ '', '' ];
		let sport = [ '', '' ];
		let dport = [ '', '' ];
		let bytes = [ 0, 0 ];
		for (let tok in toks) {
			let v;
			if ((v = field(tok, 'src=')) != null) {
				if (dir < 2)
					src[dir] = v;
				dir++;
			}
			else if ((v = field(tok, 'dst=')) != null) {
				if (dir > 0 && dir <= 2)
					dst[dir - 1] = v;
			}
			else if ((v = field(tok, 'sport=')) != null) {
				if (dir > 0 && dir <= 2)
					sport[dir - 1] = v;
			}
			else if ((v = field(tok, 'dport=')) != null) {
				if (dir > 0 && dir <= 2)
					dport[dir - 1] = v;
			}
			else if ((v = field(tok, 'bytes=')) != null) {
				let n = int(v) || 0;
				if (dir == 1)
					bytes[0] = n;
				else if (dir == 2)
					bytes[1] = n;
			}
		}
		if (dir == 0 || src[0] == '')
			continue;
		let key = sprintf('%s|%s|%s|%s|%s|%s|%s|%s|%s|%s',
			l3, proto, src[0], sport[0], dst[0], dport[0],
			src[1], sport[1], dst[1], dport[1]);
		flows[key] = { s1: src[0], s2: src[1], b1: bytes[0], b2: bytes[1] };
	}
	return flows;
};

// Compute per-IPv4 byte/second rates between two conntrack snapshots.
// prev_flows must come from an earlier sample; a null prev_flows suppresses
// the initial burst of lifetime counters.
export function compute_rates(prev_flows, flows, elapsed_ms) {
	let rates = {};
	if (prev_flows == null || !elapsed_ms || elapsed_ms <= 0)
		return rates;
	let totals = {};
	let add = (ip, up, down) => {
		if (!match(ip, /^[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}$/))
			return;
		let e = totals[ip];
		if (!e)
			e = totals[ip] = { up: 0, down: 0 };
		e.up += up;
		e.down += down;
	};
	for (let key, f in flows) {
		let pf = prev_flows[key];
		let d1, d2;
		if (pf) {
			d1 = f.b1 - pf.b1;
			d2 = f.b2 - pf.b2;
			if (d1 < 0)
				d1 = 0;
			if (d2 < 0)
				d2 = 0;
		}
		else {
			d1 = f.b1;
			d2 = f.b2;
		}
		if (f.s1 != '')
			add(f.s1, d1, d2);
		if (f.s2 != '')
			add(f.s2, d2, d1);
	}
	for (let ip, e in totals) {
		rates[ip] = {
			up: int((e.up * 1000 + elapsed_ms / 2) / elapsed_ms),
			down: int((e.down * 1000 + elapsed_ms / 2) / elapsed_ms)
		};
	}
	return rates;
};
