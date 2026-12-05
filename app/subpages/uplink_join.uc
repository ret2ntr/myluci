'use strict';
import { t } from '../lib/i18n.uc';
import * as uloop from 'uloop';
import { C, label, set_text, act, header } from '../lib/console.uc';
import { keyboard } from '../lib/panel_keyboard.uc';
import { password_toggle, password_text } from '../lib/panel_controls.uc';
import { bands, needs_key, input_error, has_saved_profile, join_network, connection } from '../lib/uplink.uc';
import { link_text } from '../lib/panel_scan.uc';

const errors={
	'Unsupported network':'暂不支持此网络',
	'Invalid access point':'接入点地址无效',
	'Use 8 to 63 characters':'请输入 8 至 63 字节密码',
	'Another join is in progress':'正在连接其他网络，请稍候',
	'Radio unavailable':'此频段暂不可用',
	'Apply pending edits in LuCI':'请先在 LuCI 应用待保存的修改',
	'Run interface wizard in LuCI':'请在 LuCI 运行接口向导',
	'Cannot enable Travelmate':'无法启用 Travelmate',
	'Interface setup failed':'配置中继接口失败',
	'Missing uplink interface':'未找到中继接口',
	'Travelmate is busy':'Travelmate 正忙，请稍后重试',
	'Saved password unavailable':'已存密码不可用，请重新输入',
	'Save failed. Try again':'保存失败，请重试',
	'Saved; start Travelmate in LuCI':'已保存，请在 LuCI 启动 Travelmate'
};
let ctx,target,network,details,address,field,button,edit_button,pad,active,worker,poll,saved_at,known;
let visibility, password_error, count;
let secret='',phase='summary',message='';

function status() {
	let s=connection(target);
	if (s=='Connected: '+target.ssid) return t('已连接 %s',target.display_name ?? target.ssid);
	if (s=='Connecting...') return link_text(s);
	if (time()-saved_at>=60) return t('已保存，等待上游网络');
	return t('已保存，正在连接…');
}
function draw_password() {
	let shown=visibility.revealed;
	let text=shown ? secret : substr('****************',0,min(length(secret),16));
	password_text(field,text || t('输入上游密码'),shown && !!length(secret),15);
}
function render() {
	let typing=phase=='password';
	network.hidden(typing); details.hidden(typing); address.hidden(typing);
	visibility.show(typing);
	count.hidden(!typing);
	password_error.hidden(!typing || !message);
	pad.show(typing,typing ? t('连接') : null);
	button.obj.hidden(phase!='summary' || !target.enc);
	edit_button.obj.hidden(phase!='summary' || !known);
	let width=known ? 182 : 296;
	button.obj.set({w:width});button.label.set({w:width});
	let caption=!target.ssid ? '输入网络名称' : (known ? '使用已存密码连接' : (needs_key(target.enc) ? '输入密码' : '连接此网络'));
	button.label.text(t(caption));
	if (typing) {
		field.set({x:14,y:message ? 38 : 48,w:236,h:21});
		draw_password();
		count.text(t('%d 字节',length(secret)));
		password_error.text(message);
	} else {
		field.set({x:14,y:140,w:292,h:27});
		let summary=message || (phase=='saving' ? t('正在保存连接配置…') :
			(phase=='saved' ? status() : (known ? t('此网络的密码已保存') : (!target.enc ? t('此加密方式暂不支持中继') : ''))));
		password_text(field,summary,false,15);
	}
}
function change(ch) {
	if (phase!='password') return;
	if (ch==null) secret=substr(secret,0,max(0,length(secret)-1));
	else if (length(secret)<64) secret+=ch;
	message=''; render();
}
function poll_link() {
	if (poll) return;
	poll=uloop.interval(3000,() => { if (active && phase=='saved') field.text(status()); });
}
function edit_password() {
	if (phase!='summary') return;
	secret='';visibility.reset();phase='password';message='';render();
}
function submit() {
	if (phase!='summary' && phase!='password') return;
	if (!target.enc) return;
	if (!length(target.ssid)) {
		ctx.open('ap_text',{kind:'ssid',title:t('隐藏网络名称'),value:'',accept:name => {
			target.ssid=name; set_text(network,name,17); message='';
		}});
		return;
	}
	let reuse=phase=='summary' && known;
	if (phase=='summary' && needs_key(target.enc) && !reuse) {edit_password();return;}
	let error=reuse ? null : input_error(target,secret);
	if (error) { message=errors[error] ? t(errors[error]) : error; render(); return; }
	visibility.reset(); phase='saving'; message=''; render();
	let captured=reuse ? null : secret;
	secret='';
	worker=uloop.task(() => join_network(target,captured),reply => {
		worker=null;
		if (reply=='Profile saved' || reply=='Uplink is connecting') {
			phase='saved'; saved_at=time(); if (active) poll_link();
		} else {
			phase='summary';known=needs_key(target.enc) && has_saved_profile(target);message=t(errors[reply] ?? '保存失败，请重试');
		}
		if (active) render();
	});
	if (!worker) { phase='summary'; message=t('系统正忙，请重试'); render(); }
}
function build(parent,context) {
	ctx=context; target={...ctx.params};
	header(parent,t('中继连接'));
	network=label(parent,14,47,292,31,target.display_name || target.ssid || t('隐藏网络'),17,C.ink);
	let info=filter([target.security=='Open' ? t('开放') : target.security,target.wifi,bands[target.band],
		target.channel ? 'CH '+target.channel : null],v => !!v);
	details=label(parent,14,87,292,24,join(' · ',info),15,C.mint);
	address=label(parent,14,114,292,23,target.bssid || '',13,C.muted);
	field=label(parent,14,140,292,27,'',15,C.gold);
	count=label(parent,255,49,57,20,'',13,C.muted);
	password_error=label(parent,14,58,280,17,'',13,C.gold);
	visibility=password_toggle(parent,ctx,202,4,78,35,draw_password);
	button=act(parent,ctx,12,180,296,49,'',submit,'primary');
	edit_button=act(parent,ctx,200,180,108,49,t('更换密码'),edit_password,'soft');
	pad=keyboard(parent,ctx,change,submit);
}
return {build,enter:() => {
	active=true;known=needs_key(target.enc) && has_saved_profile(target);render();if (phase=='saved') poll_link();
},leave:() => {
	active=false;secret='';visibility.reset();password_text(field,'',false,15);
	if (phase=='password') {phase='summary';message='';}
	poll?.cancel();poll=null;
}};
