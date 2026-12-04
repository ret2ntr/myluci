'use strict';
import * as uloop from 'uloop';
import { C } from '../lib/console.uc';
import { t } from '../lib/i18n.uc';
import { resolve_local, mount_local } from '../lib/storage_local.uc';
import { share_enable, share_disable, share_status, share_set_username } from '../lib/storage_share.uc';
import { storage_list, size_text, space_text } from '../lib/storage_view.uc';

let ctx,list,part,share,worker,active,message='',draw,refresh;
function change(action,value) {
	if (worker) return;
	let disk=ctx.params.disk,key=ctx.params.volume;
	message='';
	worker=uloop.task(() => {
		let v=resolve_local(disk,key)?.volume;
		if (!v) return {ok:false,error:'没有检测到这个分区'};
		if (action=='mount') return mount_local(disk,key);
		if (action=='username') return share_set_username(v,value);
		return action=='share'?share_enable(v,value):share_disable(v);
	},reply => {
		worker=null;
		message=reply?.ok ? t(({mount:'分区已挂载',share:'SMB 共享已开启',username:'共享用户名已保存',unshare:'SMB 共享已关闭'})[action])
			: t(reply?.error || '操作失败，请刷新后重试');
		if (active) refresh();
	});
	if (!worker) message=t('系统正忙，请重试');
	if (active) ctx.defer(draw);
}
function username_row() {
	let edit=share?.can_customize ? () => ctx.open('ap_text',{kind:'text',title:t('共享用户名'),value:share.user,
		max_bytes:32,accept:name=>change('username',name)}) : null;
	if (share?.user) list.item(t('共享用户名'),share.user,edit,edit?t('编辑'):'');
}
function password_page() {
	ctx.open('ap_text',{kind:'secret',title:t('共享密码'),max_bytes:256,submit_label:t('开启'),
		accept:p=>change('share',p)});
}
draw=function() {
	list.clear();
	if (message) list.note(message,C.gold);
	if (worker) {list.note(t('正在处理…'));return;}
	if (!part) {list.note(t('没有检测到这个分区'));return;}
	list.item(part.label || part.id,(part.fs || t('未知格式'))+' · '+size_text(part.size),null,part.id);
	if (part.protected && !share?.enabled) {list.note(t('系统正在使用这个分区。'));return;}
	if (!part.path) {list.item(t('挂载分区'),'',()=>change('mount'));username_row();return;}
	list.item(t('挂载位置'),part.path,null,part.readonly?t('只读'):'');
	list.item(t('可用空间'),space_text(part));
	list.item(t('已用空间'),size_text(part.used));
	if (share?.enabled) {
		if (share.active && share.url) list.note(share.url,C.mint);
		if (!share.active) list.note(t(share.reason || '共享已失效，请关闭后重新开启。'),C.gold);
		list.note(t('共享仅用于本次连接，重启或弹出后需重新开启。'));
		username_row();
		list.item(t('关闭 SMB 共享'),'',()=>change('unshare'),'›',C.gold);
	} else if (share?.available) {
		list.item(t('开启 SMB 共享'),t('本次连接共享，设置独立密码'),password_page);
		list.note(t('共享密码为 8 至 64 个可打印字符。'));
		username_row();
	} else list.note(t(share?.reason || '此分区无法共享'),C.gold);
};
refresh=function() {
	if (worker) {draw();return;}
	part=resolve_local(ctx.params.disk,ctx.params.volume)?.volume;
	share=part ? share_status(part) : null;
	draw();
};
function build(parent,context) {ctx=context;list=storage_list(parent,ctx,t('硬盘分区'),refresh);}
return {build,enter:()=>{active=true;refresh();},leave:()=>{active=false;}};
