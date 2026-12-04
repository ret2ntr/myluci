'use strict';

import * as uloop from 'uloop';
import { C } from '../lib/console.uc';
import { t } from '../lib/i18n.uc';
import { remembered_disks } from '../lib/storage_memory.uc';
import { forget_remembered_disk } from '../lib/storage_share.uc';
import { storage_list, size_text } from '../lib/storage_view.uc';

let ctx,list,records,selected,worker,active,message,draw;
function refresh() {
	try {records=remembered_disks();} catch (_) {records=null;}
	draw();
}
function choose(id) {
	return () => {
		if (worker) return;
		selected=id; message=null;
		ctx.defer(refresh);
	};
}
function forget(id) {
	return () => {
		if (worker || selected!==id) return;
		message=null;
		worker=uloop.task(() => forget_remembered_disk(id), result => {
			worker=null;
			if (result?.ok) {
				selected=null;
				message=t('已忘记这块硬盘。');
			} else message=t(result?.error || '无法忘记这块硬盘，请重试。');
			if (active) refresh();
		});
		if (!worker) message=t('系统正忙，请重试');
		ctx.defer(draw);
	};
}
function name(disk) {return disk.name || t('USB 硬盘');}
function connection(disk) {
	if (disk.connected===true) return t('已连接');
	if (disk.connected===false) return t('未连接');
	return '';
}
draw=function() {
	list.clear();
	if (message) list.note(message,C.gold);
	if (worker) {list.note(t('正在处理…'));return;}
	if (type(records)!='array') {list.note(t('无法读取硬盘记录，请刷新。'),C.gold);return;}
	let counts={};
	for (let entry in records) counts[name(entry)]=(counts[name(entry)] ?? 0)+1;
	let disk=filter(records,entry=>entry.id===selected)[0];
	if (disk) {
		list.item(name(disk),size_text(disk.size),null,connection(disk));
		if (counts[name(disk)]>1) list.note(disk.id);
		list.note(t('将清除这块硬盘的记录和已记住的 SMB 用户名、密码。盘内文件会保留。'));
		list.item(t('确认忘记'),name(disk),forget(disk.id),'›',C.gold);
		list.item(t('取消'),'',choose(null));
		for (let volume in disk.volumes ?? [])
			if (volume.username) list.item(volume.label || t('共享用户名'),volume.username);
		return;
	}
	if (selected) {
		selected=null;
		list.note(t('这条硬盘记录已移除。'));
	}
	for (let entry in records) {
		let detail=size_text(entry.size);
		if (counts[name(entry)]>1)
			detail+=' · '+substr(entry.id,max(0,length(entry.id)-8));
		list.item(name(entry),detail,choose(entry.id),connection(entry) || '›');
	}
	if (!length(records)) list.note(t('还没有已记住的硬盘。'));
};
function build(parent,context) {
	ctx=context;
	list=storage_list(parent,ctx,t('已记住的硬盘'),refresh);
}
return {build,enter:()=>{active=true;refresh();},leave:()=>{active=false;}};
