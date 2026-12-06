'use strict';
import * as fs from 'fs';
import * as ubus from 'ubus';
import * as digest from 'digest';
import { local_storage, resolve_local } from './storage_local.uc';
import { disk_identity, volume_identity, saved_username, store_username, forget_disk } from './storage_memory.uc';
import { resolve_remote, lock_remote_mounts } from './storage_remote.uc';
import { network_share_key, network_share_recorded } from './storage_share_id.uc';

const conf='/var/etc/ksmbd/ksmbd.conf', db='/etc/ksmbd/ksmbdpwd.db';
const records='/etc/ksmbd/panel-shares', pins='/tmp/myluci-smb';
const profiles='/etc/ksmbd/panel-passwords';
const service='/etc/init.d/ksmbd', control='/usr/sbin/ksmbd.control';
const failed='无法更新 SMB 共享', occupied='共享配置已变化，请刷新';
const unsafe='SMB 服务须仅绑定当前的 LAN 接口';
const unavailable='缺少 SMB 共享所需组件';
const broad='其他 SMB 共享允许所有账户访问，请先限制其用户';
const inactive='共享已中断，请关闭后重新开启';
const invalid='共享密码须为 8 至 64 个字符';
const invalid_user='用户名限 1 至 32 个英文字母、数字、点、横线或下划线，且以字母或数字开头';
const reserved_user='此名称属于系统或现有账户，请换一个用户名';
const edit_active='请先关闭共享再修改用户名';
const busy='请先在电脑上断开此共享，再重试';
const remount='请重新挂载网络硬盘再共享';
const password_pending='共享密码更新待确认，请刷新';
const save_failed='无法保存共享密码，请重试', no_password='请先设置共享密码';
const boot_save_failed='无法保存开机共享设置';
function fail(error) { return {ok:false,error}; }

function capable() { return type(digest.md4)=='function' && fs.access(control,'x') && fs.access(service,'x') && fs.access('/usr/bin/timeout','x'); }
function guarded(s,kind) { return s?.type==kind && s.uid==0 && !s.perm.group_write && !s.perm.other_write; }
function directory(path) {
	if (!fs.lstat(path)) fs.mkdir(path,0700);
	return guarded(fs.lstat(path),'directory');
}
function boot_id() { return trim(fs.readfile('/proc/sys/kernel/random/boot_id') ?? ''); }
function id(part) { return substr(digest.sha256(boot_id()+'\n'+part.key),0,20); }
function proxy(key) { return pins+'/'+key; }
function journal(key) { return records+'/'+key; }

function locked(fn) {
	let path='/var/run/myluci-usb-storage.lock', s=fs.lstat(path);
	if (!guarded(fs.stat('/var/run'),'directory') || (s && !guarded(s,'file'))) return fail(failed);
	let f=fs.open(path,'ae',0600);
	if (!f || !f.lock('nx')) { f?.close(); return fail('另一项存储操作正在进行'); }
	let result;
	try { result=fn(); }
	catch (_) { result=fail(failed); }
	f.close();return result;
}

// Replace only a known revision. Unrelated shares and their configuration text
// survive a change; a concurrent edit detected before publication is retried by the UI.
function replace_file(path,before,after,mode) {
	let s=fs.lstat(path);
	if ((s && !guarded(s,'file')) || !guarded(fs.stat(fs.dirname(path)),'directory')) return false;
	let temp=fs.mkdtemp(fs.dirname(path)+'/.panel-smb-XXXXXX');
	if (!temp) return false;
	let file=temp+'/new', ok=fs.writefile(file,after)==length(after) && fs.chmod(file,mode) &&
		fs.readfile(path)===before && fs.rename(file,path);
	fs.unlink(file);fs.rmdir(temp);return !!ok;
}

