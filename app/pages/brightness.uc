/*
 * SPDX-License-Identifier: GPL-2.0-only
 * Adapted from blogic/glinet-panel-ui, ucode/pages/brightness.uc.
 * Modified for myluci on 2026-12-05 (backlight controls and touch layout).
 */
'use strict';
import { t } from '../lib/i18n.uc';
import * as lv from 'lv';
import { C, box, label, header, act } from '../lib/console.uc';

const left = 12, width = 296;
let ctx, value, fill;
function show(pct) {
	value.text(sprintf('%d%%',pct));
	fill.set({w:max(1,int(pct*width/100))});
}
function set(pct) {
	pct = min(100,max(10,pct));
	show(pct);
	ctx.brightness.set(pct);
}
function drag() {
	let point = lv.touch_point();
	if (!point) return;
	ctx.activity();
	set(int((point.x-left)*100/width));
}
function step(delta) {
	return () => {set(ctx.brightness.get()+delta);ctx.brightness.save();};
}
function build(parent, context) {
	ctx = context;
	box(parent, 0, 0, 320, 240, C.bg, 0);
	header(parent, t('屏幕亮度'));
	label(parent, 13, 52, 160, 22, t('背光强度'), 15, C.muted);
	value = label(parent, 12, 75, 283, 38, '', 27, C.ink);
	let bar = box(parent, left, 119, width, 43, C.panel, 9);
	fill = box(bar, 0, 0, width, 43, C.mint, 9);
	bar.clickable(true);
	bar.on(lv.EVENT_PRESSED, drag);
	bar.on(lv.EVENT_PRESSING, drag);
	bar.on(lv.EVENT_RELEASED, () => {ctx.activity();ctx.brightness.save();});
	act(parent, ctx, 12, 181, 145, 43, t('调暗'), step(-10), 'soft');
	act(parent, ctx, 163, 181, 145, 43, t('调亮'), step(10), 'soft');
}
return {needs:[], build, enter:() => show(ctx.brightness.get())};
