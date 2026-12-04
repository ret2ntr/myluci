'use strict';
import { t } from './i18n.uc';
import * as uci from 'uci';
import { C, label, row } from './console.uc';
import { band_title, localized, enable_hotspot } from './ap_form.uc';
import { get_ap, save_ap } from './ap_config.uc';
import { mlo_state, save_mlo } from './ap_mlo.uc';

// Keep each BSS separate: equal network names can have different passwords.
export function wifi_records(state) {return state.bss ?? [];};
function find_record(records,params) {
	let found;
	for (let n in records) {
		if (params.section) {
			if (n.section!=params.section) continue;
		} else {
			if (n.ssid!=params.ssid || (params.ifname && n.ifname!=params.ifname)) continue;
			if (params.radio && sprintf('%J',n.radio)!=sprintf('%J',params.radio)) continue;
		}
		if (found) return null;
		found=n;
	}
	return found;
}
export function lookup_net(state,params) {
	return find_record(wifi_records(state),params);
};
export function identity(n) {
	if (n.section) return {section:n.section,ssid:n.ssid};
	return {ssid:n.ssid,ifname:n.ifname,radio:n.radio};
};

function format_bands(raw,mlo) {
	let bands=[];
	for (let band in raw) {
		let name=band_title(band);
		if (name && !(name in bands)) push(bands,name);
	}
	let desc=length(bands)?join(' + ',sort(bands)):t('频段未知');
	return mlo?'MLO · '+desc:desc;
}
export function mlo_band(m) {
	let bands=[];
	for (let r in m.radios) if (r.id in m.devices) push(bands,r.band);
	return format_bands(bands,true);
};
export function band_of(n,state,cursor) {
	let c=cursor ?? uci.cursor();
	let cfg=n.section?c.get_all('wireless',n.section):null;
	let configured=cfg?.device, devices=type(configured)=='array'?[...configured]:(configured?[configured]:[]);
	if (!length(devices)) {
		if (type(n.radio)=='array') devices=[...n.radio];
		else if (n.radio) push(devices,n.radio);
		// Running status can associate several MLO links with one AP section.
		if (n.section) for (let dev,radio in state.radios)
			for (let iface in radio.interfaces)
				if (iface.section==n.section && !(dev in devices)) push(devices,dev);
	}
	let mlo=length(devices)>1 || cfg?.mlo in ['1','on','yes','true'] || cfg?.mld!=null || cfg?.mld_addr!=null;
	if (!mlo && n.band) return format_bands([n.band],false);
	let bands=[];
	for (let dev in devices)
		push(bands,c.get('wireless',dev,'band') ?? state.radios?.[dev]?.config?.band);
	if (n.band) push(bands,n.band);
	return format_bands(bands,mlo);
};

// The band distinguishes most equal SSIDs. On the same band, display the
// actual UCI section as well, so edits and switches can be traced to that AP.
export function describe_aps(items) {
	for (let item in items) {
		let same_name=false,same_band=false;
		for (let other in items) {
			if (other===item || other.ssid!=item.ssid) continue;
			same_name=true;
			if (other.band==item.band) same_band=true;
		}
		let radio=type(item.radio)=='array'?join(' + ',item.radio):item.radio;
		item.discriminator=same_band?(item.section || item.ifname || radio || t('配置不明确')):'';
		item.caption=item.band+(item.discriminator?' · '+item.discriminator:'');
		let prefix=same_name?((index(item.band,'MLO · ')==0?'MLO':item.band)+' · '):'';
		item.title=prefix+(item.ssid || t('未命名热点'));
	}
	return items;
};
export function editable_records(aps,mlo) {
	let items=map(aps,ap => ({...ap,section:ap.id,band:format_bands([ap.band],false)}));
	if (mlo?.exists) push(items,{id:'panel_mlo_ap',section:'panel_mlo_ap',ssid:mlo.ssid,
		band:mlo_band(mlo),mlo:true,enabled:mlo.enabled});
	return describe_aps(items);
};
export function security(n) {
	return n.security=='Open'?t('开放网络'):(n.security || t('未知加密'));
};
export function network_records(state,cursor) {
	let c=cursor ?? uci.cursor();
	return describe_aps(map(wifi_records(state),n => ({
		ssid:n.ssid,section:n.section,ifname:n.ifname,radio:n.radio,band:band_of(n,state,c),
		params:identity(n),up:n.up,security:security(n),clients:n.clients ?? 0
	})));
};
export function network_caption(state,n) {
	return find_record(network_records(state),identity(n))?.caption ?? t('频段未知');
};

// Read-only network and sharing lists refresh only when visible information changes.
export function net_list(ctx,body,share) {
	let drawn;
	return () => {
		let items=filter(network_records(ctx.state),n => !share || n.up);
		let stamp=sprintf('%J',items);
		if (stamp==drawn) return;
		drawn=stamp;body.clean();
		for (let i=0;i<length(items);i++) {
			let item=items[i];
			let detail=item.caption+' · '+item.security;
			if (!share && item.up) detail+=' · '+t('%d 台设备',item.clients);
			row(body,ctx,i*51,item.title,detail,
				() => ctx.open(share?'qr':'ssid',item.params),{h:47,full_detail:true,
					tag:share?t('显示码'):(item.up?t('广播中'):t('已关闭')),tone:item.up?C.mint:C.muted});
		}
		if (!length(items)) {
			label(body,12,12,270,24,share?t('没有可分享的热点'):t('暂无无线热点'),17,C.ink);
			if (share) label(body,12,42,276,24,t('启用热点后，可在这里显示连接码。'),15,C.muted);
		}
	};
};

// Quick switches use the same regulatory, ownership and password checks as the editor.
export function switch_record(ctx,id,on,report) {
	if (id=='panel_mlo_ap') {
		let m=mlo_state();
		if (!m.exists) {report(t('此 MLO 配置请在 LuCI 管理'));return;}
		function apply_mlo(patch) {
			let msg=save_mlo(patch,m);
			report(msg?localized(msg):'');
		}
		if (on && !m.has_key)
			ctx.open('ap_text',{kind:'key',title:t('设置连接密码'),require_key:true,submit_label:t('启用'),
				accept:key => apply_mlo({enabled:true,key})});
		else ctx.defer(() => apply_mlo({enabled:on}));
		return;
	}
	let ap=get_ap(id);
	if (!ap) {report(t('此无线配置请在 LuCI 管理'));return;}
	function apply(patch) {
		let result=save_ap(id,patch,ap);
		report(result.ok?localized(result.warning ?? ''):localized(result.error));
	}
	if (on) enable_hotspot(ctx,ap,apply,t('启用'));
	else ctx.defer(() => apply({enabled:false}));
};
