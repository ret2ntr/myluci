'use strict';
import { t } from '../lib/i18n.uc';

import { C, header, label, row, act, scroller } from '../lib/console.uc';
import { mlo_state, read_mlo_key, save_mlo } from '../lib/ap_mlo.uc';
import { band_title, width_title, power, localized, notice } from '../lib/ap_form.uc';

let ctx,body,original,name='',key='',enabled=false,devices=[],links=false,tab;
let message='',refresh;
function bands_text() {
	let bands=[];
	for (let r in original.radios)
		if (r.id in devices) push(bands,replace(band_title(r.band),' GHz',''));
	return length(bands)?join(' + ',bands)+' GHz':t('请至少选择两个频段');
}
function edit_text(kind,enable_after) {
	ctx.open('ap_text',{title:kind=='ssid'?t('热点名称'):t('连接密码'),kind,value:kind=='ssid'?name:'',
		require_key:!!enable_after,accept:v => {
			if (kind=='ssid') name=v; else key=v;
			if (enable_after) enabled=true;
			message='';
		}});
}
function set_enabled(on) {
	if (on && !key && !original.has_key) {
		edit_text('key',true);
		return;
	}
	enabled=on;message='';ctx.defer(refresh);
}
function select_link(r) {
	return () => {
		if (r.id in devices) devices=filter(devices,id => id!=r.id);
		else if (r.available) push(devices,r.id);
		else {message=r.reason ?? t('此频段不可用');ctx.defer(refresh);return;}
		message='';ctx.defer(refresh);
	};
}
function switch_tab() {links=!links;message='';ctx.defer(refresh);}
function save() {
	let same_name=name==(original.ssid ?? '');
	let same_links=sprintf('%J',sort([...devices]))==sprintf('%J',sort([...(original.devices ?? [])]));
	if (same_name && same_links && !key && enabled==original.enabled) {ctx.back();return;}
	let only_off=original.exists && !enabled && same_name && same_links && !key;
	let values=only_off?{enabled:false}:{enabled,ssid:name,devices,key};
	let problem=save_mlo(values,original);
	if (problem) {
		if (problem=='Saved. Reload Wi-Fi in LuCI') {original=mlo_state();key='';}
		message=problem;refresh();return;
	}
	key='';ctx.back();
}
refresh=function() {
	body.clean();
	let y=notice(body,message);
	tab.label.text(links?t('基本'):t('频段'));
	if (links) {
		label(body,3,y,284,23,t('选择至少两个 Wi-Fi 7 频段'),15,C.muted);
		y+=27;
		for (let r in original.radios) {
			let member=r.id in devices;
			row(body,ctx,y,band_title(r.band),r.available?width_title(r.htmode):localized(r.reason),
				select_link(r),{h:47,tag:member?t('已选'):(r.available?t('选择'):t('不可用')),
					tone:!r.available?C.muted:(member?C.mint:C.ink)});
			y+=51;
		}
	} else {
		power(body,ctx,y,t('多链路热点'),enabled,set_enabled);
		row(body,ctx,y+44,t('热点名称'),name || t('设置网络名称'),() => edit_text('ssid'),{h:44});
		let status=key?t('新密码待保存'):(original.has_key?t('已设置 · 点按查看'):t('设置连接密码'));
		row(body,ctx,y+92,t('连接密码'),status,() => {
			let edit=() => edit_text('key',!original.has_key && !key);
			if (!original.has_key && !key) {edit();return;}
			ctx.open('ap_password',{stored:original.has_key,has_draft:!!key,
				read:() => read_mlo_key(original),draft:() => key,edit});
		},{h:44,tag:'WPA3'});
		row(body,ctx,y+140,t('参与频段'),bands_text(),switch_tab,{h:44});
	}
};
function build(parent,context) {
	ctx=context;original=mlo_state();
	name=original.ssid ?? '';enabled=original.enabled;devices=[...(original.devices ?? [])];
	header(parent,t('MLO 热点'));
	tab=act(parent,ctx,145,4,65,35,t('频段'),switch_tab,'soft');
	act(parent,ctx,215,4,65,35,t('保存'),() => ctx.defer(save),'primary');
	body=scroller(parent,ctx,12,46,296,188);
}
return {build,enter:refresh};
