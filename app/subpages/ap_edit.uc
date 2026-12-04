'use strict';

import { C, header, scroller, row, act } from '../lib/console.uc';
import { get_ap, save_ap, radio_options } from '../lib/ap_config.uc';
import { band_title, security_names, width_title, power, preference, notice } from '../lib/ap_form.uc';

let ctx,body,section,original,changes={},advanced=false,message='',tab;
let refresh;
function value(key) { return key in changes ? changes[key] : original[key]; }
function change(key,v) {
	if (v === original[key]) delete changes[key];
	else changes[key]=v;
	message='';
}
function edit_text(key,title) {
	ctx.open('ap_text',{title,kind:key,value:key=='key'?'':value(key),hex_psk:value('encryption')=='psk2',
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
	if (on && value('encryption') in ['none','owe'] && !changes.allow_open) {
		picker('启用热点',[
			{value:'private',label:'设置连接密码',detail:'使用 WPA 加密保护连接'},
			{value:'open',label:'允许免密连接',detail:'附近设备无需密码即可加入'}
		],null,v => {
			if (v=='private') change('encryption',original.band=='6g'?'sae':'sae-mixed');
			else changes.allow_open=true;
			change('enabled',true);
		});
		return;
	}
	change('enabled',on);
	ctx.defer(refresh);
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
			let detail=changes.key?'新密码待保存':(original.has_key?'已设置 · 点按修改':'设置连接密码');
			row(body,ctx,y+141,'连接密码',detail,() => edit_text('key','连接密码'),{h:44});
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
