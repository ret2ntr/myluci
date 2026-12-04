'use strict';
import { t } from '../lib/i18n.uc';
import * as uci from 'uci';
import { C, act, header, label, scroller, row } from '../lib/console.uc';
import { keyboard } from '../lib/panel_keyboard.uc';
import { bands } from '../lib/uplink.uc';
import { start_scan, network_row, scan_message } from '../lib/panel_scan.uc';

const security = {psk2:'WPA2', 'sae-mixed':'WPA2/WPA3', sae:'WPA3', psk:'WPA',
	owe:'OWE', none:'Open'};
let ctx, area, switcher, action, prompt, pad, worker, active;
let mode='scan', value='', hex_value='', raw=false, selected, encryption, latest;
let radios=[], redraw;

function security_label(name) { return name=='Open' ? t('开放网络') : name; }
function shown_name() { return raw ? 'HEX '+uc(hexenc(value)) : value; }
function clear_search() { latest=null; }
function set_name(name,as_bytes) { value=name; raw=as_bytes; clear_search(); }

function edit_name() {
	ctx.open('ap_text',{title:t('网络名称'),kind:'ssid',value:raw ? '' : value,
		accept:name => set_name(name,false)});
}
function begin_hex() {
	mode='hex'; hex_value=uc(hexenc(value)); redraw();
}
function type_hex(ch) {
	if (mode!='hex') return;
	if (ch==null) hex_value=substr(hex_value,0,max(0,length(hex_value)-1));
	else if (length(hex_value)<64) hex_value+=ch;
	prompt.text(hex_value || t('输入 SSID 的十六进制字节'));
}
function finish_hex() {
	if (mode!='hex') return;
	if (!length(hex_value) || length(hex_value)%2 || !match(hex_value,/^[0-9A-Fa-f]+$/)) {
		prompt.text(t('每字节输入两位，例如 41')); return;
	}
	let name=hexdec(hex_value);
	for (let i=0;i<length(name);i++)
		if (ord(name,i)<32 || ord(name,i)==127) { prompt.text(t('名称包含控制字符')); return; }
	set_name(name,true); mode='scan'; redraw();
}
function choose_radio() {
	ctx.open('ap_pick',{title:t('上游频段'),options:radios,value:selected,accept:id => {
		selected=id;
		let r=filter(radios,r => r.value==id)[0];
		if (r?.band=='6g' && encryption!='sae' && encryption!='owe') encryption=null;
	}});
}
function choose_security() {
	let r=filter(radios,r => r.value==selected)[0];
	let choices=[];
	for (let id,name in security) {
		if (r?.band=='6g' && id!='sae' && id!='owe') continue;
		push(choices,{label:security_label(name),value:id});
	}
	ctx.open('ap_pick',{title:t('上游加密方式'),options:choices,value:encryption,accept:id => {
		encryption=id;
	}});
}
function switch_mode() {
	if (worker) return;
	if (mode=='hex') mode='scan';
	else mode=mode=='manual' ? 'scan' : 'manual';
	ctx.defer(redraw);
}
function next() {
	if (worker || mode=='hex') return;
	if (!length(value)) { edit_name(); return; }
	if (mode=='manual') {
		if (!selected) { choose_radio(); return; }
		if (!encryption) { choose_security(); return; }
		let r=filter(radios,r => r.value==selected)[0];
		if (!r) return;
		ctx.open('uplink_join',{radio:r.value,band:r.band,ssid:value,display_name:shown_name(),
			hidden:true,enc:encryption,security:security[encryption]});
		return;
	}
	latest=null;
	worker=start_scan(value,reply => {
		worker=null; latest=reply ?? {nets:[],error:'Scan unavailable'};
		if (active) redraw();
	});
	if (!worker) latest={nets:[],error:'Scan unavailable'};
	redraw();
}

redraw = function() {
	let hex=(mode=='hex');
	area.hidden(hex); prompt.hidden(!hex);
	pad.show(hex,hex ? t('完成') : null,hex);
	switcher.label.text(hex ? t('取消') : (mode=='manual' ? t('扫描查找') : t('手动配置')));
	action.obj.hidden(hex);
	action.label.text(mode=='manual' ? t('下一步') : (worker ? t('查找中') : t('查找')));
	if (hex) { prompt.text(hex_value || t('输入 SSID 的十六进制字节')); return; }
	area.clean();
	row(area,ctx,0,t('网络名称'),shown_name() || t('输入 SSID，支持拼音'),
		worker ? null : edit_name,{h:48,tag:worker ? '' : t('编辑')});
	if (mode=='manual') {
		let r=filter(radios,r => r.value==selected)[0];
		row(area,ctx,52,t('上游频段'),r?.label ?? t('选择隐藏热点的频段'),choose_radio,{h:48,tag:t('选择')});
		row(area,ctx,104,t('加密方式'),security_label(security[encryption]) ?? t('选择隐藏热点的加密方式'),
			choose_security,{h:48,tag:t('选择')});
		return;
	}
	if (worker) { row(area,ctx,52,t('查找隐藏网络'),t('正在所有可用频段搜索此 SSID'),null,{h:48,tone:C.muted}); return; }
	if (!latest) {
		row(area,ctx,52,t('十六进制输入'),t('使用 SSID 的原始字节'),() => ctx.defer(begin_hex),{h:48,tag:'HEX'});
		return;
	}
	let y=52;
	if (latest.error) {
		row(area,ctx,y,scan_message(latest.error),t('点此重新查找'),() => ctx.defer(next),{h:46,tone:C.gold});
		y+=50;
	}
	for (let ap in latest.nets) {
		let item=network_row(ap,ctx.open);
		row(area,ctx,y,item.title,item.detail,item.tap,{h:46,tag:item.tag,full_detail:true});
		y+=50;
	}
	if (!length(latest.nets))
		row(area,ctx,y,t('手动连接此网络'),t('选择上游频段与加密方式'),switch_mode,{h:49,tag:t('配置')});
};

function build(parent,context) {
	ctx=context;
	uci.cursor().foreach('wireless','wifi-device',r => {
		if (bands[r.band]) push(radios,{value:r['.name'],band:r.band,label:bands[r.band]});
	});
	header(parent,t('隐藏网络'));
	switcher=act(parent,ctx,163,4,57,33,t('手动配置'),switch_mode,'soft');
	action=act(parent,ctx,224,4,57,33,t('查找'),() => ctx.defer(next),'primary');
	area=scroller(parent,ctx,12,47,300,185);
	prompt=label(parent,10,47,302,24,'',15,C.ink);
	pad=keyboard(parent,ctx,type_hex,finish_hex);
}
return {build,enter:() => {active=true;redraw();},leave:() => {active=false;}};
