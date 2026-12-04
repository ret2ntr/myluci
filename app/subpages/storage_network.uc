'use strict';
import { C } from '../lib/console.uc';
import { t } from '../lib/i18n.uc';
import { list_remote, remote_protocols, start_remote_unmount } from '../lib/storage_remote.uc';
import { storage_list } from '../lib/storage_view.uc';

let ctx,list,selected,worker,active,message='',draw;
function select_mount(id,number,instance) {
	return ()=>{selected={id,number,instance};message='';ctx.defer(draw);};
}
function disconnect(id,number,instance) {
	if (worker) return;
	message=t('正在卸载…');
	worker=start_remote_unmount(id,reply=>{
		worker=null;
		message=t(reply?.ok?'网络硬盘已卸载':(reply?.error || '操作失败，请刷新后重试'));
		if (reply?.ok) selected=null;
		if (active) draw();
	},number,instance);
	if (!worker) message=t('系统正忙，请重试');
	ctx.defer(draw);
}
function protocols() {
	let options=map(remote_protocols(),p=>({value:p.id,label:p.label,
		detail:p.available?'':t('需要组件 %s',p.package)}));
	ctx.open('ap_pick',{title:t('选择协议'),options,
		accept:id=>()=>ctx.open('storage_connect',{protocol:id})});
}
draw=function() {
	list.clear();
	if (message) list.note(message,C.gold);
	if (worker) return;
	let items=list_remote(), p=filter(items,i=>i.id===selected?.id && i.number===selected?.number && i.instance===selected?.instance)[0];
	if (p) {
		let proto=filter(remote_protocols(),s=>s.id==p.protocol)[0];
		list.item(proto?.label || p.protocol,p.host+':'+p.port,null,p.readonly?t('只读'):t('读写'));
		list.note(p.path);
		list.note(p.target,C.mint);
		list.item(t('卸载网络硬盘'),t('请先结束文件传输'),()=>disconnect(p.id,p.number,p.instance),'›',C.gold);
		list.item(t('返回列表'),'',()=>{selected=null;message='';ctx.defer(draw);});
		return;
	}
	selected=null;
	list.item(t('连接网络硬盘'),t('选择协议，输入服务器地址'),protocols);
	for (let item in items)
		list.item(item.host,item.path,select_mount(item.id,item.number,item.instance),uc(item.protocol));
	if (!length(items)) list.note(t('当前没有已挂载的网络硬盘'));
};
function build(parent,context) {ctx=context;list=storage_list(parent,ctx,t('网络硬盘'),draw);}
return {build,enter:()=>{active=true;draw();},leave:()=>{active=false;}};
