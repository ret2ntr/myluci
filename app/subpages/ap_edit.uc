'use strict';

import { C, header, label, scroller, row, act } from '../lib/console.uc';
import { get_ap, save_ap, radio_options, wifi_key_valid } from '../lib/ap_config.uc';
import { band_title, security_names, width_title, power, preference, notice, enable_hotspot } from '../lib/ap_form.uc';

let ctx,body,section,original,changes={},advanced=false,message='',tab;
let refresh;
function value(key) { return key in changes ? changes[key] : original[key]; }
function change(key,v) {
	if (v === original[key]) delete changes[key];
	else changes[key]=v;
	message='';
}
function key_ready() {
	let raw_psk_allowed=value('encryption')=='psk2';
	if ('key' in changes) return wifi_key_valid(changes.key,raw_psk_allowed);
	return raw_psk_allowed ? original.has_key : original.has_passphrase;
}
function edit_text(key,title,require_key) {
	ctx.open('ap_text',{title,kind:key,value:key=='key'?'':value(key),hex_psk:value('encryption')=='psk2',require_key,
		accept:v => {
			if (key=='key' && !length(v)) delete changes.key;
			else change(key,v);
		}});
}
function picker(title,options,current,accept) { ctx.open('ap_pick',{title,options,value:current,accept}); }
function choose_security() {
	let modes=original.band=='6g'?['sae','owe']:['sae-mixed','sae','psk2','owe','none'];
	picker('加密方式',map(modes,v => ({value:v,label:security_names[v]})),value('encryption'),v => {
		change('encryption',v);
		if (v in ['none','owe']) {changes.allow_open=true; delete changes.key;}
		else delete changes.allow_open;
	});
}
function set_enabled(on) {
	if (!on) {change('enabled',false);ctx.defer(refresh);return;}
	enable_hotspot(ctx,{band:original.band,ssid:value('ssid'),encryption:value('encryption'),
		has_key:key_ready(),allow_open:changes.allow_open},patch => {
		if (patch.key) delete changes.allow_open;
		for (let k,v in patch) change(k,v);
		ctx.defer(refresh);
	});
}
function choose_radio(key) {
	let cap=radio_options(section,null,changes), channel=key=='channel';
	let choices=channel?cap.channels:cap.htmodes;
	if (!length(choices)) {message=cap.error ?? '此频段没有可用选项';ctx.defer(refresh);return;}
	picker(channel?'选择信道':'选择带宽',map(choices,v => ({
		label:channel?(v=='auto'?'自动选择':'信道 '+v):width_title(v),value:v
	})),value(key),v => change(key,v));
}
function save() {
	if (!original) return;
	if (!length(changes)) {ctx.back();return;}
	if (value('encryption') in ['psk2','sae','sae-mixed'] && !key_ready() &&
	    ('encryption' in changes || 'key' in changes || changes.enabled)) {
		edit_text('key','设置连接密码',true);
		return;
	}
	let result=save_ap(section,changes,original);
	if (!result?.ok) {message=result?.error ?? '热点设置保存失败';refresh();return;}
	changes={};
	if (result.warning) {original=get_ap(section);message=result.warning;refresh();return;}
	ctx.back();
}
function toggle(key) { return v => {change(key,v);ctx.defer(refresh);}; }
refresh=function() {
	body.clean();
	let y=notice(body,message);
	if (!original) {notice(body,'Hotspot unavailable');return;}
	tab.label.text(advanced?'基本':'高级');
	if (ctx.params.discriminator) {
		label(body,8,y,282,22,'配置 · '+ctx.params.discriminator,15,C.muted);
		y+=26;
	}
	if (advanced) {
		preference(body,ctx,0,y,'隐藏名称',value('hidden'),toggle('hidden'));
		preference(body,ctx,151,y,'隔离客户端',value('isolate'),toggle('isolate'));
		row(body,ctx,y+63,'无线信道',value('channel')=='auto'?'自动选择':'信道 '+value('channel'),
			() => choose_radio('channel'),{tag:'整个频段',h:54});
		row(body,ctx,y+122,'信道带宽',width_title(value('htmode')),() => choose_radio('htmode'),
			{tag:'整个频段',h:54});
	} else {
		power(body,ctx,y,'热点开关',value('enabled'),set_enabled);
		row(body,ctx,y+44,'热点名称',value('ssid'),() => edit_text('ssid','热点名称'),{h:45});
		row(body,ctx,y+93,'加密方式',security_names[value('encryption')] ?? value('encryption'),choose_security,{h:44});
		if (value('encryption') in ['psk2','sae','sae-mixed']) {
			let ready=key_ready();
			let detail=ready ? ('key' in changes?'新密码待保存':'已设置 · 点按修改') :
				('key' in changes || original.has_key?'当前加密方式需要新密码':'设置连接密码');
			row(body,ctx,y+141,'连接密码',detail,() => edit_text('key','连接密码',!ready),{h:44});
		}
	}
};
function build(parent,context) {
	ctx=context; section=ctx.params.id; original=get_ap(section);
	header(parent,original?band_title(original.band):'热点');
	tab=act(parent,ctx,145,4,65,35,'高级',() => {advanced=!advanced;ctx.defer(refresh);},'soft');
	act(parent,ctx,215,4,65,35,'保存',() => ctx.defer(save),'primary');
	body=scroller(parent,ctx,12,46,296,188);
}
return {build,enter:refresh};
