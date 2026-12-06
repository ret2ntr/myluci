'use strict';
import * as uloop from 'uloop';
import { C } from '../lib/console.uc';
import { t } from '../lib/i18n.uc';
import { attachment_state, local_storage } from '../lib/storage_local.uc';
import { share_recorded, share_status, share_remote_recorded, share_remote_status } from '../lib/storage_share.uc';
import { list_remote, remote_protocols } from '../lib/storage_remote.uc';
import { storage_list, size_text } from '../lib/storage_view.uc';

let ctx,list,worker,timer,active,attachments,stamp,last_read,changed;

function recorded_state(s) {
	return s.closing ? '已停止新连接' : (s.active ? '已共享' : '共享已中断');
}

function read_shares() {
	let disks=[];
	for (let disk in local_storage().disks) {
		let volumes=[];
		for (let v in disk.volumes) {
			let share=share_recorded(v) ? share_status(v) : null;
			let state=share ? recorded_state(share) : (v.path ? '未共享' : '未挂载');
			push(volumes,{id:v.id,key:v.key,label:v.label,fs:v.fs,size:v.size,state,share_url:share?.url});
		}
		push(disks,{id:disk.id,key:disk.key,model:disk.model,volumes});
	}
	let network=list_remote();
	if (length(network)) {
		let protocols={},counts={};
		for (let p in remote_protocols()) protocols[p.id]=p.label;
		for (let item in network) {
			let host=index(item.host,':')>=0 ? '['+item.host+']' : item.host;
			let path=index(item.path,'/')==0 ? item.path : '/'+item.path;
			item.title=host+':'+item.port+path;
			counts[item.title]=(counts[item.title] ?? 0)+1;
			item.label=protocols[item.protocol] || item.protocol;
			let share=share_remote_recorded(item) ? share_remote_status(item) : null;
			item.state=share ? recorded_state(share) : '未共享';
			item.share_url=share?.url;
		}
		for (let item in network) item.duplicate=counts[item.title]>1;
	}
	return {disks,network};
}

function open_volume(disk,volume) {
	return ()=>ctx.open('storage_share',{disk,volume,changed});
}

function open_network(item) {
	return ()=>ctx.open('storage_share',{remote:item.id,number:item.number,instance:item.instance,duplicate:item.duplicate,changed});
}

function state_color(state) {
	return state=='已共享' ? C.mint : (state=='共享已中断' ? C.gold : C.muted);
}

function volume_row(disk,v,name) {
	let info=(name!=v.id ? v.id+' · ' : '')+(v.fs || t('未知格式'))+' · '+size_text(v.size);
	list.item(name,v.share_url || info,open_volume(disk.key,v.key),t(v.state),state_color(v.state));
}

function usb_rows(disks) {
	list.section(t('本地 USB 硬盘'));
	if (!length(disks)) list.note(t('插入 USB 硬盘后会在这里显示。'));
	let groups=[],counts={};
	for (let disk in disks) {
		if (length(disk.volumes)==1) {
			let v=disk.volumes[0];
			volume_row(disk,v,v.label || disk.model || v.id);
		} else {
			push(groups,disk);
			let name=disk.model || disk.id;
			counts[name]=(counts[name] ?? 0)+1;
		}
	}
	for (let disk in groups) {
		let name=disk.model || disk.id;
		list.section(counts[name]>1 ? name+' · '+disk.id : name);
		for (let v in disk.volumes) volume_row(disk,v,v.label || v.id);
	}
}

function draw(snapshot) {
	let next=sprintf('%J',snapshot);
	if (next===stamp) return;
	stamp=next;
	list.clear();
	if (!snapshot) {list.note(t('无法读取存储信息'),C.gold);return;}
	usb_rows(snapshot.disks);
	list.section(t('网络硬盘'));
	if (!length(snapshot.network)) list.note(t('当前没有已挂载的网络硬盘'));
	for (let item in snapshot.network) {
		let info=item.label+' · '+t(item.readonly ? '只读' : '读写');
		if (item.duplicate) info+=' · '+(item.number ? '#'+item.number : substr(item.id,-8));
		list.item(item.title,item.share_url || info,open_network(item),t(item.state),state_color(item.state));
	}
}

function refresh() {
	if (!active || worker) return;
	attachments=attachment_state(); last_read=time();
	worker=uloop.task(read_shares,snapshot=>{
		worker=null;
		if (active) draw(snapshot);
	});
	if (!worker) ctx.defer(()=>draw(null));
}

changed=function() {
	attachments=null;
	if (active) refresh();
};

function tick() {
	if (!active) return;
	if (attachments!==attachment_state() || time()-last_read>=60) refresh();
	timer.set(3500);
}

function build(parent,context) {
	ctx=context;
	list=storage_list(parent,ctx,t('SMB 共享'),refresh);
	timer=uloop.timer(-1,tick);
}

function enter() {
	active=true;
	if (!stamp) {list.clear();list.note(t('正在读取存储…'));}
	refresh();timer.set(3500);
}

return {build,enter,leave:()=>{active=false;timer.set();}};
