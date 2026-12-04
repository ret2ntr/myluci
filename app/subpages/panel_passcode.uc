'use strict';
import * as uci from 'uci';
import { C, box, label, act, header } from '../lib/console.uc';
import { current_pin, store_pin, restart_panel } from '../lib/panel_settings.uc';

let ctx, hint, digits, confirm, remove, stage, typed='', previous='', proposed='';
function refresh() {
	let prompts={old:'输入当前密码',new:'输入新的 6 位密码',confirm:'再次输入新密码',done:'未设置密码'};
	hint.text(prompts[stage]);
	digits.text(substr('******',0,length(typed)));
	confirm.label.text(stage=='old' && remove ? '移除' : (stage=='confirm' ? '保存' : '下一步'));
}
function start() {
	typed=''; previous=''; proposed='';
	stage=current_pin(uci.cursor()) ? 'old' : (remove ? 'done' : 'new');
	refresh();
}
function digit(k) {
	if (stage=='done' || length(typed)>=6) return;
	typed+=k; refresh();
}
function next() {
	if (stage=='done') return;
	if (length(typed)!=6) { hint.text('请输入完整的 6 位数字'); return; }
	if (stage=='old') {
		if (typed!=current_pin(uci.cursor())) { typed=''; refresh(); hint.text('当前密码错误'); return; }
		previous=typed; typed='';
		if (!remove) { stage='new'; refresh(); return; }
	} else if (stage=='new') {
		proposed=typed; typed=''; stage='confirm'; refresh(); return;
	} else if (typed!=proposed) {
		proposed=''; typed=''; stage='new'; refresh(); hint.text('两次密码不同，请重新输入'); return;
	}
	if (!store_pin(uci.cursor(),previous,remove ? '' : proposed)) {
		start(); hint.text('保存失败，请重试'); return;
	}
	stage='done'; typed=''; proposed=''; previous=''; digits.text('');
	restart_panel(hint);
}
function build(parent,context) {
	ctx=context; remove=ctx.params?.remove===true;
	header(parent,remove ? '移除密码' : '解锁密码');
	box(parent,10,42,300,34,C.panel,4);
	hint=label(parent,17,48,217,22,'',15,C.ink);
	digits=label(parent,240,48,63,22,'',17,C.mint);
	for (let i=0;i<9;i++) {
		let k=''+(i+1);
		act(parent,ctx,10+(i%3)*101,81+int(i/3)*39,97,36,k,() => digit(k),'soft');
	}
	act(parent,ctx,10,198,97,36,'删除',() => {
		if (stage!='done' && length(typed)) { typed=substr(typed,0,length(typed)-1); refresh(); }
	},'quiet');
	act(parent,ctx,111,198,97,36,'0',() => digit('0'),'soft');
	confirm=act(parent,ctx,212,198,97,36,'下一步',next,'primary');
}
return {build,enter:start,leave:() => {typed=''; previous=''; proposed='';}};
