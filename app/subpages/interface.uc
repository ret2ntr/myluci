/*
 * SPDX-License-Identifier: GPL-2.0-only
 * Adapted from blogic/glinet-panel-ui, ucode/subpages/interface.uc.
 * Modified for myluci on 2026-12-05 (interface details and address presentation).
 */
'use strict';
import { t } from '../lib/i18n.uc';
import { status_list } from '../lib/status_list.uc';
import { bridge_link, interface_groups, interface_addresses } from '../lib/interface_state.uc';
let ctx, key, name, render;
function elapsed(seconds) {
	if (seconds >= 86400) return t('%d 天 %d 小时',int(seconds/86400),int((seconds%86400)/3600));
	return t('%d 小时 %d 分钟',int(seconds/3600),int(seconds%3600/60));
}
function update() {
	let nets = ctx.state.iface ?? {}, groups = interface_groups(nets), group = groups[key];
	// Older callers open this detail page by logical interface name.
	if (!key)
		for (let id, candidate in groups)
			if (candidate.device == name || name in candidate.names) {group = candidate; break;}
	if (!group) {render([]);return;}
	let rows = [], bridge = group.bridge;
	if (bridge) {
		if (group.managed) push(rows, {name:t('网络设备'), detail:group.device});
		push(rows, {name:t('网桥链路'), detail:bridge_link(bridge)});
		let ports = bridge.ports;
		if (ports && !length(ports)) push(rows, {name:t('成员端口'), detail:t('无成员端口')});
		for (let port in sort([...(ports ?? [])])) push(rows, {name:t('成员端口'), detail:port});
	}
	for (let id in group.names) {
		let net = nets[id], status = net.up ? t('已连接') : t('未连接');
		if (!net.up && net.autostart === false) status = t('未启动（手动）');
		if (net.up && net.uptime) status += '  ·  ' + elapsed(net.uptime);
		push(rows, {name:t('逻辑接口 %s', id), detail:status});
	}
	for (let family, addresses in interface_addresses(group, nets)) {
		let seen = {};
		for (let address in addresses) {
			if (!address || seen[address]) continue;
			push(rows, {name:family, detail:address});
			seen[address] = true;
		}
	}
	render(rows);
}
function build(parent, context) {
	ctx = context;
	key = ctx.params?.key;
	name = ctx.params?.name ?? 'wan';
	render = status_list(parent, ctx, key ? name : uc(name), t('接口不可用'));
}
return {needs:['interfaces'], build, enter:update, update};
