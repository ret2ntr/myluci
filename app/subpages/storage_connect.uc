'use strict';
import { C } from '../lib/console.uc';
import { t } from '../lib/i18n.uc';
import { remote_protocols, start_remote_mount, start_remote_probe } from '../lib/storage_remote.uc';
import { storage_list } from '../lib/storage_view.uc';

const fields={host:'服务器地址',port:'端口',path:'远程路径',username:'用户名',password:'密码'};
const ports={smb:445,nfs:2049,sftp:22,webdav:80,webdavs:443};
let ctx,list,proto,draft,proof,worker,active,message='',mounted,draw;
function edit(field) {
	let secret=field=='password';
	ctx.open('ap_text',{kind:secret?'secret':'text',title:t(field=='path' && proto.id=='smb'?'共享名':fields[field]),
		value:secret?'':draft[field],max_bytes:({port:5,host:253,path:1024,username:128,password:512})[field],
		accept:value=>{
			draft[field]=value;message='';
			if (field=='host' || field=='port') proof=null;
		}});
}
function mount_now() {
	if (worker) return;
	message=t('正在连接…');
	worker=start_remote_mount({...draft,hostkey:proof?.hostkey},reply=>{
		worker=null;
		if (reply?.ok) {mounted=reply.target;draft.password='';proof=null;message='';}
		else message=t(reply?.error || '操作失败，请刷新后重试');
		if (active) draw();
	});
	if (!worker) message=t('系统正忙，请重试');
	if (active) ctx.defer(draw);
}
function connect() {
	if (worker) return;
	if (!length(trim(draft.host))) {edit('host');return;}
	if (!length(trim(draft.path))) {edit('path');return;}
	if (proto.id=='sftp' && !length(draft.username)) {edit('username');return;}
	if (proto.id!='sftp' || proof) {mount_now();return;}
	message=t('正在读取 SSH 主机密钥…');
	worker=start_remote_probe(draft,reply=>{
		worker=null;message='';
		if (reply?.ok) proof=reply;
		else message=t(reply?.error || '操作失败，请刷新后重试');
		if (active && proof?.trusted) mount_now();
		else if (active) draw();
	});
	if (!worker) message=t('系统正忙，请重试');
	ctx.defer(draw);
}
draw=function() {
	list.clear();
	if (message) list.note(message,C.gold);
	if (worker) return;
	if (mounted) {
		list.item(t('网络硬盘已挂载'),proto.label);
		list.note(mounted,C.mint);
		list.item(t('返回网络硬盘'),'',()=>ctx.back());
		return;
	}
	if (!proto.available) {list.note(t('需要组件 %s',proto.package),C.gold);return;}
	if (proof && !proof.trusted) {
		list.note(t('请与服务器管理员核对此 SSH 指纹。'));
		list.note(proof.fingerprint,C.gold);
		list.item(t('信任并连接'),draft.host,connect);
		list.item(t('取消'),'',()=>{proof=null;ctx.defer(draw);});
		return;
	}
	list.item(t('服务器地址'),draft.host || t('主机名或 IP 地址'),()=>edit('host'));
	list.item(t(proto.id=='smb'?'共享名':'远程路径'),draft.path || (proto.id=='smb'?'share':'/'),()=>edit('path'));
	if (proto.id!='nfs' && proto.id!='webdav') {
		list.item(t('用户名'),draft.username || (proto.id=='sftp'?t('必填'):t('匿名')),()=>edit('username'));
		list.item(t('密码'),draft.password?'••••••••':t('未填写'),()=>edit('password'));
	}
	list.item(t('连接'),proto.label,connect,'›',C.mint);
	list.item(t('端口'),draft.port || (''+ports[proto.id]),()=>edit('port'));
	list.item(t('访问方式'),draft.readonly?t('只读'):t('读写'),()=>{draft.readonly=!draft.readonly;ctx.defer(draw);});
	if (proto.id=='webdav') list.note(t('HTTP 仅供匿名访问；有密码时请选择 HTTPS。'));
	list.note(t('重启后需重新连接，密码不会保存。'));
};
function build(parent,context) {
	ctx=context;proto=filter(remote_protocols(),p=>p.id==ctx.params.protocol)[0];
	if (!proto) {list=storage_list(parent,ctx,t('网络硬盘'));return;}
	draft={protocol:proto.id,host:'',path:proto.id=='smb'?'':'/',port:'',username:'',password:'',readonly:false};
	list=storage_list(parent,ctx,proto.label);
}
return {build,enter:()=>{active=true;if(proto) draw();else list.note(t('请选择协议'));},leave:()=>{active=false;}};
