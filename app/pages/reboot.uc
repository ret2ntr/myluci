'use strict';
import { t } from '../lib/i18n.uc';
import * as lv from 'lv';
import * as ubus from 'ubus';
import { C, box, label, header, act } from '../lib/console.uc';

let confirm, description, armed = false, sent = false;
function clear() {
	armed = false;
	sent = false;
	confirm.hidden(true);
	description.text(t('重启期间所有设备都会断开连接。'));
}
function reboot() {
	if (!armed || sent) return;
	armed = false;
	sent = true;
	confirm.hidden(true);
	try {
		ubus.call({object:'system', method:'reboot', data:{}});
		description.text(t('重启请求已发送。'));
	} catch (e) {
		sent = false;
		description.text(t('发送失败，可重新尝试。'));
	}
}
function build(parent, ctx) {
	box(parent, 0, 0, 320, 240, C.bg, 0);
	header(parent, t('重启设备'));
	let card = box(parent, 12, 52, 296, 109, C.panel, 10);
	box(card, 12, 14, 4, 18, C.gold, 2);
	label(card, 23, 8, 261, 30, t('重新启动路由器'), 17, C.ink);
	description = label(card, 13, 48, 274, 23, '', 15, C.ink);
	label(card, 13, 77, 274, 22, t('通常需要 1 至 2 分钟恢复。'), 13, C.muted);
	act(parent, ctx, 12, 179, 296, 46, t('重启设备'), () => {
		if (!sent) {armed=true; confirm.hidden(false);}
	}, 'soft');
	confirm = box(parent, 0, 42, 320, 198, C.bg, 0);
	confirm.clickable(true);
	confirm.on(lv.EVENT_PRESSED, ctx.activity);
	let panel = box(confirm, 12, 10, 296, 109, C.panel, 10);
	label(panel, 14, 12, 264, 31, t('确认立即重启？'), 21, C.gold);
	label(panel, 14, 61, 268, 24, t('所有客户端将暂时失去连接。'), 15, C.ink);
	act(confirm, ctx, 12, 138, 145, 45, t('取消'), clear, 'soft');
	act(confirm, ctx, 163, 138, 145, 45, t('确认重启'), reboot, 'primary');
	clear();
}
return {needs:[], build, enter:clear, leave:clear};
