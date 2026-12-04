/*
 * SPDX-License-Identifier: GPL-2.0-only
 * Adapted from blogic/glinet-panel-ui, ucode/subpages/port.uc.
 * Modified for myluci on 2026-12-05 (port traffic counters and link details).
 */
'use strict';
import { t } from '../lib/i18n.uc';
import { status_list } from '../lib/status_list.uc';
let ctx, device, render;
function bytes(n) {
	if (n == null) return '—';
	let units = ['B','KB','MB','GB','TB'], i = 0, value = n + 0.0;
	while (value >= 1000 && i + 1 < length(units)) {value /= 1000; i++;}
	return i ? sprintf('%.1f %s',value,units[i]) : sprintf('%d B',n);
}
function update() {
	let found;
	for (let port in ctx.state.ports) if (port.device == device) found = port;
	if (!found) {render([]);return;}
	let rows = [{name:t('链路状态'),detail:found.up ? t('已连接') : t('未连接')}, {name:t('网络设备'),detail:device}];
	if (found.up && found.speed)
		push(rows, {name:t('协商速率'),detail:sprintf('%d Mb/s  ·  %s', found.speed,
			found.duplex==1 ? t('全双工') : (found.duplex==0 ? t('半双工') : t('双工模式未知')))});
	if (found.rx != null) push(rows, {name:t('累计接收'),detail:bytes(found.rx)});
	if (found.tx != null) push(rows, {name:t('累计发送'),detail:bytes(found.tx)});
	render(rows);
}
function build(parent, context) {
	ctx = context;
	device = ctx.params?.device;
	render = status_list(parent, ctx, t('端口详情'), t('端口不可用'));
	update();
}
return {needs:['ports'], build, update};
