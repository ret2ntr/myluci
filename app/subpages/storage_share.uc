'use strict';
import * as uloop from 'uloop';
import { C } from '../lib/console.uc';
import { t } from '../lib/i18n.uc';
import { resolve_local, mount_local } from '../lib/storage_local.uc';
import { share_enable, share_disable, share_status, share_set_username, share_set_password, share_set_autostart,
	share_recorded, share_save_password, share_remote_enable, share_remote_disable,
	share_remote_recorded, share_remote_status, share_remote_set_password, share_remote_save_password,
	share_remote_set_autostart } from '../lib/storage_share.uc';
import { resolve_remote, remote_protocols } from '../lib/storage_remote.uc';
import { storage_list, size_text } from '../lib/storage_view.uc';

let ctx,list,part,share,worker,active,message,draw,close_timer;
let draft=null,opening_editor=false,show_address=false;

function local_share(action,value,disk,key,revision) {
	let v=resolve_local(disk,key)?.volume;
	if (!v) return {error:'没有检测到这个分区'};
	let result;
	switch (action) {
	case 'mount': result=mount_local(disk,key); break;
	case 'enable': result=share_enable(v,value); break;
	case 'disable': result=share_disable(v); break;
	case 'username': result=share_set_username(v,value); break;
	case 'password': result=share_set_password(v,value,revision); break;
	case 'save': result=share_save_password(v,value); break;
	case 'autostart': result=share_set_autostart(v,value); break;
	}
	if (result) v=resolve_local(disk,key)?.volume;
	return {part:v,share:v ? share_status(v) : null,result};
}

function network_share(action,value,target,revision) {
	let changed='网络挂载已变化，请返回列表重新选择。';
	let item=resolve_remote(target.remote);
	if (!item || item.number!==target.number || item.instance!==target.instance) return {error:changed};
	if (!target.number && action) return {error:'请重新挂载网络硬盘再共享'};
	let result;
	if (action=='enable') result=share_remote_enable(item,value);
	else if (action=='disable') result=share_remote_disable(item);
	else if (action=='password') result=share_remote_set_password(item,value,revision);
	else if (action=='save') result=share_remote_save_password(item,value);
	else if (action=='autostart') result=share_remote_set_autostart(item,value);
	if (result) {
		item=resolve_remote(target.remote);
		if (!item || item.number!==target.number || item.instance!==target.instance) return {error:changed};
	}
	item.label=filter(remote_protocols(),p=>p.id===item.protocol)[0]?.label || item.protocol;
	return {part:item,share:share_remote_status(item),result};
}

function refresh(action,value,revision,enable_after_save) {
	if (worker) return;
	let target=ctx.params;
	worker=uloop.task(()=>target.remote ? network_share(action,value,target,revision) :
		local_share(action,value,target.disk,target.volume,revision),snapshot=>{
		worker=null;
		part=snapshot?.part;share=snapshot?.share;
		if (!part || share?.enabled || share?.password_saved) draft=null;
		if (enable_after_save && snapshot?.result?.ok && share?.password_saved) {
			refresh('autostart',true);
			return;
		}
		if (!snapshot || snapshot.error) message=snapshot?.error || '无法读取存储信息';
		else if (action) {
			let success={mount:'分区已挂载',enable:'SMB 共享已开启',disable:'SMB 共享已关闭',username:'共享用户名已保存',
				password:'共享密码已更新',save:'共享密码已记住'};
			if (!snapshot.result?.ok) message=snapshot.result?.error || '操作失败，请刷新后重试';
			else message=snapshot.result.warning || (snapshot.result.closing ? null : success[action]);
			if (action=='enable' && share?.active) show_address=true;
		} else if (!part) message='没有检测到这个分区';
		if (action && type(target.changed)=='function') target.changed();
		if (active) {
			draw();
			if (share?.closing) close_timer.set(4000);
		}
	});
	if (!worker) message='系统正忙，请重试';
	if (active) ctx.defer(draw);
}

function open_editor(params) {
	opening_editor=true;
	ctx.open('ap_text',params);
}

function username_row() {
	if (!share.user) return;
	let edit=share.can_customize ? ()=>open_editor({kind:'text',title:t('共享用户名'),
		value:share.user,max_bytes:32,accept:name=>refresh('username',name)}) : null;
	list.item(t('共享用户名'),share.user,edit,edit ? t('编辑') : '');
}

