'use strict';
import * as uci from 'uci';
import { C, box, label, act, header } from '../lib/console.uc';
import { read_settings, store_display, restart_panel } from '../lib/panel_settings.uc';

let ctx, minutes, blank, level, timer_value, mode, bright_value, message, saved;
function paint() {
	timer_value.text(minutes+' 分钟');
	mode.label.text(blank ? '熄灭屏幕' : '显示锁屏');
	bright_value.text(level+'%');
}
function adjust(which, amount) {
	if (saved) return;
	if (which == 'time') minutes = min(30,max(1,minutes+amount));
	else level = min(100,max(10,level+amount));
	paint();
}
function build(parent,context) {
	ctx=context;
	let s=read_settings();
	minutes=s.minutes; blank=s.blank; level=ctx.brightness.get();
	header(parent,'显示与休眠');
	act(parent,ctx,217,4,64,33,'保存',() => {
		if (saved) return;
		if (!store_display(uci.cursor(),minutes,blank,level)) { message.text('保存失败，请重试'); return; }
		saved=true;
		restart_panel(message);
	},'primary');

	box(parent,10,46,300,48,C.panel,5);
	label(parent,20,59,68,24,'闲置时间',15,C.ink);
	timer_value=label(parent,102,59,79,24,'',17,C.mint);
	act(parent,ctx,209,50,44,39,'-',() => adjust('time',-1),'soft');
	act(parent,ctx,258,50,44,39,'+',() => adjust('time',1),'soft');

	box(parent,10,99,300,48,C.panel,5);
	label(parent,20,112,128,24,'闲置后',15,C.ink);
	mode=act(parent,ctx,165,104,137,38,'',() => { if (!saved) { blank=!blank; paint(); } },'soft');

	box(parent,10,152,300,48,C.panel,5);
	label(parent,20,165,68,24,'亮度',15,C.ink);
	bright_value=label(parent,102,165,79,24,'',17,C.mint);
	act(parent,ctx,209,156,44,39,'-',() => adjust('light',-5),'soft');
	act(parent,ctx,258,156,44,39,'+',() => adjust('light',5),'soft');
	message=label(parent,15,209,291,22,'',15,C.muted);
	paint();
}
return {build};
