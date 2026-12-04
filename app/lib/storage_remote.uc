'use strict';

import * as fs from 'fs';
import * as uloop from 'uloop';
import { sha256 } from 'digest';
import { network_share_recorded } from './storage_share_id.uc';

const base='/mnt/nas', legacy='/mnt/myluci-net';
const state='/tmp/myluci-network-mounts', trust='/etc/myluci-ssh-hosts';
const openssh='/usr/libexec/ssh-openssh', keyscan='/usr/bin/ssh-keyscan';
const specs={
	smb:{label:'SMB / CIFS',package:'cifsmount, kmod-fs-cifs',bins:['/usr/sbin/mount.cifs','/sbin/mount.cifs'],port:445,module:'cifs',types:['cifs','smb3']},
	nfs:{label:'NFSv4',package:'nfs-utils-v4, kmod-fs-nfs-v4',bins:['/sbin/mount.nfs4','/usr/sbin/mount.nfs4','/sbin/mount.nfs'],port:2049,module:'nfs',types:['nfs','nfs4']},
	sftp:{label:'SFTP / SSHFS',package:'sshfs, openssh-client, openssh-client-utils, mount-utils',bins:['/usr/bin/sshfs'],port:22,module:'fuse',types:['fuse.sshfs','fuse']},
	webdavs:{label:'WebDAV (HTTPS)',package:'davfs2, ca-bundle',bins:['/usr/sbin/mount.davfs','/sbin/mount.davfs'],port:443,module:'fuse',types:['davfs','fuse.davfs','fuse']},
	webdav:{label:'WebDAV (HTTP)',package:'davfs2',bins:['/usr/sbin/mount.davfs','/sbin/mount.davfs'],port:80,module:'fuse',types:['davfs','fuse.davfs','fuse']}
};
const fail=error=>({ok:false,error});
const file_error=()=>fail('无法创建挂载目录或临时文件');

function binary(s) { for (let path in s.bins) if (fs.access(path,'x')) return path; }
function kernel(module) {
	let list=fs.readfile('/proc/filesystems') ?? '';
	return index(list,'\t'+module+'\n')>=0 || !!fs.stat('/sys/module/'+module) ||
		!!length(fs.glob('/lib/modules/*/'+module+'.ko*'));
}
function available(id) {
	let s=specs[id];
	return !!s && !!binary(s) && !!kernel(s.module) &&
		(id!='sftp' || (!!fs.access(openssh,'x') && !!fs.access(keyscan,'x') && !!fs.access('/usr/bin/mount','x')));
}
export function remote_protocols() {
	return map(keys(specs),id=>({id,label:specs[id].label,package:specs[id].package,available:available(id)}));
};

