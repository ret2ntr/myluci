'use strict';
import { t } from '../lib/i18n.uc';
import { C, label, row, header, scroller } from '../lib/console.uc';
import { list_aps } from '../lib/ap_config.uc';
import { notice } from '../lib/ap_form.uc';
import { mlo_state } from '../lib/ap_mlo.uc';
import { editable_records, switch_record } from '../lib/wifi_view.uc';
let ctx,body,message='';
function refresh() {
	body.clean();
	let y=notice(body,message);
	function add(id,name,detail,on) {
		row(body,ctx,y,name,detail,() => switch_record(ctx,id,!on,msg => {message=msg;ctx.defer(refresh);}),
			{h:45,full_detail:true,tag:on?t('关闭热点'):t('开启热点'),tone:on?C.gold:C.mint});
		y+=49;
	}
	for (let ap in editable_records(list_aps(),mlo_state(null,() => ({}))))
		add(ap.id,ap.title,ap.caption+' · '+(ap.enabled?t('已启用'):t('已关闭')),ap.enabled);
	if (!y) label(body,12,15,270,25,t('暂无可切换的热点'),17,C.muted);
}
function build(parent,context) {
	ctx=context;header(parent,t('热点开关'));
	body=scroller(parent,ctx,12,46,296,188);
}
return {build,enter:refresh};
