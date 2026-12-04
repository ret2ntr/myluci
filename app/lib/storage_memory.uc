'use strict';
import * as fs from 'fs';
import { sha256 } from 'digest';
import { resolve_local, local_storage } from './storage_local.uc';

const folder='/etc/glinet-panel-disks', runtime='/var/run/glinet-panel-disks';
const database=folder+'/devices.json', ignored=runtime+'/forgotten.json';
const failure='无法保存硬盘记录，请重试', unidentified='无法可靠识别这个分区';
const fail=error=>({ok:false,error});

function token(s) {return substr(sha256(sprintf('%J',s)),0,32);}
function uuid(part) {
	let s=part?.uuid;
	return type(s)=='string' && match(s,/^[a-zA-Z0-9-]{1,96}$/) ? lc(s) : null;
}
export function volume_identity(part) {
	let fsid=uuid(part), hw=part?.hardware_id;
	if (fsid) return token(['volume',hw || '',fsid]);
	if (hw && type(part.partition)=='int' && part.partition>=0) return token(['slot',hw,part.partition]);
	return null;
};
export function disk_identity(disk) {
	if (disk?.hardware_id) return token(['drive',disk.hardware_id]);
	let fsids=sort(filter(map(disk?.volumes ?? [],uuid),id=>!!id));
	return length(fsids) ? token(['filesystems',fsids]) : null;
};

function private_dir(dir) {
	let s=fs.lstat(dir);
	if (!s && fs.mkdir(dir,0700)) s=fs.lstat(dir);
	return s && s.type=='directory' && s.uid==0 && !(s.mode & 0077);
}
function read_map(path) {
	let s=fs.lstat(path);
	if (!s) return fs.access(fs.dirname(path),'r') || !fs.lstat(fs.dirname(path)) ? {} : null;
	if (s.type!='file' || s.uid!=0 || (s.mode & 0077)) return null;
	let data;
	try {data=json(fs.readfile(path));} catch (_) {return null;}
	return type(data)=='object' ? data : null;
}
function write_map(path,data) {
	let parent=fs.dirname(path);
	if (!private_dir(parent)) return false;
	let temp=fs.mkdtemp(parent+'/.save-XXXXXX');
	if (!temp) return false;
	let file=temp+'/new', f=fs.open(file,'wxe',0600), ok=false;
	if (f) {
		let bytes=sprintf('%J',data);
		ok=f.write(bytes)==length(bytes);
		ok=f.close() && ok && fs.rename(file,path);
	}
	fs.unlink(file);fs.rmdir(temp);
	return !!ok;
}
// All observers and UI writers merge under the same lock. Only actual changes
// are written to flash. The suppression list lasts for one kernel attachment.
function locked(fn) {
	if (!private_dir(runtime)) return fail(failure);
	let f=fs.open(runtime+'/lock','ae',0600);
	if (!f || !f.lock('x')) {f?.close();return fail(failure);}
	let result;
	try {result=fn();} catch (_) {result=fail(failure);}
	f.close();
	return result;
}
function describe(d,id,previous) {
	let parts=[...(previous?.volumes ?? [])];
	for (let v in d.volumes) {
		let vid=volume_identity(v);
		if (!vid) continue;
		let old=filter(parts,p=>p.id===vid)[0];
		if (old) {if (v.label) old.label=v.label;}
		else push(parts,{id:vid,label:v.label || v.id,username:null});
	}
	let name=(length(d.volumes)==1 ? d.volumes[0].label : null) || d.model || d.id;
	return {id,name,size:d.size,volumes:parts};
}
export function remember_disks(disks) {
	if (!length(disks)) return {ok:true};
	return locked(()=>{
		let data=read_map(database),skip=read_map(ignored);
		if (!data || !skip) return fail(failure);
		let dirty=false;
		for (let d in disks) {
			let id=disk_identity(d);
			if (!id || skip[id]===d.key || !match(d.id ?? '',/^sd[a-z]+$/)) continue;
			// A background scan may outlive this attachment. An offline Forget
			// must not be undone by a stale worker after it acquires this lock.
			let seq=trim(fs.readfile('/sys/class/block/'+d.id+'/diskseq') ?? '');
			if (!seq || d.key!==d.id+':'+seq) continue;
			let before=sprintf('%J',data[id]);
			data[id]=describe(d,id,data[id]);
			if (sprintf('%J',data[id])!==before) dirty=true;
		}
		return !dirty || write_map(database,data) ? {ok:true} : fail(failure);
	});
};
export function remembered_disks() {
	let data=read_map(database);
	if (!data) return null;
	let entries=filter(values(data),r=>type(r)=='object' && type(r.id)=='string' && type(r.volumes)=='array');
	return sort(entries,(a,b)=>a.name<b.name?-1:(a.name>b.name?1:0));
};
export function saved_username(part) {
	let vid=volume_identity(part);
	if (vid) for (let d in remembered_disks() ?? [])
		for (let p in d.volumes) if (p.id===vid) return p.username;
	return null;
};
export function store_username(part,username) {
	let vid=volume_identity(part);
	if (!vid) return fail(unidentified);
	return locked(()=>{
		let current=resolve_local(part.disk,part.key), id=disk_identity(current?.disk);
		if (!id || volume_identity(current.volume)!==vid) return fail('硬盘已变化，请刷新');
		let data=read_map(database),skip=read_map(ignored);
		if (!data || !skip) return fail(failure);
		for (let d in values(data)) for (let p in d.volumes)
			if (p.id!==vid && p.username===username) return fail('该共享用户名已用于其他分区');
		let disk=describe(current.disk,id,data[id]);
		for (let p in disk.volumes) if (p.id===vid) p.username=username;
		if (id in skip) {
			delete skip[id];
			if (!write_map(ignored,skip)) return fail(failure);
		}
		data[id]=disk;
		return write_map(database,data) ? {ok:true} : fail(failure);
	});
};
export function forget_disk(id) {
	if (type(id)!='string' || !match(id,/^[0-9a-f]{32}$/)) return fail(failure);
	return locked(()=>{
		let data=read_map(database),skip=read_map(ignored);
		if (!data || !skip) return fail(failure);
		if (!(id in data)) return {ok:true};
		for (let d in local_storage().disks) if (disk_identity(d)===id) {
			skip[id]=d.key;
			if (!write_map(ignored,skip)) return fail(failure);
		}
		delete data[id];
		return write_map(database,data) ? {ok:true} : fail(failure);
	});
};