function dir(path,mode) {
	let s=fs.lstat(path);
	if (!s && fs.mkdir(path,mode)) s=fs.lstat(path);
	return s?.type=='directory' && s.uid==0 && !(s.mode & (mode==0700 ? 0077 : 0022));
}
function private_file(path,data) {
	let f=fs.open(path,'wxe',0600);
	if (!f) return false;
	let ok=f.write(data)==length(data);
	if (!f.close()) ok=false;
	if (!ok) fs.unlink(path);
	return ok;
}
function atomic_file(path,data) {
	// All writers hold the operation lock; a prior process may have been stopped.
	let tmp=path+'.new';
	fs.unlink(tmp);
	if (!private_file(tmp,data)) return false;
	if (fs.rename(tmp,path)) return true;
	fs.unlink(tmp);
	return false;
}
function mount_table() {
	let out={}, info=fs.readfile('/proc/self/mountinfo');
	if (info==null) return null;
	for (let line in split(info,'\n')) {
		let parts=split(line,' - ');
		if (length(parts)!=2) continue;
		let pre=split(parts[0],' '), post=split(parts[1],' ');
		let path=pre[4] ?? '';
		if (path!=base && index(path,base+'/')!=0 && index(path,legacy+'/')!=0) continue;
		// A panel mount has exactly one layer here. Leave stacked mounts alone.
		if (path in out) {out[path]={};continue;}
		out[path]={number:pre[0],dev:pre[2],type:post[0],
			readonly:'ro' in split(pre[5] ?? '',',') || 'ro' in split(post[2] ?? '',',')};
	}
	return out;
}
function metadata(id) {
	if (type(id)!='string' || !match(id,/^(smb|nfs|sftp|webdavs|webdav)-[0-9a-f]{16}$/)) return null;
	let item;
	try { item=json(fs.readfile(state+'/'+id+'.json')); } catch(e) { return null; }
	return item?.id===id && specs[item.protocol] ? item : null;
}
function record(id,table) {
	let item=metadata(id);
	if (!item) return null;
	// Previous releases only recorded the ID. Their live mount and davfs
	// pidfile both remain at the original path until the user unmounts it.
	let target=item.target ?? (legacy+'/'+id);
	if (target!==base+'/'+id && target!==legacy+'/'+id) return null;
	let mount=table?.[target];
	if (!mount || !(mount.type in specs[item.protocol].types) ||
	    (item.number && item.number!=mount.number)) return null;
	return {id,protocol:item.protocol,host:item.host,port:item.port,path:item.path,
		target,number:item.number ? mount.number : null,instance:item.instance ?? null,
		dev:mount.dev,readonly:!!(item.readonly || mount.readonly)};
}
export function resolve_remote(id) { return record(id,mount_table()); };
export function list_remote() {
	let table=mount_table(), items=[];
	for (let file in fs.lsdir(state) ?? []) {
		if (!match(file,/\.json$/)) continue;
		let item=record(substr(file,0,length(file)-5),table);
		if (item) push(items,item);
	}
	return items;
};

