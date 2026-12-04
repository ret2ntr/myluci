'use strict';
import { C, header, label, row, scroller } from '../lib/console.uc';
import { t } from '../lib/i18n.uc';
const kinds={computer:'电脑',phone:'手机',tv:'电视',console:'游戏机',printer:'打印机',device:'设备'};
let ctx,body,drawn;
function duration(n) {
	if (n==null) return '';
	if (n>=86400) return t('%d 天 %d 小时',int(n/86400),int(n%86400/3600));
	if (n>=3600) return t('%d 小时 %d 分钟',int(n/3600),int(n%3600/60));
	return n<60?t('不到 1 分钟'):t('%d 分钟',int(n/60));
}
function refresh() {
	let mac=ctx.params.mac,sta,rec=ctx.state.clients?.[mac] ?? {},items=[];
	for (let s in ctx.state.stations ?? [])
		if (s.mac==mac) {sta=s;break;}
	if (sta) {
		push(items,[rec.hostname || t('无线设备'),t(kinds[rec.type] ?? '终端'),sta.signal==null?'':sta.signal+' dBm']);
		if (rec.ip) push(items,[t('IP 地址'),rec.ip]);
		if (sta.ssid) push(items,[t('连接热点'),sta.ssid,sta.band]);
		push(items,[t('MAC 地址'),uc(mac)]);
		if (sta.uptime!=null) push(items,[t('已连接'),duration(sta.uptime)]);
	}
	let stamp=sprintf('%J',items);
	if (stamp==drawn) return;
	drawn=stamp;body.clean();
	for (let i=0;i<length(items);i++) {
		let item=items[i];
		row(body,ctx,i*47,item[0],item[1],null,{h:43,tag:item[2] ?? '',tone:C.mint});
	}
	if (!length(items)) label(body,11,15,270,25,t('设备已离线'),17,C.muted);
}
function build(parent,context) {
	ctx=context;header(parent,t('设备详情'));body=scroller(parent,ctx,12,46,296,188);
}
return {needs:['wireless','stations','clients'],build,enter:refresh,update:refresh};
