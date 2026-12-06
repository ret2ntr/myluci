/*
 * SPDX-License-Identifier: GPL-2.0-only
 * Adapted from blogic/glinet-panel-ui, ucode/pages/interfaces.uc.
 * Modified for myluci on 2026-12-05 (interface grouping and presentation).
 */
'use strict';
import { t } from '../lib/i18n.uc';
import { C } from '../lib/console.uc';
import { status_list } from '../lib/status_list.uc';
import { bridge_link, interface_groups, interface_addresses } from '../lib/interface_state.uc';
let ctx, render;
function open_iface(key, name) { return () => ctx.open('interface', {key, name}); }
function update() {
	let nets = ctx.state.iface ?? {}, rows = [];
	for (let key, group in interface_groups(nets)) {
		let bridge = group.bridge, external = bridge && !group.managed;
		let title = external ? group.device : uc(group.managed || group.name);
		let addr = interface_addresses(group, nets).IPv4[0];
		let parts = [], up, tag;
		if (external) {
			if (length(group.names)) push(parts, join(' / ', group.names));
			up = !!(bridge.flags?.up && bridge.link?.carrier);
			let empty = bridge.flags?.up && bridge.link?.carrier === false && bridge.ports && !length(bridge.ports);
			tag = empty ? t('空网桥') : bridge_link(bridge);
			if (!addr && bridge.ports) push(parts, t('%d 个成员端口', length(bridge.ports)));
		} else {
			up = group.managed ? nets[group.managed].up : length(filter(group.names, n => nets[n].up)) > 0;
			tag = up ? t('已连接') : t('未连接');
			if ((bridge || !addr) && group.device) push(parts, group.device);
		}
		if (addr) push(parts, addr);
		push(rows, {key, name:title, detail:join('  ·  ', parts), tag, tone:up ? C.mint : C.muted,
			tap:open_iface(key, title)});
	}
	render(rows);
}
function build(parent, context) {
	ctx = context;
	render = status_list(parent, ctx, t('网络接口'), t('未发现网络接口'));
}
return {needs:['interfaces'], build, enter:update, update};
