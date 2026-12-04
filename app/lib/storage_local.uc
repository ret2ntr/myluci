'use strict';
import * as fs from 'fs';
import { sha256 } from 'digest';

const sys = '/sys/class/block/', usb = '/mnt/usb', marker = '/.panel-volume';
const drivers = { ext2:'ext2', ext3:'ext3', ext4:'ext4', vfat:'vfat', exfat:'exfat', ntfs:'ntfs3', ntfs3:'ntfs3' };
const changed = '硬盘已变化，请刷新';
const protected_error = '系统、共享或其他服务正在使用此硬盘';
const busy = '磁盘忙，请关闭正在使用的文件后重试';

function field(path) { return trim(fs.readfile(path) ?? ''); }
function fail(error) { return {ok:false,error}; }
function usage(path) {
	let s = fs.statvfs(path);
	return {path,total:s ? s.blocks*s.frsize : null,used:s ? (s.blocks-s.bfree)*s.frsize : null,
		free:s ? s.bavail*s.frsize : null};
}

// The kernel escapes whitespace and backslashes in /proc mount paths.
function unescape_path(s) {
	return replace(s,/\\([0-7]{3})/g,(_,octal) => chr(int(octal,8)));
}

function mount_table() {
	let text = fs.readfile('/proc/self/mountinfo'), rows = [];
	if (!text) return null;
	for (let line in split(trim(text),'\n')) {
		let halves = split(line,' - ');
		let left = split(halves[0],' '), right = split(halves[1] ?? '',' ');
		if (length(left) < 6 || length(right) < 3) return null;
		push(rows,{id:left[0],parent:left[1],dev:left[2],path:unescape_path(left[4]),
			readonly:'ro' in split(left[5],','),fs:right[0],source:unescape_path(right[1])});
	}
	return rows;
}

function active_swaps() {
	let table = fs.readfile('/proc/swaps');
	// Without CONFIG_SWAP the proc entry does not exist.
	if (table == null) return fs.lstat('/proc/swaps') ? null : [];
	let entries = [];
	for (let line in slice(split(trim(table),'\n'),1)) {
		let s = match(line,/^([^ \t]+)[ \t]+(partition|file)[ \t]/);
		if (!s) return null;
		let path = unescape_path(s[1]), stat = fs.stat(path);
		push(entries,{path:fs.realpath(path) ?? path,dev:s[2]=='file' && stat?.dev ?
			sprintf('%d:%d',stat.dev.major,stat.dev.minor) : null});
	}
	return entries;
}

function probe(id) {
	// Probe one device at a time. Treat the label as opaque media data: it can
	// contain spaces, quotes and other strings resembling block info fields.
	let pipe = fs.popen(['/sbin/block','info','/dev/'+id],'r');
	if (!pipe) return {};
	let line = trim(pipe.read(4096) ?? ''), rc = pipe.close();
	if (rc != 0 || index(line,'/dev/'+id+': ') != 0) return {};
	let kind = match(line,/ TYPE="([a-zA-Z0-9._-]+)"$/);
	let uuid = match(line,/^\/dev\/[^:]+: UUID="([a-zA-Z0-9-]+)"/);
	let label = match(line,/ LABEL="([^"\r\n]*)"/);
	return {fs:kind?.[1],uuid:uuid?.[1],label:label?.[1]};
}

