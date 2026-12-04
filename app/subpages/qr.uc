'use strict';
import { t } from '../lib/i18n.uc';
import * as lv from 'lv';
import { C, box, label, header } from '../lib/console.uc';
import { qr_payload } from '../lib/qr.uc';
import { lookup_net, network_caption } from '../lib/wifi_view.uc';

let ctx,plate,code,caption,context_label,blank,drawn;
function refresh() {
	let n=lookup_net(ctx.state,ctx.params);
	let payload=n?.up?qr_payload(n):null;
	plate.hidden(!payload);blank.hidden(!!payload);
	if (payload && drawn!==payload) code.qr_update(payload);
	drawn=payload;
	caption.text(n?.ssid ?? '');
	context_label.text(n?network_caption(ctx.state,n):'');
	if (!payload) blank.text(n?t('热点已关闭'):t('热点已移除'));
}
function build(parent,context) {
	ctx=context;header(parent,t('扫码连接'));
	context_label=label(parent,169,12,111,21,'',13,C.muted);
	plate=box(parent,74,42,172,172,0xffffff,0);
	code=lv.qrcode(plate);
	code.qr_size(142);
	code.qr_colors(0x000000,0xffffff);
	code.set({x:15,y:15});code.clickable(false);
	caption=label(parent,12,215,296,22,'',17,C.ink);
	caption.style({text_align:lv.TEXT_ALIGN_CENTER});
	blank=label(parent,36,106,248,27,'',17,C.muted);
	blank.style({text_align:lv.TEXT_ALIGN_CENTER});
}
return {needs:['wireless'],build,enter:refresh,update:refresh,leave:() => {
	drawn=null;plate.hidden(true);
}};
