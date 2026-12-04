'use strict';
import { button } from './panel_controls.uc';
import { t } from './i18n.uc';

const lower = ['qwertyuiop','asdfghjkl','zxcvbnm'];
const layouts = [lower,map(lower,s => uc(s)),['1234567890','!@#$%^&*()', '-_=+[]{}:;'],
	['~\x60|\\/?.>,<','"\x27'],['0123456789','ABCDEF']];

export function keyboard(parent,ctx,on_key,on_submit,compact) {
	let keys = [], controls = [], mode = 0, options = {};
	let top = compact ? 99 : 76, step = compact ? 31 : 39;
	function paint() {
		for (let r = 0; r < 3; r++)
			for (let c = 0; c < 10; c++) {
				let k = keys[r*10+c], ch=substr(layouts[mode][r] ?? '',c,1);
				k.obj.hidden(!options.edit || !length(ch));
				if (length(ch)) k.label.text(ch);
			}
		for (let i = 0; i < length(controls); i++)
			controls[i].obj.hidden(!options.edit || (mode == 4 && i < 4) || (options.letters && i < 3));
	}
	function pick(row,col) {
		return () => {
			let ch = substr(layouts[mode][row] ?? '',col,1);
			if (length(ch)) on_key(ch);
		};
	}
	for (let r=0;r<3;r++)
		for (let c=0;c<10;c++)
			push(keys,button(parent,ctx,2+c*32,top+r*step,29,step-3,'',pick(r,c)));
	for (let spec in [[2,43,'a/A',() => {mode = mode == 1 ? 0 : 1;paint();}],
		[47,49,'123',() => {mode=2;paint();}], [98,51,'#+=',() => {mode=3;paint();}],
		[151,53,t('空格'),() => on_key(' ')], [206,46,t('删除'),() => on_key(null)]])
		push(controls,button(parent,ctx,spec[0],193,spec[1],41,spec[2],spec[3]));
	let action = button(parent,ctx,254,193,64,41,'',on_submit,true);
	return {show:(edit,caption,hex,letters) => {
		options.edit=edit; options.letters=letters;
		if (letters) mode=0;
		else if (hex) mode=4; else if (mode==4) mode=0;
		paint(); action.obj.hidden(!caption);
		if (caption) action.label.text(caption);
	}};
};
