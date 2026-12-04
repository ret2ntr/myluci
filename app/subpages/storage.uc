'use strict';
import * as uloop from 'uloop';
import * as fs from 'fs';
import { C } from '../lib/console.uc';
import { t } from '../lib/i18n.uc';
import { local_storage } from '../lib/storage_local.uc';
import { share_cleanup } from '../lib/storage_share.uc';
import { list_remote } from '../lib/storage_remote.uc';
import { storage_list, space_text, size_text } from '../lib/storage_view.uc';

let ctx, list, worker, timer, active, stamp, attachments, last_read;
function draw(snapshot) {
	let key=sprintf('%J',snapshot);
	if (key==stamp) return;
	stamp=key;
	list.clear();
	if (!snapshot) {list.note(t('无法读取存储信息'),C.gold);return;}
	list.item(t('内置存储'),space_text(snapshot.local.internal),null,
		t('已用 %s',size_text(snapshot.local.internal.used)));
	list.item(t('网络硬盘'),t('已挂载 %d 个网络硬盘',length(snapshot.remote)),
		() => ctx.open('storage_network',{}));
	for (let d in snapshot.local.disks)
		list.item(d.model || d.id,t('%s · %d 个分区',size_text(d.size),length(d.volumes)),
			() => ctx.open('storage_disk',{disk:d.key}),d.id);
	if (!length(snapshot.local.disks)) list.note(t('插入 USB 硬盘后会在这里显示。'));
	if (!snapshot.local.block) list.note(t('挂载本地硬盘需要 block-mount。'),C.gold);
}
function refresh(cleanup) {
	if (worker || !active) return;
	worker=uloop.task(() => {
		if (cleanup===true) share_cleanup();
		return {local:local_storage(),remote:list_remote()};
	},snapshot=>{
		worker=null;
		if (active) draw(snapshot);
	});
	if (!worker) draw(null);
}
// sysfs and mountinfo change on hotplug without waking an idle USB disk.
function attachment_state() {
	let parts=[];
	for (let d in fs.glob('/sys/class/block/sd*') ?? [])
		push(parts,d+':'+(fs.readfile(d+'/diskseq') ?? ''));
	return join(' ',parts)+'\n'+(fs.readfile('/proc/self/mountinfo') ?? '');
}
function tick() {
	if (!active) return;
	let now=time(), sig=attachment_state();
	if (!worker && (sig!==attachments || now-last_read>=60)) {
		attachments=sig; last_read=now; refresh();
	}
	timer.set(3500);
}
function build(parent,context) {
	ctx=context;
	list=storage_list(parent,ctx,t('存储'),refresh);
	timer=uloop.timer(-1,tick);
}
function enter() {
	active=true;stamp=null;attachments=attachment_state();last_read=time();
	list.clear();list.note(t('正在读取存储…'));refresh(true);timer.set(3500);
}
function leave() {active=false;timer.set();}
return {build,enter,leave};
