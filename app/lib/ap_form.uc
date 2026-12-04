'use strict';
import { t } from './i18n.uc';

import * as lv from 'lv';
import { on_tap, C, box, label, act } from './console.uc';

const band_names = {'2g':'2.4 GHz','5g':'5 GHz','6g':'6 GHz'};
export const security_names = {none:'开放网络',owe:'开放增强 · OWE',psk2:'WPA2 个人',
	'sae-mixed':'WPA2 / WPA3 兼容',sae:'WPA3 个人'};
export function band_title(band) { return band_names[band] ?? band; };
export function security_title(mode) {
	return security_names[mode] ? t(security_names[mode]) : mode;
};
// Stage the switch and credentials together only after the user finishes.
export function enable_hotspot(ctx,ap,accept,submit_label) {
	function enter_key(encryption) {
		ctx.open('ap_text',{kind:'key',title:t('设置连接密码'),require_key:true,
			hex_psk:encryption=='psk2',submit_label,
			accept:key => accept({enabled:true,encryption,key})});
	}
	if (ap.encryption in ['none','owe'] && !ap.allow_open) {
		ctx.open('ap_pick',{title:t('启用热点'),options:[
			{value:'private',label:t('设置连接密码'),detail:t('使用 WPA 加密保护连接')},
			{value:'open',label:t('允许免密连接'),detail:ap.ssid+' · '+band_title(ap.band)}
		],value:null,accept:v => {
			if (v=='private') return () => enter_key(ap.band=='6g'?'sae':'sae-mixed');
			if (v=='open') accept({enabled:true,allow_open:true});
		}});
	} else if (ap.encryption in ['psk2','sae','sae-mixed'] && !ap.has_key)
		enter_key(ap.encryption);
	else
		ctx.defer(() => accept({enabled:true}));
};

export function width_title(mode) {
	let m=match(mode ?? '',/^(HT|VHT|HE|EHT)(20|40|80|160|320)$/);
	if (!m) return mode;
	let gen={HT:4,VHT:5,HE:6,EHT:7};
	return m[2]+' MHz · Wi-Fi '+gen[m[1]];
};
export function touch(obj,ctx,fn) {
	obj.clickable(true);
	obj.style({bg_color:C.raised},lv.PART_MAIN | lv.STATE_PRESSED);
	on_tap(obj,ctx,fn);
};

// Both positions stay visible so the current state and the available action
// remain clear on a small screen.
export function power(parent,ctx,y,name,on,change) {
	let card=box(parent,0,y,296,40,C.panel,9);
	label(card,12,9,124,23,name,17,C.ink);
	act(card,ctx,150,3,68,34,t('关闭'),() => {if (on) change(false);},on?'quiet':'soft');
	act(card,ctx,220,3,72,34,t('开启'),() => {if (!on) change(true);},on?'primary':'quiet');
};
export function preference(parent,ctx,x,y,name,on,change) {
	let card=box(parent,x,y,145,58,C.panel,9);
	touch(card,ctx,() => change(!on));
	label(card,11,5,126,24,name,17,C.ink);
	label(card,11,31,77,21,on?t('已开启'):t('已关闭'),13,on?C.mint:C.muted);
	let track=box(card,103,34,29,14,on?C.mint:C.rule,7);
	box(track,on?16:3,3,8,8,on?C.bg:C.muted,4);
};

const errors = {
	'Hotspot unavailable':'热点已移除，请返回重选',
	'Settings changed. Reopen hotspot':'配置已变化，请返回重开热点',
	'Apply pending wireless edits first':'无线配置有未提交的更改，请稍后重试',
	'Invalid settings':'设置无效，请重试',
	'Invalid switch value':'开关值无效',
	'Invalid hotspot option':'热点选项无效',
	'SSID must be 1 to 32 bytes':'名称须为 1 至 32 字节',
	'Unsupported encryption':'当前加密方式不受支持',
	'6 GHz requires WPA3 or OWE':'6 GHz 需要 WPA3 或 OWE',
	'Confirm passwordless hotspot':'请先确认允许免密连接',
	'Use an 8 to 63 byte password':'密码须为 8 至 63 字节',
	'Select personal encryption first':'请先选用个人加密方式',
	'Enable this radio in LuCI first':'请先在 LuCI 启用此频段',
	'Disable MLO before editing its radio':'请先关闭占用此频段的 MLO',
	'Choose a bandwidth for this radio':'请选择此频段支持的带宽',
	'Channel and bandwidth unavailable':'此信道和带宽不能组合使用',
	'No usable channel at this width':'当前带宽下没有可用信道',
	'All channels disabled by the radio':'全部信道已禁用，请核对无线地区设置',
	'Radio cannot initiate a hotspot on this band':'当前无线规则不允许在此频段开启热点',
	'Radio capabilities unavailable':'无法读取频段能力',
	'Could not stage hotspot settings':'热点设置写入失败',
	'Cannot save hotspot':'热点设置保存失败',
	'Wireless settings are busy':'无线设置正忙，请稍后重试',
	'Saved. Reload Wi-Fi in LuCI':'已保存，请在 LuCI 重载无线',
	'Radio is disabled':'该频段已停用',
	'Choose a Wi-Fi 7 EHT mode':'需启用 Wi-Fi 7 模式',
	'No multi-radio PHY':'硬件不支持多链路',
	'Select at least two bands':'请至少选择两个频段',
	'Selected radio is missing':'选中的频段已移除',
	'Links must share one PHY':'所选链路须来自同一无线芯片',
	'Select distinct radio links':'请选择不同的无线链路',
	'Reserved MLO section is in use':'其他配置已占用此 MLO 热点',
	'MLO changed. Reopen settings':'MLO 配置已变化，请重新进入',
	'Choose the MLO state':'请选择 MLO 开关状态',
	'Could not stage MLO':'MLO 设置写入失败',
	'Could not create MLO AP':'无法创建 MLO 热点',
	'Wireless changed. Reopen settings':'无线配置已变化，请重新进入',
	'Could not save wireless settings':'无线设置保存失败'
};
export function localized(msg) {
	if (index(msg ?? '','No usable channel for ') == 0) return t('此频段当前没有可用信道');
	return errors[msg] ? t(errors[msg]) : msg;
};
export function notice(body,msg) {
	if (!msg) return 0;
	let tile=box(body,0,0,296,34,C.raised,7);
	box(tile,0,6,3,22,C.gold,1);
	label(tile,9,5,280,23,localized(msg),15,C.gold);
	return 38;
};
