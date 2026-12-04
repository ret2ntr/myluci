'use strict';

import { C, box, header, label, row, scroller } from '../lib/console.uc';
import { list_aps } from '../lib/ap_config.uc';
import { band_title, security_names, touch } from '../lib/ap_form.uc';

let ctx, list, count;
function open_ap(id) { return () => ctx.open('ap_edit',{id}); }
function refresh() {
	let aps=list_aps(), enabled=0, y=0;
	list.clean();
	for (let ap in aps) {
		let on=ap.enabled && ap.radio_enabled;
		if (on) enabled++;
		row(list,ctx,y,ap.ssid || '未命名热点',band_title(ap.band)+' · '+(security_names[ap.encryption] ?? ap.encryption),
			open_ap(ap.id),{h:43,tag:on?'已启用':'已关闭',tone:on?C.mint:C.muted});
		y+=46;
	}
	count.text(sprintf('%d / %d 已启用',enabled,length(aps)));
	if (!length(aps)) label(list,8,12,277,26,'尚无独立热点',17,C.muted);
}
function build(parent,context) {
	ctx=context;
	header(parent,'热点');
	count=label(parent,171,11,111,24,'',15,C.muted);
	list=scroller(parent,ctx,12,46,296,136);
	let mlo=box(parent,12,187,296,44,C.panel,9);
	touch(mlo,ctx,() => ctx.open('ap_multilink',{}));
	box(mlo,0,8,3,28,C.mint,1);
	label(mlo,12,10,149,24,'多链路热点',17,C.ink);
	label(mlo,172,12,116,21,'Wi-Fi 7 · MLO  ›',15,C.mint);
}
return {build,enter:refresh};
