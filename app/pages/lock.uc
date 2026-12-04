'use strict';
import { language, t } from '../lib/i18n.uc';

import * as lv from 'lv';
import { FONT_THIN_112 } from 'lvgl.assets';
import { rate_fmt } from 'lvgl.rate';
import { C, box, label, set_text } from '../lib/console.uc';
import { read_name } from '../lib/panel_name.uc';

const weekdays = ['周一','周二','周三','周四','周五','周六','周日'];
const months = ['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
const skies = {clear:'晴', partly:'晴间多云', cloud:'多云', fog:'雾', rain:'雨', snow:'雪', storm:'雷雨'};
let state, device_name, hour24, clock, date, meridiem, down, up;
let previous = {};

function write(key, widget, value) {
	if (previous[key] === value) return;
	previous[key] = value;
	widget.text(value);
}

function speed(bytes) {
	if (!bytes || bytes <= 0) return '0 B/s';
	if (bytes < 1000) return sprintf('%d B/s', bytes);
	let rate = rate_fmt(bytes);
	return rate.value + ' ' + rate.unit + '/s';
}

function update(source) {
	if (!source || source == 'clock' || source == 'weather') {
		let now = localtime(time());
		let day = t(weekdays[now.wday-1]);
		let line = language()=='en' ? sprintf('%s, %s %d',day,months[now.mon-1],now.mday) :
			sprintf('%d月%d日  %s',now.mon,now.mday,day);
		let wx = state.weather;
		if (wx?.temp != null)
			line += sprintf('    %s  %d°C', t(skies[wx.glyph] ?? '当地'), int(wx.temp));
		write('date', date, line);
		write('clock', clock, (hour24 ? state.clock_24 : state.clock_12) || '--:--');
		write('meridiem', meridiem, hour24 ? '' : (state.meridiem == 'PM' ? t('下午') : t('上午')));
	}
	if (!source || source == 'wan') {
		write('rx', down, speed(state.rx?.[-1]));
		write('tx', up, speed(state.tx?.[-1]));
	}
}

function build(parent, ctx) {
	state = ctx.state;
	hour24 = ctx.clock_24h;
	// Every visual on this screen passes touches to the engine's wake handler.
	box(parent, 0, 0, 320, 240, C.bg, 0).clickable(false);
	box(parent, 13, 14, 4, 16, C.mint, 2).clickable(false);
	device_name = label(parent, 23, 9, 215, 26, '', 17, C.ink);
	let badge = box(parent, 246, 9, 61, 25, C.raised, 8);
	badge.clickable(false);
	let badge_text = label(badge, 0, 3, 61, 19, t('已锁屏'), 13, C.mint);
	badge_text.style({text_align:lv.TEXT_ALIGN_CENTER});
	badge_text.clickable(false);

	clock = lv.label(parent);
	clock.style({text_font:FONT_THIN_112, text_color:C.ink, text_align:lv.TEXT_ALIGN_CENTER});
	clock.set({x:0, y:42, w:320});
	clock.clickable(false);
	meridiem = label(parent, 13, 35, 60, 21, '', 13, C.muted);
	meridiem.clickable(false);
	date = label(parent, 9, 136, 302, 24, '', 15, C.muted);
	date.style({text_align:lv.TEXT_ALIGN_CENTER});
	date.clickable(false);

	let rates = box(parent, 12, 167, 296, 35, C.panel, 9);
	rates.clickable(false);
	box(rates, 148, 7, 1, 21, C.rule, 0).clickable(false);
	label(rates, 10, 8, 42, 21, t('下载'), 13, C.muted).clickable(false);
	label(rates, 158, 8, 35, 21, t('上传'), 13, C.muted).clickable(false);
	down = label(rates, 55, 7, 93, 22, '', 15, C.mint);
	up = label(rates, 197, 7, 99, 22, '', 15, C.gold);
	down.clickable(false);
	up.clickable(false);

	let hint = label(parent, 14, 211, 292, 24, t('轻触屏幕唤醒'), 15, C.muted);
	hint.style({text_align:lv.TEXT_ALIGN_CENTER});
	hint.clickable(false);
}

function enter() {
	set_text(device_name, read_name().name, 17);
	update();
}

return { needs:['clock','wan','weather'], build, enter, update };
