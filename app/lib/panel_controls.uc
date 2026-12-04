'use strict';
import * as lv from 'lv';
import { C, act, label, set_text } from './console.uc';
import { t } from './i18n.uc';

export function button(parent,ctx,x,y,w,h,title,tap,accent) {
	return act(parent,ctx,x,y,w,h,title,tap,accent?'primary':'soft');
};
export function password_toggle(parent,ctx,x,y,w,h,on_change) {
	let control, toggle;
	function set_revealed(shown) {
		toggle.revealed = shown;
		control.label.text(t(shown ? '隐藏密码' : '显示密码'));
	}
	toggle = {
		revealed: false,
		reset: () => set_revealed(false),
		show: visible => control.obj.hidden(!visible)
	};
	control = button(parent,ctx,x,y,w,h,t('显示密码'),() => {
		set_revealed(!toggle.revealed);
		on_change(toggle.revealed);
	});
	return toggle;
};
export function password_text(widget,text,revealed,size) {
	widget.long_mode(revealed ? lv.LABEL_LONG_SCROLL : lv.LABEL_LONG_DOTS);
	set_text(widget,text,size);
};
export function line(parent,x,y,w,title) {
	return label(parent,x,y,w,22,title,15,C.ink);
};