function password_editor(action,enable_after_save) {
	let revision=share.revision;
	open_editor({kind:'secret',title:t(action=='password' || share.password_saved ? '修改共享密码' : '设置共享密码'),
		min_chars:8,max_chars:64,length_error:t('共享密码须为 8 至 64 个字符'),
		submit_label:t(enable_after_save || action=='enable' ? '开启' : '保存'),
		accept:password=>{
			if (action=='draft') {draft=password;message=null;}
			else refresh(action,password,revision,enable_after_save);
		}});
}

function password_row() {
	let info=share.password_saved ? '' : share.active ? '电脑下次连接时使用新密码' :
		(draft!=null ? '待开启，返回列表后清除' : '点此设置，8 至 64 个字符');
	let action=share.active ? 'password' : (share.can_remember_password ? 'save' : 'draft');
	list.item(t('共享密码'),t(info),()=>password_editor(action),
		t(share.active || share.password_saved || draft!=null ? '修改' : '设置'));
}

function autostart_row() {
	if (!share.can_remember_password || (part.protected && !share.enabled && !share.autostart)) return;
	let needs_password=!share.autostart && !share.password_saved;
	if (needs_password && share.enabled && !share.active) return;
	let tap=needs_password ? ()=>password_editor(share.active ? 'password' : 'save',true) :
		()=>refresh('autostart',!share.autostart);
	list.item(t('开机自动共享'),needs_password ? t('请先设置共享密码') : '',tap,
		t(share.autostart ? '已开启' : '已关闭'),share.autostart ? C.mint : C.muted);
}

function enable() {
	if (share.password_saved || draft!=null) refresh('enable',draft);
	else password_editor('enable');
}

draw=function() {
	list.clear(show_address && !worker);
	if (worker) {list.note(t('正在处理…'));return;}
	show_address=false;
	if (share?.active) {
		list.section(t('共享地址'));
		list.note(share.url || t('未获取到局域网地址'),share.url ? C.ink : C.gold);
	}
	if (message) list.note(t(message),C.gold);
	if (!part || !share) return;
	let network=!!ctx.params.remote;
	if (network) {
		let host=index(part.host,':')>=0 ? '['+part.host+']' : part.host;
		let info=part.label;
		if (ctx.params.duplicate) info+=' · '+(part.number ? '#'+part.number : substr(part.id,-8));
		list.item(host+':'+part.port,info,null,t(part.readonly ? '只读' : '读写'));
	} else {
		let info=(part.fs || t('未知格式'))+' · '+size_text(part.size);
		list.item(part.label || part.id,info,null,part.id);
	}
	autostart_row();
	if (share.enabled) {
		if (share.active) password_row();
		if (!share.active) list.note(t(share.reason || '共享已失效，请关闭后重新开启。'),C.gold);
		username_row();
		list.item(t('关闭 SMB 共享'),'',()=>refresh('disable'),'›',C.gold);
		if (!share.autostart) list.note(t(network ? '共享仅用于本次挂载，断开后需重新开启。' : '共享仅用于本次连接，重启或弹出后需重新开启。'));
		if (network) {list.note(part.path);list.note(part.target);}
		return;
	}
	if (part.protected && !share.closing) {list.note(t('系统正在使用这个分区。'),C.gold);return;}
	if (share.closing) list.note(t('已停止新连接。原有连接仍可访问，断开后会自动清理。'),C.gold);
	if ((share.available || share.can_remember_password) && (!network || part.number)) password_row();
	if (!network && !part.path) {
		list.item(t('挂载分区'),'',()=>refresh('mount'));
		username_row();
		return;
	}
	if (network && !part.number) list.note(t('请重新挂载网络硬盘再共享'),C.gold);
	else if (share.available) {
		list.item(t('开启 SMB 共享'),'',enable);
		username_row();
	} else {
		list.note(t(share.reason || '此分区无法共享'),C.gold);
		username_row();
	}
	if (network) list.note(part.path);
	list.item(t('挂载位置'),network ? part.target : part.path,null,t(part.readonly ? '只读' : '读写'));
};

function build(parent,context) {
	ctx=context;
	list=storage_list(parent,ctx,t('SMB 共享'),()=>{message=null;refresh();});
	close_timer=uloop.timer(-1,()=>{
		if (!active || !share?.closing || !part) return;
		if (ctx.params.remote ? share_remote_recorded(part) : share_recorded(part)) close_timer.set(4000);
		else refresh();
	});
}

return {build,enter:()=>{active=true;opening_editor=false;refresh();if (worker) draw();},leave:()=>{
	active=false;close_timer.set();
	if (!opening_editor) draft=null;
	opening_editor=false;
}};
