'use strict';
import * as uloop from 'uloop';
import { C } from '../lib/console.uc';
import { t } from '../lib/i18n.uc';
import { resolve_local, mount_local } from '../lib/storage_local.uc';
import { storage_list, size_text, space_text } from '../lib/storage_view.uc';

let ctx,list,part,worker,active,message,draw;

function refresh(mount) {
	if (worker) return;
	let disk=ctx.params.disk,key=ctx.params.volume;
	worker=uloop.task(()=>{
		let result=mount===true ? mount_local(disk,key) : null;
		return {part:resolve_local(disk,key)?.volume,result};
	},snapshot=>{
		worker=null;
		part=snapshot?.part;
		if (!snapshot) message='无法读取存储信息';
		else if (mount===true) message=snapshot.result?.ok ? '分区已挂载' : (snapshot.result?.error || '操作失败，请刷新后重试');
		else message=null;
		if (active) draw();
	});
	if (!worker) message='系统正忙，请重试';
	if (active) ctx.defer(draw);
}

draw=function() {
	list.clear();
	if (worker) {list.note(t('正在处理…'));return;}
	if (message) list.note(t(message),C.gold);
	if (!part) {list.note(t('没有检测到这个分区'));return;}
	list.item(part.label || part.id,(part.fs || t('未知格式'))+' · '+size_text(part.size),null,part.id);
	if (!part.path) {
		if (part.protected) list.note(t('系统正在使用这个分区。'));
		else list.item(t('挂载分区'),'',()=>refresh(true));
		return;
	}
	list.item(t('挂载位置'),part.path,null,part.readonly ? t('只读') : '');
	list.item(t('可用空间'),space_text(part));
	list.item(t('已用空间'),size_text(part.used));
};

function build(parent,context) {ctx=context;list=storage_list(parent,ctx,t('硬盘分区'),refresh);}
return {build,enter:()=>{active=true;refresh();if (worker) draw();},leave:()=>{active=false;}};