// Profiles live outside ksmbd's account database. Only publishing a share
// installs its verifier as a login. No profile is named after a device node.
function usb_profile(v,disk) {
	let volume=volume_identity(v);
	if (!volume) return null;
	let device=disk_identity(disk ?? (v.hardware_id ? v : resolve_local(v.disk,v.key)?.disk));
	return device ? 'usb-'+device+'-'+volume : null;
}
function network_profile(v) {
	return v?.number && match(v.id ?? '',/^(smb|nfs|sftp|webdav|webdavs)-[a-f0-9]{16}$/) ? 'nas-'+v.id : null;
}
function valid_profile(key) {
	return type(key)=='string' && !!match(key,/^(usb-[a-f0-9]{32}-[a-f0-9]{32}|nas-(smb|nfs|sftp|webdav|webdavs)-[a-f0-9]{16})$/);
}
function private_path(s,kind) { return guarded(s,kind) && !(s.mode & 0077); }
function valid_hash(value) {
	return type(value)=='string' && !!match(value,/^[A-Za-z0-9+\/]{21}[AQgw]==$/);
}
function saved_hash(key) {
	if (!valid_profile(key) || !private_path(fs.lstat(profiles),'directory')) return null;
	let path=profiles+'/'+key;
	let hash=private_path(fs.lstat(path),'file') ? fs.readfile(path) : null;
	return valid_hash(hash) ? hash : null;
}
// One small file per opted-in source. Keep the published SMB name and the
// last handled boot together so a panel restart cannot undo a manual close.
function boot_policy(key) {
	if (!valid_profile(key) || !private_path(fs.lstat(profiles),'directory')) return null;
	let path=profiles+'/'+key+'.boot';
	if (!private_path(fs.lstat(path),'file')) return null;
	let p;try { p=json(fs.readfile(path)); } catch (_) { return null; }
	if (type(p?.boot)!='string' || !length(p.boot) || type(p.name)!='string') return null;
	let valid=index(key,'usb-')==0 ? match(p.name,/^USB-sd[a-z]+[0-9]*-[a-f0-9]{6}$/) :
		p.name==='NAS-'+substr(key,4);
	return valid ? p : null;
}
function store_boot_policy(key,policy) {
	if (!valid_profile(key) || !private_path(fs.lstat(profiles),'directory')) return false;
	let path=profiles+'/'+key+'.boot', st=fs.lstat(path);
	if (st && !private_path(st,'file')) return false;
	if (!policy) return !st || fs.unlink(path);
	let before=fs.readfile(path), after=sprintf('%J',policy);
	return !!policy.boot && (before===after || replace_file(path,before,after,0600));
}
function set_autostart(key,name,enabled) {
	if (!key) return fail('此分区没有可记忆的标识');
	if (type(enabled)!='bool') return fail(boot_save_failed);
	let policy=boot_policy(key);
	if (enabled===!!policy) return {ok:true};
	if (enabled && !saved_hash(key)) return fail(no_password);
	return store_boot_policy(key,enabled ? {name,boot:boot_id()} : null) ? {ok:true} : fail(boot_save_failed);
}
function mark_boot_handled(key) {
	let policy=boot_policy(key);
	if (!policy) return true;
	let boot=boot_id();
	return policy.boot===boot || store_boot_policy(key,{name:policy.name,boot});
}
// The share operation lock serializes per-source profile writes and Forget.
function save_hash(key,hash) {
	if (!valid_profile(key) || (hash!==null && !valid_hash(hash))) return false;
	let folder=fs.lstat(profiles);
	if (!folder) {
		if (hash===null) return true;
		if (!guarded(fs.lstat(fs.dirname(profiles)),'directory') || !fs.mkdir(profiles,0700)) return false;
		folder=fs.lstat(profiles);
	}
	if (!private_path(folder,'directory')) return false;
	let path=profiles+'/'+key, st=fs.lstat(path), temp=path+'.new';
	if (st && !private_path(st,'file')) return false;
	// A power loss can leave an unpublished verifier beside its profile. A
	// deterministic private staging name lets Forget remove that copy too.
	let staged=fs.lstat(temp);
	if (staged && (!private_path(staged,'file') || !fs.unlink(temp))) return false;
	if (hash===null) return store_boot_policy(key,null) && (!st || fs.unlink(path));
	let before=fs.readfile(path);
	if (before===hash) return true;
	let f=fs.open(temp,'wxe',0600);
	if (!f) return false;
	let ok=f.write(hash)==length(hash);
	ok=f.close() && ok && fs.readfile(path)===before && fs.rename(temp,path);
	if (!ok) fs.unlink(temp);
	return !!ok;
}
function forget_profiles(device) {
	if (!match(device ?? '',/^[a-f0-9]{32}$/)) return false;
	if (!fs.lstat(profiles)) return true;
	if (!private_path(fs.lstat(profiles),'directory')) return false;
	let files=fs.lsdir(profiles);
	if (!files) return false;
	for (let file in files) {
		if (index(file,'usb-'+device+'-')!=0) continue;
		let key=replace(file,/\.(new|boot)$/,'');
		if (!save_hash(key,null)) return false;
	}
	return true;
}
function valid_username(user) {
	return type(user)=='string' && length(user)>0 && length(user)<=32 &&
		match(user,/^[a-z0-9]/) && !match(user,/[^a-z0-9._-]/);
}
function suggested_username(part) {
	let disk=match(part?.disk ?? '',/^(sd[a-z]+):[0-9]+$/);
	let model=disk ? fs.readfile('/sys/class/block/'+disk[1]+'/device/model') : null;
	for (let name in [part?.label,model]) {
		let suffix=replace(lc(name ?? ''),/[^a-z0-9]+/g,'-');
		suffix=trim(substr(trim(suffix,'-'),0,28),'-');
		if (suffix) return 'usb-'+suffix;
	}
	return 'usb-user';
}
function username(part) { return saved_username(part) || suggested_username(part); }
function load_record(key) {
	if (!guarded(fs.lstat(records),'directory') || !guarded(fs.lstat(journal(key)),'file')) return null;
	let data;try {data=json(fs.readfile(journal(key)));} catch (_) {}
	if (data?.key!==key || !match(key,/^[a-f0-9]{20}$/) || !valid_username(data.user)) return null;
	if (data.version==3)
		return data.boot && network_share_key(data.remote,data.boot)===key &&
			match(data.number ?? '',/^[0-9]+$/) && match(data.dev ?? '',/^[0-9]+:[0-9]+$/) &&
			data.name==='NAS-'+data.remote && data.user==='nas-'+data.remote ? data : null;
	return match(data.name ?? '',/^USB-sd[a-z]+[0-9]*-[a-f0-9]{6}$/) &&
		(data.version==2 || data.user==='usb_'+substr(key,0,10)) ? data : null;
}
function lan() {
	// Share management also runs in forked uloop tasks. Each caller must
	// read its own socket so a child cannot consume the panel's RPC replies.
	let bus=ubus.connect(null,3);
	if (!bus) return null;
	let s=bus.call('network.interface.lan','status',{});
	bus.disconnect();
	let iface=s?.l3_device ?? s?.device;
	if (!s?.up || !match(iface ?? '',/^[a-zA-Z0-9_.:-]+$/)) return null;
	let assigned=map(s['ipv6-prefix-assignment'] ?? [],p=>p['local-address']);
	for (let entry in [...(s['ipv4-address'] ?? []),...(s['ipv6-address'] ?? []),...assigned]) {
		if (!entry?.address || entry.valid===0) continue;
		let ip=iptoarr(entry.address);
		if (length(ip)==4 && ip[0]>0 && ip[0]!=127 && ip[0]<224)
			return {iface,address:entry.address};
		if (length(ip)!=16 || ip[0]==0xff || (ip[0]==0xfe && (ip[1]&0xc0)==0x80)) continue;
		let address=arrtoip(ip);
		if (address!='::' && address!='::1') return {iface,address};
	}
	return {iface,address:null};
}
function sections(text) {
	let section, groups={};
	for (let raw in split(text ?? '','\n')) {
		let line=trim(raw);
		if (!line || match(line,/^[#;]/)) continue;
		let h=match(line,/^\[([^\]]+)\]$/);
		if (h) {section=lc(h[1]);groups[section] ??= {};continue;}
		let f=match(line,/^([^=]+)=(.*)$/);
		if (section && f) groups[section][lc(trim(f[1]))]=trim(f[2]);
	}
	return groups;
}
function locked_to_lan(groups,network) {
	if (!groups.global || !network || fs.realpath('/etc/ksmbd/ksmbd.conf')!=fs.realpath(conf)) return false;
	let opts=groups.global;
	return opts.interfaces===network.iface && lc(opts['bind interfaces only'] ?? '')=='yes' &&
		!(opts['root directory'] || opts.include);
}
// An additional authenticated account would also have access to any existing
// unrestricted share. Keep the new credential scoped to its own publication.
function isolated(groups,name,user) {
	for (let n,opts in groups) {
		if (n=='global' || n=='ipc$' || n==lc(name)) continue;
		let allow=lc(trim(opts['valid users'] ?? ''));
		if (!allow || user in split(replace(allow,/[ \t,]+/g,' '),' ')) return false;
	}
	return true;
}
// ksmbdpwd.db stores base64 of the NT hash (MD4 of UTF-16LE). Compute it in
// memory so the password never enters command arguments, logs or a temporary file.
function nt_password(password) {
	if (type(password)!='string' || length(password)>256) return null;
	let out='', count=0;
	for (let i=0;i<length(password);count++) {
		let first=ord(password,i++), n=0, cp=first;
		if (first>=0xc2 && first<=0xdf) {n=1;cp=first&31;}
		else if (first>=0xe0 && first<=0xef) {n=2;cp=first&15;}
		else if (first>=0xf0 && first<=0xf4) {n=3;cp=first&7;}
		else if (first>=128 || first<32 || first==127) return null;
		for (let j=0;j<n;j++) {
			if (i>=length(password)) return null;
			let b=ord(password,i++);if ((b&192)!=128) return null;cp=(cp<<6)|(b&63);
		}
		if ((cp>=128 && cp<160) || (n==2 && cp<2048) || (n==3 && cp<65536) || cp>0x10ffff || (cp>=0xd800 && cp<=0xdfff)) return null;
		if (cp>=65536) {
			cp-=65536;let high=0xd800+(cp>>10);
			out+=chr(high&255,high>>8);cp=0xdc00+(cp&1023);
		}
		out+=chr(cp&255,cp>>8);
	}
	if (count<8 || count>64) return null;
	return b64enc(hexdec(digest.md4(out)));
}
function credentials(text,user) {
	return filter(split(text ?? '','\n'),line => index(lc(line),user+':')==0);
}
// Compare account spellings case-insensitively when checking for collisions.
// Choosing a name must never adopt a credential owned by another share.
function name_error(user,db_data,groups,resuming) {
	if (!valid_username(user)) return invalid_user;
	let passwd=fs.readfile('/etc/passwd');
	if (passwd==null) return failed;
	if (user in ['root','admin','administrator','guest','guests','nobody','anonymous','system',
	             'everyone','administrators','krbtgt','defaultaccount','ipc'] ||
	    length(credentials(passwd,user)) || length(credentials(db_data,user))) return reserved_user;
	for (let section,opts in groups) {
		if (lc(trim(opts['guest account'] ?? ''))==user) return reserved_user;
		for (let role in ['valid users','admin users','write list','read list'])
			if (user in split(lc(replace(trim(opts[role] ?? ''),/[ ,\t]+/g,' ')),' ')) return reserved_user;
	}
	for (let key in fs.lsdir(records) ?? [])
		if (key!==resuming && load_record(key)?.user===user) return reserved_user;
	return null;
}
function snippet(r) {
	return '\n; myluci '+r.key+'\n['+r.name+']\n'+
		'\tpath = '+proxy(r.key)+'\n\tvalid users = '+r.user+
		'\n\tguest ok = no\n\tread only = '+(r.readonly?'yes':'no')+
		'\n\tforce user = root\n\tfollow symlinks = no\n\tcrossmnt = no\n; end myluci '+r.key+'\n';
}
// Mark and identify both layers. If another administrator unmounts the data
// alias out of band, even a previously authenticated client sees an empty,
// read-only tmpfs until ksmbd drops the share.
function guard_id(key,table) {
	let name='myluci-smb-'+key, path=proxy(key);
	for (let line in table ?? split(fs.readfile('/proc/self/mountinfo') ?? '','\n')) {
		let f=split(line,' ');
		if (f[4]===path && 'ro' in split(f[5],',') && index(line,' - tmpfs '+name+' ')>=0) return f[0];
	}
	return null;
}
// Linux represents stacked mounts at the same path by their parent mount IDs.
// Use the visible layer. A later out-of-band mount must never be unmounted here.
function mount_at(path,table) {
	let found=[],parents={};
	for (let line in table ?? split(fs.readfile('/proc/self/mountinfo') ?? '','\n')) {
		let f=split(line,' ');
		if (f[4]!==path) continue;
		let sep=index(f,'-'), opts=split(f[5],',');
		parents[f[1]]=true;
		push(found,{number:f[0],dev:f[2],root:f[3],fs:f[sep+1],source:f[sep+2],
			readonly:('ro' in opts || 'ro' in split(f[sep+3],','))});
	}
	let top=filter(found,m=>!(m.number in parents));
	return length(top)==1 ? top[0] : (length(found) ? {} : null);
}
function bind_id(path,dev,table) {
	let top=mount_at(path,table);
	return top && top.dev===dev ? top.number : null;
}
function same_mount(a,b) { return !!a && !!b && a.number===b.number && a.instance===b.instance; }
function current_remote(r) {
	let v=resolve_remote(r.remote);
	return same_mount(v,r) && v.target===r.target && v.dev===r.dev &&
		!!v.readonly===r.readonly ? v : null;
}
function valid_pin(r,table) {
	let bound=mount_at(proxy(r.key),table);
	if (!r.mount || bound?.number!==r.mount || bound.dev!==r.dev || !guard_id(r.key,table)) return false;
	if (!r.remote) return true;
	let source=mount_at(r.target,table);
	return source?.number===r.number && source.dev===r.dev && source.root===bound.root &&
		source.fs===bound.fs && source.source===bound.source && (!source.readonly || r.readonly) &&
		bound.readonly===r.readonly;
}
function same_dir(a,b) {
	let x=fs.stat(a), y=fs.stat(b);
	return x?.type=='directory' && y?.type=='directory' && x.ino==y.ino &&
		x.dev.major==y.dev.major && x.dev.minor==y.dev.minor;
}
function reload() { return system([control,'-r'])==0; }
function listed(name) {
	let pipe=fs.popen(['/usr/bin/timeout','-k','1','2',control,'-l'],'r');if (!pipe) return null;
	let lines=split(pipe.read('all') ?? '','\n'), rc=pipe.close();
	if (rc!=0) return null;
	for (let line in lines) if (lc(match(trim(line),/^([^ \t]+)/)?.[1] ?? '')==lc(name)) return true;
	return false;
}
function wait_list(name,wanted) {
	for (let i=0;i<8;i++) {
		let active=listed(name);
		if (active===null) return false;
		if (active===wanted) return true;
		sleep(50);
	}
	return false;
}

// Older releases could already have withdrawn both the credential and section,
// then left a journal because an SMB tree still held the bind mount.
function withdrawn(r,source,groups,account) {
	return !!(r && source!=null && !groups[lc(r.name)] && account!=null && !length(account) &&
		(!fs.stat('/run/ksmbd.lock') || listed(r.name)===false));
}

function resumable(r) {
	let source=fs.readfile(conf), data=fs.readfile(db);
	return data!=null && withdrawn(r,source,sections(source),credentials(data,r.user)) && valid_pin(r);
}

// The watcher retries held mounts. An idle SMB client may retain a tree for hours.
function unmount_pin(path) {
	return system(['/bin/sh','-c','exec /bin/umount "$1" 2>/dev/null','panel-umount',path])==0;
}

function teardown(r,requested) {
	let key=r.key, source=fs.readfile(conf), block=snippet(r), path=proxy(key);
	if (requested && !r.closing) {
		let next={...r,closing:true};
		if (!replace_file(journal(key),sprintf('%J',r),sprintf('%J',next),0600)) return fail(occupied);
		r=next;
	}
	let data=fs.readfile(db), lines=split(data ?? '','\n');
	let kept=filter(lines,line => index(lc(line),r.user+':')!=0 ||
		!(digest.sha256(line) in [r.fingerprint,r.next_fingerprint]));
	let changed=length(kept)!=length(lines);
	// Revoke our exact credential first. Even a stalled daemon or an open file
	// cannot leave it in the persistent database for another attachment.
	if (changed && !replace_file(db,data,join('\n',kept),0600)) return fail(failed);
	let owned=source!=null && index(source,block)>=0;
	if (owned && !replace_file(conf,source,replace(source,block,''),0644)) return fail(failed);
	if (!owned && sections(source)[lc(r.name)]) {
		if (changed && fs.stat('/run/ksmbd.lock')) reload();
		return fail(occupied);
	}
	if (fs.stat('/run/ksmbd.lock') && (changed || owned || listed(r.name)!==false) &&
		(!reload() || !wait_list(r.name,false))) return fail(failed);
	let info=fs.readfile('/proc/self/mountinfo');
	if (info==null) return fail(failed);
	let table=split(info,'\n'), top=mount_at(path,table), guard=guard_id(key,table);
	if (top && top.number!==guard) {
		if (!guard || !top.number || top.dev!==r.dev || (r.mount && top.number!==r.mount)) return fail(occupied);
		if (!unmount_pin(path)) return requested ? {ok:true,closing:true} : fail(busy);
	}
	if (guard) {
		if (mount_at(path)?.number!==guard) return fail(occupied);
		if (!unmount_pin(path)) return requested ? {ok:true,closing:true} : fail(busy);
	}
	if (fs.lstat(path) && !fs.rmdir(path)) return fail(failed);
	if (!fs.unlink(journal(key))) return fail(failed);
	return {ok:true};
}

function publish(r,target,password,verify_source,previous) {
	if (!capable()) return fail(unavailable);
	// Linux may reuse a mount number after a share is closed and opened again.
	r.publication=trim(fs.readfile('/proc/sys/kernel/random/uuid') ?? '');
	if (!r.publication) return fail(failed);
	let hash=password==null ? saved_hash(r.profile) : nt_password(password);
	if (!hash) return fail(password==null ? no_password : invalid);
	let network=lan();if (!network) return fail(unsafe);
	if (!fs.stat('/run/ksmbd.lock') && system([service,'start'])!=0) return fail('无法启动 SMB 服务');
	let source=fs.readfile(conf), groups=sections(source);
	if (!locked_to_lan(groups,network)) return fail(unsafe);
	if (!directory(records) || !directory(pins)) return fail(failed);
	let key=r.key, data=fs.readfile(db), error=name_error(r.user,data,groups,previous?.key);
	if (error) return fail(error);
	if (!isolated(groups,r.name,r.user)) return fail(broad);
	let account=r.user+':'+hash;r.fingerprint=digest.sha256(account);
	if ((!previous && (fs.lstat(journal(key)) || fs.lstat(proxy(key)))) ||
		index(lc(source),'['+lc(r.name)+']')>=0 || listed(r.name)!==false) return fail(occupied);
	if (previous) {
		if (previous.name!==r.name || previous.user!==r.user || previous.dev!==r.dev ||
		    previous.readonly!==r.readonly || !valid_pin(previous) || !verify_source()) return fail(occupied);
		r.mount=previous.mount;
		r.password_changes=(previous.password_changes ?? 0)+1;
	}
	if (!replace_file(journal(key),previous ? sprintf('%J',previous) : null,sprintf('%J',r),0600)) return fail(failed);
	let path=proxy(key), result=fail(failed);
	if (previous || (fs.mkdir(path,0000) &&
		system(['/bin/mount','-t','tmpfs','-o','ro,size=4k,mode=000,nodev,nosuid,noexec','myluci-smb-'+key,path])==0 &&
		guard_id(key) && system(['/bin/mount','-o','bind',target,path])==0)) {
		r.mount=bind_id(path,r.dev);
		if (r.mount && verify_source() &&
			// Give BusyBox both paths so it remounts the data layer of the stacked mount.
			(previous || system(['/bin/mount','-o','remount,bind,nodev,nosuid,noexec'+(r.readonly?',ro':''),target,path])==0) &&
			valid_pin(r) &&
			replace_file(journal(key),fs.readfile(journal(key)),sprintf('%J',r),0600) &&
			replace_file(db,data,(data ?? '')+(data && substr(data,-1)!='\n'?'\n':'')+account+'\n',0600) &&
			replace_file(conf,source,source+snippet(r),0644) && reload() && wait_list(r.name,true) &&
			(!r.remote || (verify_source() && valid_pin(r)))) {
			if (!r.profile || password==null || save_hash(r.profile,hash))
				return mark_boot_handled(r.profile) ? {ok:true} : {ok:true,warning:boot_save_failed};
			result=fail(save_failed);
		}
	}
	let cleanup=teardown(r,!!previous);return cleanup.ok ? result : cleanup;
}

function usb_name(part,key) { return 'USB-'+part.id+'-'+substr(key,0,6); }
function start(part,password,expected_profile) {
	let entry=resolve_local(part?.disk,part?.key), v=entry?.volume;
	if (!v || !v.path || index(v.path,'/mnt/')!=0) return fail('请先挂载外接分区');
	let key=id(v), previous=load_record(key);
	if (previous && (!resumable(previous) || previous.disk!==v.disk || previous.volume!==v.key)) return fail('此分区已有共享，请先关闭');
	if ((v.protected && !(previous && v.share_pin_only)) || !v.dev) return fail('此分区受保护，无法共享');
	let profile=usb_profile(v,entry.disk);
	if (expected_profile && expected_profile!==profile) return fail(occupied);
	let r={version:2,key,disk:v.disk,volume:v.key,dev:v.dev,boot:boot_id(),device:disk_identity(entry.disk),profile,
		name:previous?.name || boot_policy(profile)?.name || usb_name(v,key),user:previous?.user ?? username(v),readonly:!!v.readonly};
	return publish(r,v.path,password,()=>same_dir(proxy(key),v.path) && resolve_local(v.disk,v.key)?.volume?.path===v.path,previous);
}
function start_remote(item,password) {
	let v=resolve_remote(item?.id);
	if (!v) return fail('找不到此网络挂载');
	if (!v.number || !v.dev) return fail(remount);
	if (!same_mount(v,item)) return fail(occupied);
	let key=network_share_key(v.id), previous=key ? load_record(key) : null;
	if (!key || (network_share_recorded(v) && (!previous || !current_remote(previous) || !resumable(previous)))) return fail(occupied);
	let r={version:3,key,remote:v.id,number:v.number,instance:v.instance,dev:v.dev,target:v.target,boot:boot_id(),profile:network_profile(v),
		name:'NAS-'+v.id,user:'nas-'+v.id,readonly:!!v.readonly};
	return publish(r,v.target,password,()=>!!current_remote(r),previous);
}

export function share_recorded(part) {
	return !!(part?.key && load_record(id(part)));
};
// Editors need only the publication and edit generation, never a password hash.
function password_revision(r) {
	return r.key+':'+(r.publication || r.mount)+':'+(r.password_changes ?? 0);
}
function password_info(info,profile) {
	return {...info,can_remember_password:!!profile,password_saved:!!saved_hash(profile),autostart:!!boot_policy(profile)};
}
function status(r,user,can_customize,reason) {
	let ok=!!capable(), network=ok ? lan() : null, host=network?.address;
	let url=r && host ? 'smb://'+(index(host,':')>=0?'['+host+']':host)+'/'+r.name : null;
	let source=r ? fs.readfile(conf) : null, groups=sections(source);
	let data=r ? fs.readfile(db) : null, account=r ? credentials(data,r.user) : [];
	if (r && data!=null && withdrawn(r,source,groups,account))
		return {closing:true,enabled:false,active:false,available:ok && !!network && !reason && valid_pin(r),
			user,can_customize:false,name:r.name,url:null,revision:null,reason};
	if (r?.next_fingerprint) reason ??= password_pending;
	let active=!!(r && !reason && valid_pin(r) &&
		length(account)==1 && digest.sha256(account[0])===r.fingerprint && locked_to_lan(groups,network) &&
		isolated(groups,r.name,r.user) && fs.stat('/run/ksmbd.lock') && index(source ?? '',snippet(r))>=0);
	reason ??= r && !active ? inactive : (!ok ? unavailable : (!network ? unsafe : null));
	return {available:ok && !!network && !reason,enabled:!!r,active:!!active,user,can_customize,
		name:r?.name,url:active ? url : null,revision:active ? password_revision(r) : null,reason};
}
export function share_status(part) {
	let key=part?.key ? id(part) : '', r=key ? load_record(key) : null;
	let info=status(r,r?.user ?? username(part),!r && !!volume_identity(part),null);
	if (info.closing && part.protected && !part.share_pin_only) {
		info.available=false;
		info.reason='此分区受保护，无法共享';
	}
	return password_info(info,usb_profile(part));
};
export function share_remote_status(item) {
	let key=network_share_key(item?.id), r=key ? load_record(key) : null, v=resolve_remote(item?.id);
	let reason=!v ? '找不到此网络挂载' : (!v.number ? remount : (!same_mount(v,item) ? occupied : null));
	if (r && !same_mount(r,item)) return password_info(status(null,null,false,occupied),null);
	if (r && !current_remote(r)) reason=inactive;
	return password_info(status(r,key ? 'nas-'+item.id : null,false,reason),same_mount(v,item) ? network_profile(v) : null);
};

function tag_profile(r,profile) {
	if (!r || ('profile' in r)) return !r || r.profile===profile;
	let tagged={...r,profile};
	if (!replace_file(journal(r.key),sprintf('%J',r),sprintf('%J',tagged),0600)) return false;
	r.profile=profile;
	return true;
}
// Migrate only an account still owned by this publication. A tagged journal
// also records that the user can erase its saved copy without it reappearing.
function remember_legacy(r,verified) {
	if (('profile' in r) || r.next_fingerprint || r.closing) return true;
	let profile=r.remote ? network_profile(current_remote(r)) : usb_profile(resolve_local(r.disk,r.volume)?.volume);
	if (!profile) return true;
	if (!verified && !status(r,r.user,false,null).active) return true;
	let account=credentials(fs.readfile(db),r.user);
	if (length(account)!=1 || digest.sha256(account[0])!==r.fingerprint) return false;
	return save_hash(profile,split(account[0],':')[1]) && tag_profile(r,profile);
}
function edit_saved(r,profile,password,forget) {
	if (!profile) return fail('此分区没有可记忆的标识');
	if (r?.next_fingerprint && !resumable(r)) return fail(password_pending);
	if (!forget && r && !resumable(r)) return fail(occupied);
	let hash=forget ? null : nt_password(password);
	if (!forget && !hash) return fail(invalid);
	if (!tag_profile(r,profile)) return fail(occupied);
	return save_hash(profile,hash) ? {ok:true} : fail(save_failed);
}
function edit_local_saved(part,password,forget) {
	return locked(()=>{
		let entry=resolve_local(part?.disk,part?.key), v=entry?.volume;
		if (!v) return fail('硬盘已变化，请刷新');
		return edit_saved(load_record(id(v)),usb_profile(v,entry.disk),password,forget);
	});
}
export function share_save_password(part,password) { return edit_local_saved(part,password,false); };
export function share_forget_password(part) { return edit_local_saved(part,null,true); };

// Before changing the DB, journal both permitted fingerprints. Recovery can
// complete the transaction from whichever credential survived an interruption.
function finish_password(r,fingerprint) {
	let next={...r};
	delete next.next_fingerprint;
	if (fingerprint!==r.fingerprint) {
		if (r.profile) {
			let account=credentials(fs.readfile(db),r.user);
			if (length(account)!=1 || digest.sha256(account[0])!==fingerprint ||
				!save_hash(r.profile,split(account[0],':')[1])) return false;
		}
		next.fingerprint=fingerprint;
		next.password_changes=(r.password_changes ?? 0)+1;
	}
	return replace_file(journal(r.key),sprintf('%J',r),sprintf('%J',next),0600);
}
function write_credential(user,before,after) {
	let data=fs.readfile(db), lines=split(data ?? '','\n'), account=credentials(data,user);
	if (length(account)!=1 || account[0]!==before) return false;
	lines[index(lines,before)]=after;
	return replace_file(db,data,join('\n',lines),0600);
}
function password_change(r,password,revision,profile) {
	if (!r || r.boot!==boot_id() || revision!==password_revision(r)) return fail(occupied);
	if (!status(r,r.user,false,null).active) return fail(r.next_fingerprint ? password_pending : inactive);
	let hash=nt_password(password);if (!hash) return fail(invalid);
	let account=credentials(fs.readfile(db),r.user);
	if (length(account)!=1 || digest.sha256(account[0])!==r.fingerprint) return fail(occupied);
	let before=account[0], after=r.user+':'+hash;
	if (!tag_profile(r,profile)) return fail(occupied);
	if (before===after) return !profile || save_hash(profile,hash) ? {ok:true} : fail(save_failed);
	let pending={...r,next_fingerprint:digest.sha256(after)};
	if (!replace_file(journal(r.key),sprintf('%J',r),sprintf('%J',pending),0600)) return fail(occupied);
	if (!write_credential(r.user,before,after)) {
		return fail(finish_password(pending,r.fingerprint) ? occupied : password_pending);
	}
	if (reload() && wait_list(r.name,true))
		return finish_password(pending,pending.next_fingerprint) ? {ok:true} : fail(password_pending);
	if (write_credential(r.user,after,before) && reload() && wait_list(r.name,true) &&
		finish_password(pending,r.fingerprint)) return fail(failed);
	return fail(password_pending);
}
export function share_set_password(part,password,revision) {
	return locked(()=>{
		let v=resolve_local(part?.disk,part?.key)?.volume, r=v ? load_record(id(v)) : null;
		if (!v?.path || !r || r.disk!==v.disk || r.volume!==v.key || r.dev!==v.dev ||
			!same_dir(proxy(r.key),v.path)) return fail(occupied);
		return password_change(r,password,revision,usb_profile(v));
	});
};
export function share_set_username(part,name) {
	return locked(()=>{
		let v=resolve_local(part?.disk,part?.key)?.volume;
		if (!v || !volume_identity(v)) return fail('此分区没有可记忆的标识');
		if (load_record(id(v))) return fail(edit_active);
		let normalized=type(name)=='string' ? lc(name) : null;
		let error=name_error(normalized,fs.readfile(db),sections(fs.readfile(conf)));
		return error ? fail(error) : store_username(v,normalized);
	});
};
function attachment(r) {
	let m=match(r?.disk ?? '',/^(sd[a-z]+):([0-9]+)$/);
	return m ? trim(fs.readfile('/sys/class/block/'+m[1]+'/diskseq') ?? '') : null;
}
function is_attached(r) {return attachment(r)===split(r.disk,':')[1];}
export function forget_remembered_disk(device) {
	return locked(()=>{
		let legacy={};
		for (let key in fs.lsdir(records) ?? []) {
			let r=load_record(key);
			if (!r || r.remote) continue;
			if (!r.device) {legacy[key]=true;continue;}
			if (r.device!==device) continue;
			if (r.boot===boot_id() && is_attached(r)) return fail('请先关闭该硬盘上的共享再忘记设备');
			// Unplugging can race the periodic share cleanup. Revoke this disk's
			// stale credentials before dropping its saved profile.
			let cleared=teardown(r);
			if (!cleared.ok) return cleared;
		}
		// A share created by an older build records only its attachment key.
		if (length(legacy)) for (let disk in local_storage().disks) {
			if (disk_identity(disk)!==device) continue;
			for (let v in disk.volumes)
				if (legacy[id(v)]) return fail('请先关闭该硬盘上的共享再忘记设备');
		}
		return forget_profiles(device) ? forget_disk(device) : fail(save_failed);
	});
};
export function share_enable(part,password) { return locked(()=>start(part,password)); };
export function share_set_autostart(part,enabled) {
	return locked(()=>{
		let entry=resolve_local(part?.disk,part?.key), v=entry?.volume;
		if (!v) return fail('硬盘已变化，请刷新');
		let key=id(v), record=load_record(key);
		return set_autostart(usb_profile(v,entry.disk),record?.name || usb_name(v,key),enabled);
	});
};
function disable_share(r,profile) {
	if (!mark_boot_handled(r?.profile || profile)) return fail(boot_save_failed);
	if (!r) return {ok:true};
	let migrated=remember_legacy(r,false);
	let result=teardown(r,true);
	if (result.ok && !migrated) result.warning='共享已关闭，但密码未能记住';
	return result;
}
export function share_disable(part) {
	return locked(()=>{
		let r=part?.key ? load_record(id(part)) : null;
		return disable_share(r,part?.key ? usb_profile(part) : null);
	});
};
export function share_remote_recorded(item) { return network_share_recorded(item); };
function remote_operation(fn) {
	let guard=lock_remote_mounts();
	if (!guard) return fail('网络挂载正在操作，请稍后重试');
	let result=locked(fn);
	guard.close();
	return result;
}
export function share_remote_enable(item,password) {
	return remote_operation(()=>start_remote(item,password));
};
export function share_remote_set_autostart(item,enabled) {
	return remote_operation(()=>{
		let v=resolve_remote(item?.id);
		if (!v?.number || !same_mount(v,item)) return fail(occupied);
		return set_autostart(network_profile(v),'NAS-'+v.id,enabled);
	});
};
function edit_remote_saved(item,password,forget) {
	return remote_operation(()=>{
		let v=resolve_remote(item?.id);
		if (!v?.number || !same_mount(v,item)) return fail(occupied);
		let r=load_record(network_share_key(v.id));
		if (r && !same_mount(r,v)) return fail(occupied);
		return edit_saved(r,network_profile(v),password,forget);
	});
}
export function share_remote_save_password(item,password) { return edit_remote_saved(item,password,false); };
export function share_remote_forget_password(item) { return edit_remote_saved(item,null,true); };
export function share_remote_set_password(item,password,revision) {
	return remote_operation(()=>{
		let key=network_share_key(item?.id), r=key ? load_record(key) : null;
		if (!r || r.remote!==item.id || !same_mount(r,item) || !current_remote(r)) return fail(occupied);
		return password_change(r,password,revision,network_profile(item));
	});
};
export function share_remote_disable(item) {
	return remote_operation(()=>{
		let key=network_share_key(item?.id), r=key ? load_record(key) : null;
		if ((!r && network_share_recorded(item)) || (r && (r.remote!==item.id || !same_mount(r,item)))) return fail(occupied);
		return disable_share(r,network_profile(item));
	});
};

function pending_boots() {
	let todo={}, boot=boot_id();
	if (!boot || !private_path(fs.lstat(profiles),'directory')) return todo;
	for (let file in fs.lsdir(profiles) ?? []) {
		if (substr(file,-5)!='.boot') continue;
		let key=substr(file,0,length(file)-5), p=boot_policy(key);
		if (p && p.boot!==boot) todo[key]=true;
	}
	return todo;
}
export function share_autostart_pending() { return length(pending_boots())>0; };

// Called under the normal publication lock; re-read the preference here so a
// concurrent toggle or manual close takes precedence over an earlier scan.
function restore_one(profile,key,launch) {
	let policy=boot_policy(profile), boot=boot_id();
	if (!boot) return fail(boot_save_failed);
	if (!policy || policy.boot===boot) return {ok:true};
	let r=load_record(key);
	if (r) {
		if (r.profile!==profile || r.boot!==boot ||
		    (!r.closing && !status(r,r.user,false,null).active)) return fail(occupied);
	} else {
		let result=launch();
		if (!result.ok) return result;
	}
	return mark_boot_handled(profile) ? {ok:true} : fail(boot_save_failed);
}
export function share_restore_autostart() {
	let todo=pending_boots(), usb={}, failure;
	if (length(filter(keys(todo),k=>index(k,'usb-')==0))) {
		// A copied filesystem UUID or identical USB serial must not make the
		// choice depend on enumeration order. Wait for an unambiguous source.
		for (let disk in local_storage().disks) for (let v in disk.volumes) {
			let key=usb_profile(v,disk);
			if (key && todo[key]) usb[key]=(key in usb) ? null : v;
		}
	}
	for (let profile in keys(todo)) {
		let result;
		if (index(profile,'usb-')==0) {
			let v=usb[profile];
			if (!v?.path) continue;
			result=locked(()=>restore_one(profile,id(v),()=>start(v,null,profile)));
		} else {
			let v=resolve_remote(substr(profile,4));
			if (!v?.number) continue;
			result=remote_operation(()=>restore_one(profile,network_share_key(v.id),()=>start_remote(v,null)));
		}
		if (!result.ok) failure ??= result;
	}
	return failure ?? {ok:true};
};

// The timer reads tiny metadata only. Mount-table or daemon changes, a removal,
// and boot trigger full reconciliation in a background task.
export function share_watch_stamp() {
	if (!guarded(fs.lstat(records),'directory')) return null;
	let keys=filter(fs.lsdir(records) ?? [],k=>match(k,/^[0-9a-f]{20}$/));
	if (!length(keys)) return null;
	let items=[boot_id()], table=split(fs.readfile('/proc/self/mountinfo') ?? '','\n');
	for (let path in [conf,db,'/run/ksmbd.lock']) {
		let st=fs.stat(path);push(items,[st?.ino,st?.mtime,st?.size]);
	}
	for (let k in sort(keys)) {
		let r=load_record(k);
		if (r) push(items,[k,r.remote ? !!current_remote(r) : attachment(r),valid_pin(r,table),!!r.next_fingerprint,!!r.closing]);
	}
	return sprintf('%J',items);
};
export function share_cleanup() {
	if (!guarded(fs.lstat(records),'directory')) return {ok:true};
	return locked(()=>{
		let pending=null;
		for (let key in fs.lsdir(records) ?? []) {
			let r=load_record(key);if (!r) continue;
			let attached=r.boot===boot_id() && (r.remote ? !!current_remote(r) :
				(is_attached(r) && !!resolve_local(r.disk,r.volume)?.volume?.path));
			let source=fs.readfile(conf), groups=sections(source);
			let account=credentials(fs.readfile(db),r.user);
			let fingerprint=length(account)==1 ? digest.sha256(account[0]) : null;
			if (!r.closing && attached && valid_pin(r) &&
				locked_to_lan(groups,lan()) && isolated(groups,r.name,r.user) &&
				fingerprint && fingerprint in [r.fingerprint,r.next_fingerprint] &&
				fs.stat('/run/ksmbd.lock') && index(source ?? '',snippet(r))>=0) {
				if (r.next_fingerprint && !(reload() && wait_list(r.name,true) && finish_password(r,fingerprint)))
					pending ??= fail(password_pending);
				else if (!remember_legacy(r,true)) pending ??= fail(save_failed);
				continue;
			}
			let result=teardown(r);
			if (!result.ok) pending ??= result;
		}
		return pending ?? {ok:true};
	});
};
