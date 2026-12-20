'use strict';

// SBE1V1K-Lite shared ucode facade. Kept as a single import name for the
// callers and tests; implementation lives in sbelite_core/soft/wiro modules.
import * as core from 'sbelite_core';
import * as soft from 'sbelite_soft';
import * as wiro from 'sbelite_wiro';

export const trim = core.trim;
export const as_list = core.as_list;
export const arr_has = core.arr_has;
export const valid_ipv4 = core.valid_ipv4;
export const ip4_int = core.ip4_int;
export const int_ip4 = core.int_ip4;
export const mask_prefix = core.mask_prefix;
export const prefix_mask = core.prefix_mask;
export const valid_mask = core.valid_mask;
export const pool_bounds = core.pool_bounds;
export const pool_range = core.pool_range;
export const parse_json_body = core.parse_json_body;
export const run_cmd = core.run_cmd;
export const spawn_bg = core.spawn_bg;
export const reload_bg = core.reload_bg;
export const bool_true = core.bool_true;
export const bool_true_default = core.bool_true_default;
export const net_rollback_confirm = core.net_rollback_confirm;
export const net_rollback_arm = core.net_rollback_arm;
export const soft_sources = soft.soft_sources;
export const soft_find_by_url = soft.soft_find_by_url;
export const line_url = soft.line_url;
export const soft_current_from_raw = soft.soft_current_from_raw;
export const rewrite_url = soft.rewrite_url;
export const rewrite_feed_line = soft.rewrite_feed_line;
export const rewrite_feed_content = soft.rewrite_feed_content;
export const is_random_mac = wiro.is_random_mac;
export const parse_leases = wiro.parse_leases;
export const parse_arp = wiro.parse_arp;
export const lookup_vendors = wiro.lookup_vendors;
export const sync_token_from_key = wiro.sync_token_from_key;
export const wiro_read_key = wiro.wiro_read_key;
export const wiro_read_aliases = wiro.wiro_read_aliases;
export const fetch_wiro_main = wiro.fetch_wiro_main;
export const wiro_main_devices = wiro.wiro_main_devices;
export const enrich_client_record = wiro.enrich_client_record;
export const enrich_device_list = wiro.enrich_device_list;
export const mesh_peer_allowed = wiro.mesh_peer_allowed;
export const token_matches = wiro.token_matches;