function hardware_id(root) {
	let wwid=field(root+'/device/wwid') || field(root+'/wwid');
	if (wwid && !match(wwid,/^(0x|naa\.|eui\.)?0+$/i)) return sha256('wwid:'+wwid);
	// Use the disk's own USB device, never a parent hub's serial number.
	while (match(root,/\/usb[0-9]+\//)) {
		let vendor=field(root+'/idVendor'), product=field(root+'/idProduct');
		if (vendor && product) {
			let serial=field(root+'/serial');
			return serial && !match(serial,/^0+$/) ? sha256(sprintf('%J',[vendor,product,serial])) : null;
		}
		root=fs.dirname(root);
	}
	return null;
}

// Poll sysfs and mountinfo for hotplug changes without waking an idle USB disk.
export function attachment_state() {
	let parts=[];
	for (let d in fs.glob(sys+'sd*') ?? [])
		push(parts,d+':'+(fs.readfile(d+'/diskseq') ?? ''));
	return join(' ',parts)+'\n'+(fs.readfile('/proc/self/mountinfo') ?? '');
};

function usb_disks() {
	let disks = [];
	for (let id in fs.lsdir(sys) ?? []) {
		if (!match(id,/^sd[a-z]+$/)) continue;
		let root = fs.realpath(sys+id);
		if (!root || !match(root,/\/usb[0-9]+\//) || fs.basename(root)!=id) continue;
		let seq = field(root+'/diskseq'), dev = field(root+'/dev');
		if (!match(seq,/^[0-9]+$/) || !match(dev,/^[0-9]+:[0-9]+$/)) continue;
		let parts = [];
		for (let child in fs.lsdir(root) ?? [])
			if (match(child,/^sd[a-z]+[0-9]+$/) && fs.realpath(sys+child)==root+'/'+child &&
			    match(field(root+'/'+child+'/partition'),/^[0-9]+$/)) push(parts,child);
		push(disks,{id,key:id+':'+seq,seq,hardware_id:hardware_id(root),model:field(root+'/device/model') || id,
			size:int(field(root+'/size'))*512,parts:length(parts) ? parts : [id],
			protected:false,volumes:[]});
	}
	return disks;
}

function data_path(path) {
	return index(path,'/mnt/')==0 && fs.realpath(path)==path;
}

function held(id) {
	let holders=fs.lsdir(sys+id+'/holders');
	return holders == null || length(holders)>0;
}

function scan(force) {
	let disks=usb_disks(), table=mount_table(), swaps=active_swaps(), block=!!fs.access('/sbin/block','x');
	// block info probes the media. Reuse metadata while viewing a continuously
	// connected drive; every user action requests a new probe.
	let cache=global.myluci_usb_probe ??= {}, next={};
	for (let d in disks) {
		d.protected=table==null || swaps==null || held(d.id);
		let shared=false;
		for (let id in d.parts) {
			let root=sys+id, dev=field(root+'/dev'), size=int(field(root+'/size'))*512;
			let key=d.key+':'+id+':'+field(root+'/start')+':'+size;
			let meta = !block ? {} : (!force && cache[key] ? cache[key] : probe(id));
			next[key]=meta;
			let mounts = filter(table ?? [], m => m.dev==dev || m.source=='/dev/'+id);
			let paths=map(mounts,m=>m.path);
			let p=null;
			for (let m in mounts) if (data_path(m.path)) {p=m;break;}
			let guarded=!match(dev,/^[0-9]+:[0-9]+$/) || held(id), pinned=false;
			for (let m in mounts) {
				if (match(m.path,/^\/tmp\/myluci-smb\/[0-9a-f]{20}$/)) pinned=true;
				else if (!data_path(m.path)) guarded=true;
				if (m.fs=='btrfs') guarded=true;
			}
			for (let swap in swaps ?? [])
				if (swap.dev==dev || swap.path=='/dev/'+id) guarded=true;
			let v={id,key,disk:d.key,dev,model:d.model,hardware_id:d.hardware_id,
				partition:id==d.id ? 0 : int(field(root+'/partition')),label:meta.label,uuid:meta.uuid,fs:meta.fs ?? p?.fs,
				size,paths,path:p?.path,protected:!!(guarded || pinned),readonly:!!(p?.readonly || field(root+'/ro')=='1'),
				total:null,used:null,free:null};
			if (p) {let s=usage(p.path); v.total=s.total;v.used=s.used;v.free=s.free;}
			if (guarded) d.protected=true;
			if (pinned) shared=true;
			push(d.volumes,v);
		}
		// A whole-device consumer can coexist with a visible partition table.
		let diskdev=field(sys+d.id+'/dev');
		if (!(d.id in d.parts)) {
			for (let m in table ?? []) if (m.dev==diskdev || m.source=='/dev/'+d.id) d.protected=true;
			for (let s in swaps ?? []) if (s.dev==diskdev || s.path=='/dev/'+d.id) d.protected=true;
		}
		// Btrfs can span multiple physical disks while mountinfo names only one.
		for (let f in fs.glob('/sys/fs/btrfs/*/devices/*/dev') ?? []) {
			let device=field(f);
			if (device==diskdev) d.protected=true;
			for (let v in d.volumes) if (device==v.dev) d.protected=true;
		}
		for (let v in d.volumes) {
			v.share_pin_only=v.protected && !d.protected;
			if (d.protected) v.protected=true;
		}
		// A panel SMB bind pins its own partition and prevents whole-drive eject.
		// Other data partitions on the same drive remain independently usable.
		if (shared) d.protected=true;
	}
	global.myluci_usb_probe=next;
	return {disks,table,block};
}

export function local_storage() {
	let result=scan(false);
	return {disks:result.disks,block:result.block,internal:usage(fs.stat('/overlay') ? '/overlay' : '/')};
};

function find_volume(disks,disk_key,volume_key) {
	for (let disk in disks) if (disk.key===disk_key)
		for (let volume in disk.volumes) if (volume.key===volume_key) return {disk,volume};
	return null;
}

export function resolve_local(disk_key,volume_key) {
	return find_volume(scan(false).disks,disk_key,volume_key);
};

function component(raw) {
	if (!raw || index(raw,chr(0))>=0) return '';
	let name=replace(raw,/[[:cntrl:]\\\/:*?"<>|]+/g,'-');
	let end=min(length(name),96);
	// Truncate at a UTF-8 boundary, including when the cut lands inside a CJK glyph.
	while (end>0 && end<length(name) && (ord(name,end)&0xc0)==0x80) end--;
	return replace(substr(name,0,end),/^[. -]+|[. -]+$/g,'');
}

function owner(volume) {
	// Only an exact marker in the underlying directory allows reuse or cleanup.
	return sprintf('%J',[volume.hardware_id,volume.uuid,volume.partition,
		volume.hardware_id || volume.uuid ? null : volume.key]);
}

function safe_dir(path) {
	let s=fs.lstat(path);
	return s?.type=='directory' && s.uid==0 && !s.perm.group_write && !s.perm.other_write &&
		fs.realpath(path)==path;
}

function owned_dir(path,v) {
	if (!safe_dir(path)) return false;
	let m=fs.lstat(path+marker), expected=owner(v);
	if (m?.type!='file' || m.uid!=0 || m.perm.group_write || m.perm.other_write ||
	    m.size!=length(expected) || fs.readfile(path+marker)!==expected) return false;
	let names=fs.lsdir(path);
	return names!=null && length(names)==1;
}

function release_dir(path,v) {
	if (fs.dirname(path)!=usb) return;
	let table=mount_table();
	if (!table) return;
	for (let m in table) if (m.path==path || m.path==usb || m.path=='/mnt') return;
	if (owned_dir(path,v) && fs.unlink(path+marker)) fs.rmdir(path);
}

function mount_path(d,v,table) {
	for (let m in table) if (m.path==usb || m.path=='/mnt') return null;
	if (!safe_dir('/mnt')) return null;
	if (!fs.lstat(usb)) fs.mkdir(usb,0755);
	if (!safe_dir(usb)) return null;
	let model=d.model!=d.id ? component(d.model) : '';
	let name=component(v.label) || (model && length(d.parts)>1 ? model+'-p'+v.partition : model) || v.uuid || v.id;
	let suffix=v.uuid || (v.hardware_id ? substr(v.hardware_id,0,12)+'-p'+v.partition : v.id);
	let taken={};
	for (let m in table) taken[m.path]=true;
	for (let leaf in [name,name+'-'+suffix,name+'-'+suffix+'-'+v.id]) {
		let path=usb+'/'+leaf;
		if (taken[path]) continue;
		if (fs.mkdir(path,0700)) {
			if (fs.writefile(path+marker,owner(v))) return path;
			fs.unlink(path+marker);fs.rmdir(path);
			return null;
		}
		if (owned_dir(path,v)) return path;
	}
	return null;
}

function mount_volume(disk_key,volume_key) {
	let state=scan(true), entry=find_volume(state.disks,disk_key,volume_key);
	if (!entry) return fail(changed);
	let d=entry.disk,v=entry.volume;
	if (v.protected) return fail(protected_error);
	if (v.path) return {ok:true};
	if (!state.block) return fail('缺少硬盘识别工具 block-mount');
	let driver=drivers[v.fs];
	if (!driver) return fail('分区格式未知或不支持挂载');
	let node='/dev/'+v.id;
	if (fs.lstat(node)?.type!='block') return fail(changed);
	let path=mount_path(d,v,state.table);
	if (!path) return fail('挂载目录不可用');
	if (field(sys+d.id+'/diskseq')!==d.seq || field(sys+v.id+'/dev')!==v.dev) {
		release_dir(path,v);return fail(changed);
	}
	let opts='nodev,nosuid,noexec'+(v.readonly?',ro':'');
	if (driver=='vfat' || driver=='exfat' || driver=='ntfs3') opts+=',uid=0,gid=0,fmask=0133,dmask=0022';
	if (system(['/bin/mount','-t',driver,'-o',opts,node,path])!=0) {
		release_dir(path,v);
		return fail('挂载失败，请检查文件系统和驱动');
	}
	let fresh=resolve_local(disk_key,volume_key);
	return fresh?.volume.path==path ? {ok:true} : fail(changed);
}

function eject(disk_key) {
	let state=scan(true),disk;
	for (let d in state.disks) if (d.key===disk_key) {disk=d;break;}
	if (!disk) return fail(changed);
	if (disk.protected) return fail(protected_error);
	let owned={};
	for (let v in disk.volumes) for (let path in v.paths) owned[path]=v;
	// Never unmount a filesystem stacked over the selected disk or a foreign
	// child mount. Deepest first also handles explicitly nested data mounts.
	for (let m in state.table) for (let path,v in owned)
		if ((m.path==path || index(m.path,path+'/')==0) && !(m.path in owned && (owned[m.path].dev==m.dev || m.source=='/dev/'+owned[m.path].id)))
			return fail(protected_error);
	let paths=sort(keys(owned),(a,b)=>length(b)-length(a));
	for (let path in paths) {
		let v=owned[path];
		if (field(sys+disk.id+'/diskseq')!==disk.seq || field(sys+v.id+'/dev')!==v.dev) return fail(changed);
		// Recheck every target after earlier unmounts and before calling umount.
		let table=mount_table();
		if (!table) return fail(protected_error);
		let rows=filter(table,m=>m.path===path);
		if (length(rows)!=1 || !(rows[0].dev==v.dev || rows[0].source=='/dev/'+v.id)) return fail(changed);
		if (system(['/bin/umount',path])!=0) return fail(busy);
		release_dir(path,v);
	}
	for (let d in scan(false).disks) if (d.key===disk_key) {
		if (d.protected) return fail(protected_error);
		for (let v in d.volumes) if (length(v.paths)) return fail(busy);
		return {ok:true};
	}
	return fail(changed);
}

function locked(action) {
	let dir=fs.stat('/var/run'), path='/var/run/myluci-usb-storage.lock', st=fs.lstat(path);
	if (dir?.type!='directory' || dir.uid!=0 || dir.perm.group_write || dir.perm.other_write ||
	    (st && (st.type!='file' || st.uid!=0 || st.perm.group_write || st.perm.other_write)))
		return fail('无法锁定存储操作');
	let file=fs.open(path,'ae',0600);
	if (!file) return fail('无法锁定存储操作');
	if (!file.lock('xn')) {file.close();return fail('另一项存储操作正在进行');}
	let result;
	try {result=action();}
	catch (e) {result=fail('存储操作失败，请刷新');}
	file.close();
	return result;
}

export function mount_local(disk_key,volume_key) {
	return locked(()=>mount_volume(disk_key,volume_key));
};

export function eject_local(disk_key) {
	return locked(()=>eject(disk_key));
};
