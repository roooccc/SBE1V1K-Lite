#!/usr/bin/ucode
'use strict';

// SBE1V1K-Lite native homepage / network-wizard backend dispatcher.
// Command implementations live in the sbehome_* ucode modules under
// /usr/share/ucode; invoked through rpcd fs.exec: sbe-home.uc <command> [json-body]
import { ok, fail } from 'sbehome_common';
import {
	cmd_ports, cmd_lan_get, cmd_lan_pool, cmd_lan_set, cmd_dns_get, cmd_dns_set,
	cmd_softsource_list, cmd_softsource_get, cmd_softsource_set
} from 'sbehome_net';
import {
	cmd_pppoe_get, cmd_pppoe_set, cmd_client_get, cmd_client_set,
	cmd_gateway_set, cmd_wizard_status, cmd_relay_scan
} from 'sbehome_wizard';
import { cmd_portcfg_get, cmd_portcfg_set } from 'sbehome_portcfg';
import { net_rollback_confirm } from 'sbelite_core';

let cmd = ARGV[0] || '';
let body = ARGV[1] || '';
let out;

if (cmd == 'ports')
	out = cmd_ports();
else if (cmd == 'lan-get')
	out = cmd_lan_get();
else if (cmd == 'lan-pool')
	out = cmd_lan_pool(body);
else if (cmd == 'lan-set')
	out = cmd_lan_set(body);
else if (cmd == 'dns-get')
	out = cmd_dns_get();
else if (cmd == 'dns-set')
	out = cmd_dns_set(body);
else if (cmd == 'softsource-list')
	out = cmd_softsource_list();
else if (cmd == 'softsource-get')
	out = cmd_softsource_get();
else if (cmd == 'softsource-set')
	out = cmd_softsource_set(body);
else if (cmd == 'pppoe-get')
	out = cmd_pppoe_get();
else if (cmd == 'pppoe-set')
	out = cmd_pppoe_set(body);
else if (cmd == 'client-get')
	out = cmd_client_get();
else if (cmd == 'client-set')
	out = cmd_client_set(body);
else if (cmd == 'gateway-set')
	out = cmd_gateway_set(body);
else if (cmd == 'wizard-status')
	out = cmd_wizard_status();
else if (cmd == 'relay-scan')
	out = cmd_relay_scan();
else if (cmd == 'net-confirm') {
	net_rollback_confirm();
	out = ok({ confirmed: true });
}
else if (cmd == 'portcfg-get')
	out = cmd_portcfg_get();
else if (cmd == 'portcfg-set')
	out = cmd_portcfg_set(body);
else
	out = fail('unknown command');

print(sprintf('%J\n', out));
