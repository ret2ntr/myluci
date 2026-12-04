'use strict';
import * as fs from 'fs';
import * as uloop from 'uloop';
import { local_storage } from './storage_local.uc';
import { remember_disks } from './storage_memory.uc';

let timer,task,seen,saved,failures=0,wait=0,settling=0;

// diskseq changes on reattachment, even when Linux reuses the same device name.
// Kernel attributes can be read without probing filesystems on an idle drive.
function attachments() {
	let rows=[];
	for (let path in sort(fs.glob('/sys/class/block/sd*') ?? [])) {
		let target=fs.realpath(path);
		if (!target || !match(target,/\/usb[0-9]+\//)) continue;
		push(rows,[path,fs.readfile(path+'/diskseq'),fs.readfile(path+'/size'),fs.readfile(path+'/start')]);
	}
	return length(rows) ? sprintf('%J',[!!fs.access('/sbin/block','x'),rows]) : '';
}

function observe(stamp,attempt) {
	let state=local_storage();
	if (attachments()!==stamp || !length(state.disks)) return {ok:false};
	// Give a newly registered device time to publish its partition/filesystem
	// metadata. Blank media eventually falls back to its hardware identity.
	if (state.block && attempt<4)
		for (let d in state.disks) for (let v in d.volumes)
			if (!v.fs && !v.uuid) return {settling:true};
	return remember_disks(state.disks);
}

function retry() {
	failures=min(failures+1,5);
	wait=1 << (failures-1);
}

function tick() {
	let stamp=attachments();
	if (stamp!==seen) {seen=stamp;saved=null;failures=0;wait=0;settling=0;}
	if (task && task.finished()) {task=null;retry();}
	if (!task && stamp && stamp!==saved) {
		if (wait) wait--;
		else {
			let attempt=settling;
			task=uloop.task(()=>observe(stamp,attempt),reply=>{
				task=null;
				if (stamp!==seen) return;
				if (reply?.ok) saved=stamp;
				else {if (reply?.settling) settling++;retry();}
			});
			if (!task) retry();
		}
	}
	timer.set(3000);
}

export function watch_storage_memory() {
	if (timer) return;
	timer=uloop.timer(-1,tick);
	timer.set(100);
};
