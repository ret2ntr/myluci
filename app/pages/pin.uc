/*
 * SPDX-License-Identifier: GPL-2.0-only
 * Adapted from blogic/glinet-panel-ui, ucode/pages/pin.uc.
 * Modified for myluci on 2026-12-05 (PIN entry, error feedback and keypad layout).
 */
'use strict';
import { t } from '../lib/i18n.uc';

import * as lv from 'lv';
import * as uloop from 'uloop';
import { PIN_LEN } from '../lib/theme.uc';
import { password_toggle } from '../lib/panel_controls.uc';
import { C, box, label, act } from '../lib/console.uc';

const prompt_text = '输入解锁密码';
const dot_x = 160, dot_step = 12, dot_y = 25;
const shake = [-3,3,-2,2,0];
let expected, unlock, prompt, digits, eye, dots = [], timer;
let entered = '', shaking = false, step = 0, accepted = false;

function repaint(error) {
	digits.text(eye.revealed ? entered : '');
	for (let i = 0; i < length(dots); i++) {
		dots[i].hidden(eye.revealed);
		let color = error ? C.red : (i < length(entered) ? C.mint : C.rule);
		dots[i].style({ bg_color:color });
	}
}

function shake_tick() {
	if (!shaking) return;
	if (step == length(shake)) {
		entered = '';
		shaking = false;
		eye.show(true);
		repaint(false);
		return;
	}
	let dx = shake[step++];
	for (let i = 0; i < length(dots); i++) dots[i].set({x:dot_x+i*dot_step+dx});
	timer.set(45);
}

function reset() {
	eye.reset(); eye.show(true);
	accepted = false;
	shaking = false;
	entered = '';
	for (let i = 0; i < length(dots); i++) dots[i].set({x:dot_x+i*dot_step});
	prompt.text(t(prompt_text));
	prompt.style({text_color:C.ink});
	repaint(false);
}

function digit(text) {
	return () => {
		if (shaking || accepted || length(entered) >= PIN_LEN) return;
		prompt.text(t(prompt_text));
		prompt.style({text_color:C.ink});
		entered += text;
		if (length(entered) != PIN_LEN) { repaint(false); return; }
		eye.reset(); eye.show(false);
		if (entered === expected) {
			entered = '';
			accepted = true;
			repaint(false);
			unlock();
		} else {
			prompt.text(t('密码不正确'));
			prompt.style({text_color:C.red});
			repaint(true);
			step = 0;
			shaking = true;
			timer.set(45);
		}
	};
}

function erase(all) {
	if (shaking || accepted) return;
	entered = all ? '' : substr(entered, 0, max(0,length(entered)-1));
	if (!length(entered)) eye.reset();
	prompt.text(t(prompt_text));
	prompt.style({text_color:C.ink});
	repaint(false);
}

function build(parent, ctx) {
	expected = ctx.pin;
	unlock = ctx.unlock;
	box(parent, 0, 0, 320, 240, C.bg, 0);
	act(parent, ctx, 10, 5, 45, 35, t('返回'), () => ctx.back(), 'soft');
	prompt = label(parent, 61, 13, 94, 27, t(prompt_text), 15, C.ink);
	digits = label(parent, dot_x, 12, 72, 29, '', 17, C.ink);
	eye = password_toggle(parent, ctx, 235, 5, 75, 35, () => repaint(false));
	for (let i = 0; i < PIN_LEN; i++)
		push(dots, box(parent, dot_x+i*dot_step, dot_y, 10, 6, C.rule, 3));

	for (let i = 0; i < 9; i++) {
		let value = sprintf('%d', i+1);
		act(parent, ctx, 10 + (i%3)*102, 47 + int(i/3)*46,
		    96, 41, value, digit(value), 'soft');
	}
	act(parent, ctx, 10, 185, 96, 41, t('清空'), () => erase(true), 'quiet');
	act(parent, ctx, 112, 185, 96, 41, '0', digit('0'), 'soft');
	let erase_key = act(parent, ctx, 214, 185, 96, 41, t('删除'), () => erase(false), 'quiet');
	erase_key.obj.on(lv.EVENT_LONG_PRESSED, () => erase(true));
	timer = uloop.timer(-1, shake_tick);
}

function leave() {
	timer.set();
	shaking = false;
	entered = '';
	eye.reset();
	eye.show(false);
	repaint(false);
}

return { needs:[], build, enter:reset, leave };
