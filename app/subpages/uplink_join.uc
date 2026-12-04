'use strict';
import * as uloop from 'uloop';
import { C, label, set_text, act, header } from '../lib/console.uc';
import { keyboard } from '../lib/panel_keyboard.uc';
import { bands, needs_key, input_error, join_network, connection } from '../lib/uplink.uc';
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
	'Save failed. Try again':'保存失败，请重试',
	'Saved; start Travelmate in LuCI':'已保存，请在 LuCI 启动 Travelmate'
};
let ctx,t,network,details,address,field,button,pad,active,worker,poll,saved_at;
let secret='',phase='summary',message='';

function status() {
	let s=connection();
	if (s=='Connected: '+t.ssid) return '已连接 '+(t.display_name ?? t.ssid);
	if (s=='Connecting...') return link_text(s);
	if (time()-saved_at>=60) return '已保存，等待上游网络';
	return '已保存，正在连接…';
}
function render() {
	let typing=phase=='password';
	network.hidden(typing); details.hidden(typing); address.hidden(typing);
	field.set({x:14,y:typing ? 48 : 140,w:292,h:27});
	pad.show(typing,typing ? '连接' : null);
	button.obj.hidden(typing || phase!='summary' || !t.enc);
	button.label.text(!t.ssid ? '输入网络名称' : (needs_key(t.enc) ? '输入密码' : '连接此网络'));
	field.text(message || (typing ? ('密码  '+substr('****************',0,min(length(secret),16))+
		sprintf('  (%d)',length(secret))) : (phase=='saving' ? '正在保存连接配置…' :
		(phase=='saved' ? status() : (!t.enc ? '此加密方式暂不支持中继' : '')))));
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
function submit() {
	if (phase!='summary' && phase!='password') return;
	if (!t.enc) return;
	if (!length(t.ssid)) {
		ctx.open('ap_text',{kind:'ssid',title:'隐藏网络名称',value:'',accept:name => {
			t.ssid=name; set_text(network,name,17); message='';
		}});
		return;
	}
	if (needs_key(t.enc) && phase!='password') { phase='password'; render(); return; }
	let error=input_error(t,secret);
	if (error) { message=errors[error] ?? error; render(); return; }
	phase='saving'; message=''; render();
	let captured=secret;
	secret='';
	worker=uloop.task(() => join_network(t,captured),reply => {
		worker=null;
		if (reply=='Profile saved') {
			phase='saved'; saved_at=time(); if (active) poll_link();
		} else {
			phase='summary'; message=errors[reply] ?? '保存失败，请重试';
		}
		if (active) render();
	});
	if (!worker) { phase='summary'; message='系统正忙，请重试'; render(); }
}
function build(parent,context) {
	ctx=context; t={...ctx.params};
	header(parent,'中继连接');
	network=label(parent,14,47,292,31,t.display_name || t.ssid || '隐藏网络',17,C.ink);
	let info=filter([t.security=='Open' ? '开放' : t.security,t.wifi,bands[t.band],
		t.channel ? 'CH '+t.channel : null],v => !!v);
	details=label(parent,14,87,292,24,join(' · ',info),15,C.mint);
	address=label(parent,14,114,292,23,t.bssid || '',13,C.muted);
	field=label(parent,14,140,292,27,'',15,C.gold);
	button=act(parent,ctx,12,180,296,49,'',submit,'primary');
	pad=keyboard(parent,ctx,change,submit);
}
return {build,enter:() => {
	active=true; render(); if (phase=='saved') poll_link();
},leave:() => {
	active=false;secret='';if (phase=='password') phase='summary';
	poll?.cancel();poll=null;
}};