function printable(v,n) {
	if (type(v)!='string' || length(v)>n) return false;
	for (let i=0;i<length(v);i++) if (ord(v,i)<32 || ord(v,i)==127) return false;
	return true;
}
function endpoint(p) {
	if (!p || type(p.host)!='string') return fail('服务器地址无效');
	let host=lc(trim(p.host));
	if (match(host,/^\[[^\]]+\]$/)) {
		host=substr(host,1,length(host)-2);
		if (length(iptoarr(host))!=16) return fail('服务器地址无效');
	}
	let ip=iptoarr(host);
	if (!ip && (length(host)>253 || !length(host) ||
	    length(filter(split(host,'.'),v=>!match(v,/^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$/)))))
		return fail('服务器地址无效');
	if (ip) host=arrtoip(ip);
	let port=(p.port==null || p.port==='')?specs[p.protocol].port:p.port;
	if (!match(''+port,/^[0-9]{1,5}$/) || +port<1 || +port>65535) return fail('端口应为 1 至 65535');
	return {host,port:int(port)};
}
function params(p) {
	if (!p || !available(p.protocol)) return fail('网络挂载组件尚未安装');
	let e=endpoint(p);
	if (e.error) return e;
	let path=p.path, user=p.username ?? '', password=p.password ?? '';
	if (!printable(path,1024) || !length(trim(path))) return fail('请输入共享名或远程路径');
	if (substr(path,0,1)!='/') path='/'+path;
	if (p.protocol=='smb' && (path=='/' || match(path,/\\|\/\//))) return fail('请输入共享名或远程路径');
	if (!printable(user,128) || !printable(password,512) || (!length(user) && length(password)))
		return fail('账号或密码格式无效');
	if (p.protocol=='sftp' && !match(user,/^[a-zA-Z0-9_][a-zA-Z0-9_.+-]{0,127}$/))
		return fail('账号或密码格式无效');
	if (p.protocol=='webdav' && (user || password)) return fail('HTTP 仅支持匿名连接，请使用 HTTPS 登录');
	if (p.protocol=='nfs' && (user || password)) return fail('账号或密码格式无效');
	let id=p.protocol+'-'+substr(sha256(sprintf('%J',[e.host,e.port,path,user])),0,16);
	return {...e,id,protocol:p.protocol,path,username:user,password,readonly:!!p.readonly,hostkey:p.hostkey,target:base+'/'+id};
}
function public_key(key) {
	return printable(key,4096) && !!match(key,/^(ssh-ed25519|ecdsa-sha2-nistp256|ecdsa-sha2-nistp384|ecdsa-sha2-nistp521|ssh-rsa) [a-zA-Z0-9+\/=]+$/);
}
function keyfile(p) { return trust+'/'+sha256(sprintf('%J',[p.host,p.port])); }
function known_key(p) { return trim(fs.readfile(keyfile(p)) ?? ''); }
function ssh_host(p) { return p.port==22?p.host:'['+p.host+']:'+p.port; }

// The shell script is constant. All untrusted values remain separate argv items.
// Credentials enter the helper via stdin or a root-only file, never its argv.
function command(argv,input,output,timeout) {
	return system(['/bin/sh','-c','in=$1; out=$2; shift 2; exec "$@" <"$in" >"$out" 2>/dev/null',
		'panel-mount',input ?? '/dev/null',output ?? '/dev/null',...argv],timeout);
}
function with_workspace(action) {
	if (!dir(state,0700)) return file_error();
	let temp=fs.mkdtemp(state+'/work-XXXXXX');
	if (!temp) return file_error();
	let result;
	try { result=action(temp); } catch(e) { result=file_error(); }
	for (let f in fs.lsdir(temp) ?? []) fs.unlink(temp+'/'+f);
	fs.rmdir(temp);
	return result;
}
function probe(p) {
	let e=endpoint({...p,protocol:'sftp'});
	if (e.error) return e;
	if (!fs.access(keyscan,'x')) return fail('网络挂载组件尚未安装');
	return with_workspace(dirpath=>{
		let out=dirpath+'/keys';
		if (command([keyscan,'-T','5','-p',''+e.port,'-t','ed25519,ecdsa,rsa',e.host],null,out,8000))
			return fail('未能读取 SSH 主机密钥');
		let found=[];
		for (let line in split(fs.readfile(out) ?? '','\n')) {
			let parts=split(trim(line),' '), key=parts[1]+' '+parts[2];
			if (length(parts)==3 && public_key(key)) push(found,key);
		}
		let known=known_key(e);
		if (known && !(known in found)) return fail('SSH 主机密钥已变化，请核对服务器');
		let key=known || filter(found,k=>index(k,'ssh-ed25519 ')==0)[0] || found[0];
		if (!key) return fail('未能读取 SSH 主机密钥');
		let bytes=b64dec(split(key,' ')[1]);
		if (!bytes) return fail('未能读取 SSH 主机密钥');
		let fingerprint='SHA256:'+replace(b64enc(hexdec(sha256(bytes))),/=+$/,'');
		return {ok:true,fingerprint,hostkey:key,trusted:!!known};
	});
}
export function start_remote_probe(p,callback) { return uloop.task(()=>probe(p),callback); };

function uri_path(path) {
	let out='';
	for (let i=0;i<length(path);i++){
		let c=substr(path,i,1);
		out+=match(c,/^[A-Za-z0-9_.~\/-]$/)?c:sprintf('%%%02X',ord(path,i));
	}
	return out;
}
function quote_dav(s) { return '"'+replace(s,/["\\]/g,c=>'\\'+c)+'"'; }
function invoke(p,d) {
	let bin=binary(specs[p.protocol]), host=index(p.host,':')>=0?'['+p.host+']':p.host;
	let options=(p.readonly?'ro':'rw')+',nosuid,nodev,noexec', input=null, argv;
	let secret=d+'/auth';
	switch (p.protocol) {
	case 'smb':
		if (p.username) {
			if (!private_file(secret,'username='+p.username+'\npassword='+p.password+'\n')) return file_error();
			options+=',credentials='+secret;
		} else options+=',guest';
		argv=[bin,'//'+host+p.path,p.target,'-o',options+',vers=default,port='+p.port];
		break;
	case 'nfs':
		argv=[bin,host+':'+p.path,p.target,'-o',options+',vers=4,proto=tcp,retry=0,port='+p.port];
		break;
	case 'sftp':
		let known=known_key(p), key=p.hostkey || known;
		if (known && key!==known) return fail('SSH 主机密钥已变化，请核对服务器');
		if (!public_key(key)) return fail('请先确认 SSH 服务器指纹');
		if (!known && (!dir(trust,0700) || !atomic_file(keyfile(p),key+'\n'))) return file_error();
		let verified=d+'/known_hosts';
		if (!private_file(verified,ssh_host(p)+' '+key+'\n')) return file_error();
		// SSHFS can reconnect only if it still has the known-hosts file. Leave
		// reconnect off and require a new explicit mount after a disconnect.
		// OpenWrt's libfuse tries /bin/mount --fake (BusyBox) to update utab.
		// Give SSHFS a premounted FUSE fd, as supported by SSHFS and libfuse.
		let preopen='target=$1; mode=$2; shift 2; exec 9<>/dev/fuse || exit 1; '+
			'/usr/bin/mount -i --no-canonicalize -t fuse.sshfs -o "fd=9,rootmode=40000,user_id=0,group_id=0,$mode" panel-sftp "$target" || exit 1; exec "$@"';
		argv=['/bin/sh','-c',preopen,'panel-sshfs',p.target,options,bin,p.username+'@'+host+':'+p.path,'/dev/fd/9','-p',''+p.port,'-o',options,
			'-F',d+'/ssh_config','-o','ssh_command='+openssh,'-o','StrictHostKeyChecking=yes',
			'-o','GlobalKnownHostsFile=/dev/null','-o','UserKnownHostsFile='+verified,
			'-o','ConnectTimeout=8','-o','ServerAliveInterval=15','-o','ServerAliveCountMax=2'];
		if (!private_file(d+'/ssh_config','Host *\n PreferredAuthentications '+(p.password?'password,keyboard-interactive':'publickey')+'\n')) return file_error();
		if (p.password) {
			if (!private_file(secret,p.password+'\n')) return file_error();
			input=secret;
			push(argv,'-o','password_stdin');
		} else push(argv,'-o','BatchMode=yes');
		break;
	default:
		let url=(p.protocol=='webdavs'?'https':'http')+'://'+host+':'+p.port+uri_path(p.path);
		let conf=d+'/davfs.conf', cfg='ask_auth 0\nconnect_timeout 8\nread_timeout 20\n';
		if (p.username) {
			if (!private_file(secret,p.target+' '+quote_dav(p.username)+' '+quote_dav(p.password)+'\n')) return file_error();
			cfg+='secrets '+secret+'\n';
		}
		if (!private_file(conf,cfg)) return file_error();
		argv=[bin,url,p.target,'-o',options+',conf='+conf];
	}
	let status=command(argv,input,null,25000);
	return status==0?{ok:true}:fail(status<0?'连接超时，请检查服务器':'无法连接，请检查地址、路径和权限');
}

export function lock_remote_mounts() {
	if (!dir(state,0700)) return null;
	let guard=fs.open(state+'/lock','ae',0600);
	return guard && guard.lock('xn') ? guard : null;
};
function mount(p) {
	let req=params(p);
	if (req.error) return req;
	let guard=lock_remote_mounts();
	if (!guard) return fail('网络挂载正在操作，请稍后重试');
	let table=mount_table(), meta=state+'/'+req.id+'.json';
	if (!table) return file_error();
	if (table[req.target] || table[legacy+'/'+req.id]) return fail('此网络路径已挂载');
	if (table[base] || !dir('/mnt',0755) || !dir(base,0755)) return file_error();
	// Linux can immediately reuse a mount ID when reconnecting the same path.
	let random=fs.open('/dev/urandom','re'), bytes=random?.read(16);
	random?.close();
	if (length(bytes)!=16) return file_error();
	let created=fs.mkdir(req.target,0700), st=fs.lstat(req.target);
	if (st?.type!='directory' || st.uid!=0 || (st.mode & 0077)) return file_error();
	let directory=sprintf('%d:%d:%d',st.dev.major,st.dev.minor,st.ino);
	if (!created) {
		// Reuse an empty directory left by this mount, never a directory
		// belonging to someone else who already uses /mnt/nas.
		let prior=metadata(req.id), contents=fs.lsdir(req.target);
		if (prior?.target!==req.target || prior.directory!==directory ||
		    contents==null || length(contents)) return file_error();
	}
	let item={id:req.id,host:req.host,port:req.port,protocol:req.protocol,path:req.path,
		readonly:req.readonly,target:req.target,directory,instance:hexenc(bytes)};
	if (!atomic_file(meta,sprintf('%J',item))) {
		if (created) fs.rmdir(req.target);
		return file_error();
	}
	let result=with_workspace(d=>invoke(req,d));
	let mounted=mount_table();
	if (!mounted) return file_error();
	let current=mounted[req.target];
	if (current && current.type in specs[req.protocol].types && !result.ok && req.protocol=='sftp') {
		// The filesystem was mounted before the SSH handshake. On a refused key,
		// wrong password or timeout, release this now-disconnected FUSE mount.
		if (command(['/bin/umount',req.target],null,null,8000)==0) current=null;
		else return result;
	}
	if (current && current.type in specs[req.protocol].types) {
		item.number=current.number;
		atomic_file(meta,sprintf('%J',item));
		return {ok:true,target:req.target};
	}
	fs.unlink(meta); fs.rmdir(req.target);
	return result.ok?fail('无法连接，请检查地址、路径和权限'):result;
}
function unmount(id,number,instances) {
	let guard=lock_remote_mounts();
	if (!guard) return fail('网络挂载正在操作，请稍后重试');
	let item=record(id,mount_table());
	if (!item) return fail('找不到此网络挂载');
	if ((number!=null && item.number!==number) || (length(instances) && item.instance!==instances[0]))
		return fail('网络挂载已变化，请返回列表重新选择。');
	if (network_share_recorded(item)) return fail('请先关闭这个网络盘的 SMB 共享');
	let dav=item.protocol in ['webdavs','webdav'], pidfile, pid;
	if (dav) {
		// davfs2's helper uses ps -p, which stock BusyBox lacks. Its daemon
		// keeps this mount-specific pidfile until it finishes writing the cache.
		pidfile='/var/run/mount.davfs/'+replace(substr(item.target,1),/\//g,'-')+'.pid';
		for (let i=0;i<10;i++) {
			pid=trim(fs.readfile(pidfile) ?? '');
			if (match(pid,/^[1-9][0-9]*$/)) break;
			sleep(50);
		}
	}
	let tool=fs.access('/usr/bin/umount','x') ? ['/usr/bin/umount','-i'] : ['/bin/umount'];
	let code=command([...tool,item.target],null,null,45000);
	let remaining=mount_table();
	if (code!=0 || !remaining || remaining[item.target]) return fail('卸载失败，请关闭正在使用的文件后重试');
	fs.unlink(state+'/'+id+'.json'); fs.rmdir(item.target);
	if (dav && !item.readonly) {
		if (!pid) return fail('WebDAV 已卸载，后台同步尚未确认');
		for (let i=0;i<200;i++) {
			if (trim(fs.readfile(pidfile) ?? '')!==pid || trim(fs.readfile('/proc/'+pid+'/comm') ?? '')!='mount.davfs') return {ok:true};
			sleep(200);
		}
		return fail('WebDAV 已卸载，后台同步尚未确认');
	}
	return {ok:true};
}
export function start_remote_mount(p,callback) { return uloop.task(()=>mount(p),callback); };
// Earlier callers omit the instance. A selected legacy mount explicitly passes null.
export function start_remote_unmount(id,callback,number,...instances) {
	return uloop.task(()=>unmount(id,number,instances),callback);
};
