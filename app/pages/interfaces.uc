/*
 * SPDX-License-Identifier: GPL-2.0-only
 * Adapted from blogic/glinet-panel-ui, ucode/pages/interfaces.uc.
 * Modified for myluci on 2026-12-05 (interface grouping and presentation).
 */
'use strict';
import { t } from '../lib/i18n.uc';
import { C } from '../lib/console.uc';
import { status_list } from '../lib/status_list.uc';
let ctx, render;
function grouped(name, networks) {
	for (let suffix in ['6','_4','_6']) {
		let size = length(name)-length(suffix);
		if (size > 0 && substr(name,size) == suffix && networks[substr(name,0,size)]) return true;
	}
	return false;
}
function open_iface(name) { return () => ctx.open('interface',{name}); }
function update() {
	let nets = ctx.state.iface ?? {}, rows = [];
	for (let name, net in nets) {
		if (net.device == 'lo' || net.l3_device == 'lo' || grouped(name,nets)) continue;
		let addr = net['ipv4-address']?.[0];
		push(rows, {key:name,name:uc(name),detail:addr?.address ? sprintf('%s/%d',addr.address,addr.mask) : (net.l3_device ?? net.device),
			tag:net.up ? t('已连接') : t('未连接'),tone:net.up ? C.mint : C.muted,tap:open_iface(name)});
	}
	render(rows);
}
function build(parent, context) {
	ctx = context;
	render = status_list(parent, ctx, t('网络接口'), t('未发现网络接口'));
}
return {needs:['interfaces'], build, enter:update, update};
