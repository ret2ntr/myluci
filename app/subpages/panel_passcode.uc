'use strict';
import { t } from '../lib/i18n.uc';
import * as uci from 'uci';
import { C, box, label, act, header } from '../lib/console.uc';
import { password_toggle } from '../lib/panel_controls.uc';
import { current_pin, store_pin, restart_panel } from '../lib/panel_settings.uc';

let ctx, hint, digits, confirm, eye, remove, stage, typed='', previous='', proposed='';
function paint_digits() {
	digits.text(eye.revealed ? typed : substr('******',0,length(typed)));
}
function clear_digits() {
	typed=''; eye.reset(); digits.text('');
}
function refresh() {
	let prompts={old:t('输入当前密码'),new:t('输入新的 6 位密码'),confirm:t('再次输入新密码'),done:t('未设置密码')};
	hint.text(prompts[stage]);
	eye.show(stage!='done');
	paint_digits();
	confirm.label.text(stage=='old' && remove ? t('移除') : (stage=='confirm' ? t('保存') : t('下一步')));
}
function start() {
	clear_digits(); previous=''; proposed='';
	stage=current_pin(uci.cursor()) ? 'old' : (remove ? 'done' : 'new');
	refresh();
}
function digit(k) {
	if (stage=='done' || length(typed)>=6) return;
	typed+=k; refresh();
}
function next() {
	if (stage=='done') return;
	if (length(typed)!=6) { hint.text(t('请输入完整的 6 位数字')); return; }
	if (stage=='old') {
		if (typed!=current_pin(uci.cursor())) { clear_digits(); refresh(); hint.text(t('当前密码错误')); return; }
		previous=typed; clear_digits();
		if (!remove) { stage='new'; refresh(); return; }
	} else if (stage=='new') {
		proposed=typed; clear_digits(); stage='confirm'; refresh(); return;
	} else if (typed!=proposed) {
		proposed=''; clear_digits(); stage='new'; refresh(); hint.text(t('两次密码不同，请重新输入')); return;
	}
	if (!store_pin(uci.cursor(),previous,remove ? '' : proposed)) {
		start(); hint.text(t('保存失败，请重试')); return;
	}
	stage='done'; clear_digits(); eye.show(false); proposed=''; previous='';
	restart_panel(hint);
}
function build(parent,context) {
	ctx=context; remove=ctx.params?.remove===true;
	header(parent,remove ? t('移除密码') : t('解锁密码'));
	eye=password_toggle(parent,ctx,208,4,72,33,paint_digits);
	box(parent,10,42,300,34,C.panel,4);
	hint=label(parent,17,48,217,22,'',15,C.ink);
	digits=label(parent,240,48,63,22,'',17,C.mint);
	for (let i=0;i<9;i++) {
		let k=''+(i+1);
		act(parent,ctx,10+(i%3)*101,81+int(i/3)*39,97,36,k,() => digit(k),'soft');
	}
	act(parent,ctx,10,198,97,36,t('删除'),() => {
		if (stage!='done' && length(typed)) {
			typed=substr(typed,0,length(typed)-1);
			if (!length(typed)) clear_digits();
			refresh();
		}
	},'quiet');
	act(parent,ctx,111,198,97,36,'0',() => digit('0'),'soft');
	confirm=act(parent,ctx,212,198,97,36,t('下一步'),next,'primary');
}
return {build,enter:start,leave:() => {clear_digits(); eye.show(false); previous=''; proposed='';}};
