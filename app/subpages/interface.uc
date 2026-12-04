/*
 * SPDX-License-Identifier: GPL-2.0-only
 * Adapted from blogic/glinet-panel-ui, ucode/subpages/interface.uc.
 * Modified for myluci on 2026-12-05 (interface details and address presentation).
 */
'use strict';
import { t } from '../lib/i18n.uc';
import { status_list } from '../lib/status_list.uc';
let ctx, base, render;
function elapsed(seconds) {
	if (seconds >= 86400) return t('%d 天 %d 小时',int(seconds/86400),int((seconds%86400)/3600));
	return t('%d 小时 %d 分钟',int(seconds/3600),int(seconds%3600/60));
}
function update() {
	let sources = [], up = false, seconds = 0, v4 = [], v6 = [], dns = [];
	for (let suffix in ['','6','_4','_6']) {
		let net = ctx.state.iface?.[base+suffix];
		if (!net) continue;
		push(sources,net);
		up = up || net.up;
		seconds = max(seconds,int(net.uptime ?? 0));
		for (let addr in net['ipv4-address'] ?? [])
			if (addr.address) push(v4,sprintf('%s/%d',addr.address,addr.mask));
		for (let addr in net['ipv6-address'] ?? [])
			if (addr.address) push(v6,sprintf('%s/%d',addr.address,addr.mask));
		for (let prefix in net['ipv6-prefix-assignment'] ?? []) {
			let addr = prefix['local-address']?.address;
			if (addr) push(v6,sprintf('%s/%d',addr,prefix.mask));
		}
		for (let server in net['dns-server'] ?? []) push(dns,server);
	}
	if (!length(sources)) {render([]);return;}
	let rows = [{name:t('接口状态'),detail:up ? (seconds ? t('已连接')+'  ·  '+elapsed(seconds) : t('已连接')) : t('未连接')}];
	for (let group in [['IPv4',v4],['IPv6',v6],['DNS',dns]]) {
		let seen = {};
		for (let address in group[1]) {
			if (seen[address]) continue;
			push(rows,{name:group[0],detail:address});
			seen[address] = true;
		}
	}
	render(rows);
}
function build(parent, context) {
	ctx = context;
	base = ctx.params?.name ?? 'wan';
	render = status_list(parent, ctx, uc(base), t('接口不可用'));
	update();
}
return {needs:['interfaces'], build, update};
