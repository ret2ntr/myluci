'use strict';
import { t } from '../lib/i18n.uc';
import * as uloop from 'uloop';
import { C, box, label, set_text, act, header, scroller, row } from '../lib/console.uc';
import { connection } from '../lib/uplink.uc';
import { start_scan, network_row, scan_message, link_text } from '../lib/panel_scan.uc';

let ctx, area, rescan, link, count, active, worker, result, timer, shown_link, last = 0;

function status() {
	shown_link = connection();
	set_text(link,link_text(shown_link),15);
}

function display() {
	area.clean();
	let nets = result?.nets ?? [];
	count.text(worker ? t('扫描中…') : t('%d 个网络',length(nets)));
	rescan.label.text(worker ? t('扫描中') : t('刷新'));
	let y = 0;
	if (result?.error) {
		row(area,ctx,y,scan_message(result.error),t('点此重新扫描'),() => ctx.defer(scan),
			{tone:C.gold,h:46});
		y += 49;
	}
	for (let net in nets) {
		let item = network_row(net,ctx.open);
		row(area,ctx,y,item.title,item.detail,item.tap,{h:45,tag:item.tag,full_detail:true});
		y += 48;
	}
	if (!length(nets) && !result?.error)
		row(area,ctx,0,worker ? t('正在扫描附近网络') : t('未找到附近网络'),
			worker ? t('搜索所有可用频段') : t('点此重新扫描'),worker ? null : () => ctx.defer(scan),
			{h:49,tone:worker ? C.muted : C.gold});
}

function scan() {
	if (!active || worker) return;
	worker = start_scan(null,reply => {
		worker = null;
		result = reply ?? {error:'Scan unavailable',nets:[]};
		last = time();
		if (active) display();
	});
	if (!worker) result = {error:'Scan unavailable',nets:[]};
	display();
}

function build(parent,context) {
	ctx = context;
	header(parent,t('无线中继'));
	act(parent,ctx,142,4,79,33,t('隐藏网络'),() => ctx.open('uplink_scan',{}),'soft');
	rescan = act(parent,ctx,225,4,56,33,t('刷新'),() => ctx.defer(scan),'primary');
	box(parent,9,42,302,32,C.panel,4);
	link = label(parent,17,47,206,21,t('未连接上游网络'),15,C.ink);
	count = label(parent,231,49,77,19,'',13,C.mint);
	area = scroller(parent,ctx,12,78,300,155);
}

return {build,enter:() => {
	active = true;
	status();
	if (!worker && (!result || time()-last > 30)) scan();
	else display();
	timer?.cancel();
	timer = uloop.interval(4000,() => { if (connection() != shown_link) status(); });
},leave:() => {active=false; timer?.cancel(); timer=null;}};
