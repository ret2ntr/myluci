'use strict';
import * as uloop from 'uloop';
import { C } from '../lib/console.uc';
import { t } from '../lib/i18n.uc';
import { local_storage, eject_local } from '../lib/storage_local.uc';
import { share_recorded } from '../lib/storage_share.uc';
import { storage_list, size_text } from '../lib/storage_view.uc';

let ctx,list,disk,worker,active,confirm=false,ejected=false,message='',draw,refresh;
function open_volume(disk_key,volume_key) {
	return () => ctx.open('storage_volume',{disk:disk_key,volume:volume_key});
}
function start_eject() {
	if (worker) return;
	let key=ctx.params.disk;
	ejected=false; message='';
	worker=uloop.task(() => {
		let d=filter(local_storage().disks,x => x.key==key)[0];
		if (d) for (let v in d.volumes) if (v.path && share_recorded(v))
			return {ok:false,error:'请先关闭这块硬盘上的 SMB 共享'};
		return eject_local(key);
	},reply => {
		worker=null;
		ejected=!!reply?.ok;
		if (!ejected) message=t(reply?.error || '操作失败，请刷新后重试');
		if (active) refresh();
	});
	if (!worker) message=t('系统正忙，请重试');
	draw();
}
function eject() {
	if (worker) return;
	if (!confirm) {confirm=true;ctx.defer(draw);return;}
	confirm=false;
	ctx.defer(start_eject);
}
draw=function() {
	list.clear();
	if (message) list.note(message,C.gold);
	if (ejected) list.note(t('所有分区已卸载，可以拔出硬盘。'),C.mint);
	if (worker) {list.note(t('正在处理…'));return;}
	if (!disk) {list.note(t('没有检测到这块硬盘'));return;}
	list.item(disk.model || disk.id,size_text(disk.size),null,disk.id);
	if (confirm) {
		list.note(t('将卸载这块硬盘上的所有分区。请先结束文件传输。'));
		list.item(t('确认弹出'),'',eject,'›',C.gold);
		list.item(t('取消'),'',() => {confirm=false;ctx.defer(draw);});
		return;
	}
	for (let v in disk.volumes) {
		list.item(v.label || v.id,(v.fs || t('未知格式'))+' · '+size_text(v.size),
			open_volume(disk.key,v.key),v.path?t('已挂载'):t('未挂载'));
	}
	if (!disk.protected) list.item(t('安全弹出'),t('卸载所有分区'),eject,'›',C.gold);
	else list.note(t('请先关闭共享或其他正在使用此盘的服务，再弹出。'));
};
refresh=function() {
	if (worker) return;
	disk=filter(local_storage().disks,d => d.key===ctx.params.disk)[0];
	if (!disk) ejected=false;
	else if (ejected)
		for (let v in disk.volumes) if (v.path || length(v.paths)) ejected=false;
	draw();
};
function build(parent,context) {ctx=context;list=storage_list(parent,ctx,t('USB 硬盘'),refresh);}
return {build,enter:()=>{active=true;confirm=false;refresh();},leave:()=>{active=false;}};
