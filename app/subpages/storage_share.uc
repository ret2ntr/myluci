'use strict';
import * as uloop from 'uloop';
import { C } from '../lib/console.uc';
import { t } from '../lib/i18n.uc';
import { resolve_local, mount_local } from '../lib/storage_local.uc';
import { share_enable, share_disable, share_status, share_set_username } from '../lib/storage_share.uc';
import { share_remote_enable, share_remote_disable, share_remote_status } from '../lib/storage_share.uc';
import { resolve_remote, remote_protocols } from '../lib/storage_remote.uc';
import { storage_list, size_text } from '../lib/storage_view.uc';

let ctx,list,part,share,worker,active,message,draw;

function local_share(action,value,disk,key) {
	let v=resolve_local(disk,key)?.volume;
	if (!v) return {error:'没有检测到这个分区'};
	let result;
	switch (action) {
	case 'mount': result=mount_local(disk,key); break;
	case 'enable': result=share_enable(v,value); break;
	case 'disable': result=share_disable(v); break;
	case 'username': result=share_set_username(v,value); break;
	}
	if (result) v=resolve_local(disk,key)?.volume;
	return {part:v,share:v ? share_status(v) : null,result};
}

function network_share(action,value,id,number) {
	let changed='网络挂载已变化，请返回列表重新选择。';
	let item=resolve_remote(id);
	if (!item || item.number!==number) return {error:changed};
	if (!number && action) return {error:'请重新挂载网络硬盘再共享'};
	let result;
	if (action=='enable') result=share_remote_enable(item,value);
	else if (action=='disable') result=share_remote_disable(item);
	if (result) {
		item=resolve_remote(id);
		if (!item || item.number!==number) return {error:changed};
	}
	item.label=filter(remote_protocols(),p=>p.id===item.protocol)[0]?.label || item.protocol;
	return {part:item,share:share_remote_status(item),result};
}

function refresh(action,value) {
	if (worker) return;
	let target=ctx.params;
	worker=uloop.task(()=>target.remote ? network_share(action,value,target.remote,target.number) :
		local_share(action,value,target.disk,target.volume),snapshot=>{
		worker=null;
		part=snapshot?.part;share=snapshot?.share;
		if (!snapshot || snapshot.error) message=snapshot?.error || '无法读取存储信息';
		else if (action) {
			let success={mount:'分区已挂载',enable:'SMB 共享已开启',disable:'SMB 共享已关闭',username:'共享用户名已保存'};
			message=snapshot.result?.ok ? success[action] : (snapshot.result?.error || '操作失败，请刷新后重试');
		} else if (!part) message='没有检测到这个分区';
		if (action && type(target.changed)=='function') target.changed();
		if (active) draw();
	});
	if (!worker) message='系统正忙，请重试';
	if (active) ctx.defer(draw);
}

function username_row() {
	if (!share.user) return;
	let edit=share.can_customize ? ()=>ctx.open('ap_text',{kind:'text',title:t('共享用户名'),
		value:share.user,max_bytes:32,accept:name=>refresh('username',name)}) : null;
	list.item(t('共享用户名'),share.user,edit,edit ? t('编辑') : '');
}

function password_page() {
	ctx.open('ap_text',{kind:'secret',title:t('共享密码'),max_bytes:256,submit_label:t('开启'),
		accept:password=>refresh('enable',password)});
}

draw=function() {
	list.clear();
	if (worker) {list.note(t('正在处理…'));return;}
	if (message) list.note(t(message),C.gold);
	if (!part || !share) return;
	let network=!!ctx.params.remote;
	if (network) {
		let host=index(part.host,':')>=0 ? '['+part.host+']' : part.host;
		let info=part.label;
		if (ctx.params.duplicate) info+=' · '+(part.number ? '#'+part.number : substr(part.id,-8));
		list.item(host+':'+part.port,info,null,t(part.readonly ? '只读' : '读写'));
		list.note(part.path);
	} else {
		let info=(part.fs || t('未知格式'))+' · '+size_text(part.size);
		list.item(part.label || part.id,info,null,part.id);
	}
	if (share.enabled) {
		if (share.active && share.url) list.note(share.url,C.mint);
		if (!share.active) list.note(t(share.reason || '共享已失效，请关闭后重新开启。'),C.gold);
		username_row();
		list.item(t('关闭 SMB 共享'),'',()=>refresh('disable'),'›',C.gold);
		list.note(t(network ? '共享仅用于本次挂载，断开后需重新开启。' : '共享仅用于本次连接，重启或弹出后需重新开启。'));
		if (network) list.note(part.target);
		return;
	}
	if (part.protected) {list.note(t('系统正在使用这个分区。'),C.gold);return;}
	if (!network && !part.path) {
		list.item(t('挂载分区'),'',()=>refresh('mount'));
		username_row();
		return;
	}
	list.item(t('挂载位置'),network ? part.target : part.path,null,t(part.readonly ? '只读' : '读写'));
	if (network && !part.number) list.note(t('请重新挂载网络硬盘再共享'),C.gold);
	else if (share.available) {
		list.item(t('开启 SMB 共享'),t('设置电脑访问这份共享时使用的密码'),password_page);
		username_row();
		list.note(t('共享密码为 8 至 64 个可打印字符。'));
	} else {
		list.note(t(share.reason || '此分区无法共享'),C.gold);
		username_row();
	}
};

function build(parent,context) {
	ctx=context;
	list=storage_list(parent,ctx,t('SMB 共享'),()=>{message=null;refresh();});
}

return {build,enter:()=>{active=true;refresh();if (worker) draw();},leave:()=>{active=false;}};
