'use strict';
import * as lv from 'lv';
import { C, box, header, label, scroller } from '../lib/console.uc';
import { touch } from '../lib/ap_form.uc';
import { t } from '../lib/i18n.uc';
let ctx,body,count,drawn,signal_labels=[];
function refresh() {
	let items=[];
	for (let sta in ctx.state.stations ?? []) {
		let rec=ctx.state.clients?.[sta.mac];
		push(items,{mac:sta.mac,name:rec?.hostname || uc(sta.mac),net:sta.ssid || t('无线设备'),
			band:sta.band,signal:sta.signal});
	}
	let stamp=sprintf('%J',map(items,i => [i.mac,i.name,i.net,i.band]));
	if (stamp!=drawn) {
		drawn=stamp;body.clean();signal_labels=[];count.text(t('%d 台在线',length(items)));
		for (let i=0;i<length(items);i++) {
			let item=items[i],card=box(body,0,i*51,296,47,C.panel,8);
			touch(card,ctx,() => ctx.open('client',{mac:item.mac}));
			label(card,11,2,202,22,item.name,17,C.ink);
			label(card,11,25,202,18,item.net+(item.band?' · '+item.band:''),15,C.muted);
			let signal=label(card,211,13,74,22,'',15,C.mint);
			signal.style({text_align:lv.TEXT_ALIGN_RIGHT});
			push(signal_labels,signal);
		}
		if (!length(items)) label(body,11,15,270,25,t('暂无已连接的无线设备'),17,C.muted);
	}
	for (let i=0;i<length(items);i++) {
		let v=items[i].signal;
		signal_labels[i].text(v==null?t('详情'):v+' dBm');
		signal_labels[i].style({text_color:v!=null && v < -75?C.gold:C.mint});
	}
}
function build(parent,context) {
	ctx=context;header(parent,t('已连设备'));
	count=label(parent,202,12,79,22,'',15,C.muted);
	body=scroller(parent,ctx,12,46,296,188);
}
return {needs:['wireless','stations','clients'],build,enter:refresh,update:refresh};
