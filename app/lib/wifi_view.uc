'use strict';
import { C, label, row } from './console.uc';
import { band_title, localized } from './ap_form.uc';
import { get_ap, save_ap } from './ap_config.uc';
import { mlo_state, save_mlo } from './ap_mlo.uc';

// Keep each BSS separate: equal network names can have different passwords.
export function wifi_records(state) {return state.bss ?? [];};
export function lookup_net(state,params) {
	let fallback;
	for (let n in wifi_records(state)) {
		if (params.section) {if (n.section==params.section) return n;}
		else if (n.ssid==params.ssid) {if (n.up) return n; fallback ??= n;}
	}
	return fallback;
};
export function identity(n) {return {section:n.section,ssid:n.ssid};};
export function band_of(n,state) {
	if (n.band) return n.band;
	let devices=type(n.radio)=='array'?n.radio:[n.radio], bands=[];
	for (let dev in devices) {
		let band=state.radios?.[dev]?.config?.band;
		if (band) push(bands,band_title(band));
	}
	return length(bands)?join(' + ',bands):'无线热点';
};
export function security(n) {
	return n.security=='Open'?'开放网络':(n.security || '未知加密');
};

// Read-only network and sharing lists refresh only when visible information changes.
export function net_list(ctx,body,share) {
	let drawn;
	return () => {
		let items=[];
		for (let n in wifi_records(ctx.state)) {
			if (share && !n.up) continue;
			push(items,{params:identity(n),band:band_of(n,ctx.state),up:n.up,
				security:security(n),clients:n.clients ?? 0});
		}
		let stamp=sprintf('%J',items);
		if (stamp==drawn) return;
		drawn=stamp;body.clean();
		for (let i=0;i<length(items);i++) {
			let item=items[i];
			let detail=item.band+' · '+item.security;
			if (!share && item.up) detail+=' · '+item.clients+' 台设备';
			row(body,ctx,i*51,item.params.ssid,detail,
				() => ctx.open(share?'qr':'ssid',item.params),{h:47,
					tag:share?'显示码':(item.up?'广播中':'已关闭'),tone:item.up?C.mint:C.muted});
		}
		if (!length(items)) {
			label(body,12,12,270,24,share?'没有可分享的热点':'暂无无线热点',17,C.ink);
			if (share) label(body,12,42,276,24,'启用热点后，可在这里显示连接码。',15,C.muted);
		}
	};
};

// Quick switches use the same regulatory, ownership and password checks as the editor.
export function switch_record(ctx,id,on,report) {
	if (id=='panel_mlo_ap') {
		let m=mlo_state();
		if (!m.exists) {report('此 MLO 配置请在 LuCI 管理');return;}
		let msg=save_mlo({enabled:on},m);
		report(msg?localized(msg):'');
		return;
	}
	let ap=get_ap(id);
	if (!ap) {report('此无线配置请在 LuCI 管理');return;}
	function apply(confirmed) {
		let result=save_ap(id,{enabled:on,allow_open:confirmed},ap);
		report(result.ok?localized(result.warning ?? ''):localized(result.error));
	}
	if (on && ap.encryption in ['none','owe']) {
		ctx.open('ap_pick',{title:'启用免密热点',options:[
			{label:'保持关闭',detail:'返回后可在热点设置中设密码',value:false},
			{label:'允许免密连接',detail:ap.ssid,value:true}
		],value:null,accept:v => {if (v) apply(true);}});
	} else ctx.defer(() => apply(false));
};
