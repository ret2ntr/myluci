'use strict';
import { t } from '../lib/i18n.uc';
import * as lv from 'lv';
import { C, box, header, label, row, scroller } from '../lib/console.uc';
import { get_ap } from '../lib/ap_config.uc';
import { mlo_state } from '../lib/ap_mlo.uc';
import { power, notice } from '../lib/ap_form.uc';
import { network_caption, identity, lookup_net, security, switch_record } from '../lib/wifi_view.uc';
let ctx,body,shown,revealed=false,message='',pass;
function refresh() {
	let n=lookup_net(ctx.state,ctx.params);
	let active=!!n?.up;
	if (!active) revealed=false;
	// A sampled station count changes independently of network credentials.
	let ap=n?.section?get_ap(n.section):null;
	let managed_mlo=n?.section=='panel_mlo_ap';
	let enabled=ap?ap.enabled:(managed_mlo?mlo_state().enabled:active);
	let status=n?network_caption(ctx.state,n)+' · '+security(n)+' · '+(active?t('广播中'):t('未广播')):'';
	let stamp=sprintf('%J',[status,enabled,n?.ssid,!!n?.key,message,revealed]);
	if (stamp==shown) {
		if (pass && revealed) pass.text(n.key);
		return;
	}
	shown=stamp;pass=null;body.clean();
	let y=notice(body,message);
	if (!n) {label(body,12,y+12,270,24,t('热点已移除'),17,C.muted);return;}
	row(body,ctx,y,n.ssid,status,null,{h:47});
	y+=51;
	if (ap || managed_mlo) {
		power(body,ctx,y,t('热点开关'),enabled,v => switch_record(ctx,n.section,v,msg => {message=msg;ctx.defer(refresh);}));
		y+=44;
	}
	row(body,ctx,y,t('连接二维码'),active?t('点按显示，供设备扫码加入'):t('热点启用后可分享'),
		active?() => ctx.open('qr',identity(n)):null,{h:43,tag:active?t('显示'):'',tone:C.mint});
	y+=47;
	let can_show=active && !!n.key;
	row(body,ctx,y,t('连接密码'),can_show?(revealed?t('点按收起密码'):'••••••••'):(n.key?t('热点已关闭'):t('此热点没有共享密码')),
		can_show?() => {revealed=!revealed;ctx.defer(refresh);}:null,
		{h:43,tag:can_show?(revealed?t('隐藏'):t('显示')):'',tone:C.mint});
	if (revealed) {
		// Place the revealed value above the reveal button so it is visible
		// without an extra scroll gesture, including a 64-character PSK.
		let tile=box(body,0,0,296,51,C.raised,7);
		pass=label(tile,9,3,278,47,n.key,15,C.ink);
		pass.long_mode(lv.LABEL_LONG_WRAP);
	}
}
function build(parent,context) {
	ctx=context;header(parent,t('热点详情'));body=scroller(parent,ctx,12,46,296,188);
}
return {needs:['wireless'],build,enter:refresh,update:refresh,leave:() => {
	revealed=false;if (pass) pass.text('');shown=null;
}};
