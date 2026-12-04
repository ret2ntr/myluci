'use strict';
import { t, language } from '../lib/i18n.uc';

import { C, act, box, header, label, row, scroller } from '../lib/console.uc';
import { list_aps } from '../lib/ap_config.uc';
import { mlo_state } from '../lib/ap_mlo.uc';
import { security_title } from '../lib/ap_form.uc';
import { editable_records } from '../lib/wifi_view.uc';

let ctx, list, count, mlo_card;
function open_ap(ap) { return () => ctx.open('ap_edit',{id:ap.id,discriminator:ap.discriminator}); }
function refresh() {
	// This overview needs the saved MLO links; the editor checks channel capabilities.
	let records=editable_records(list_aps(),mlo_state(null,() => ({})));
	let aps=filter(records,ap => !ap.mlo), m=filter(records,ap => ap.mlo)[0], enabled=0, y=0;
	list.clean();
	for (let ap in aps) {
		let on=ap.enabled && ap.radio_enabled;
		if (on) enabled++;
		row(list,ctx,y,ap.title,ap.caption+' · '+security_title(ap.encryption),
			open_ap(ap),{h:43,full_detail:true,tag:on?t('已启用'):t('已关闭'),tone:on?C.mint:C.muted});
		y+=46;
	}
	if (!length(aps)) label(list,8,12,277,26,t('尚无独立热点'),17,C.muted);
	count.text(t('%d / %d 已启用',enabled+(m?.enabled?1:0),length(records)));
	mlo_card.clean();
	row(mlo_card,ctx,0,m?m.title:t('多链路热点'),m?m.caption:'Wi-Fi 7 · MLO',
		() => ctx.open('ap_multilink',{}),{h:44,full_detail:true,
			tag:m?(m.enabled?t('已启用'):t('已关闭')):t('设置'),tone:m && !m.enabled?C.muted:C.mint});
}
function build(parent,context) {
	ctx=context;
	header(parent,t('热点'));
	let english=language()=='en';
	count=label(parent,english?151:111,11,english?66:104,24,'',15,C.muted);
	act(parent,ctx,218,4,63,35,t('地区'),() => ctx.open('wireless_country',{}),'soft');
	list=scroller(parent,ctx,12,46,296,136);
	mlo_card=box(parent,12,187,296,44,C.bg,0);
}
return {build,enter:refresh};
