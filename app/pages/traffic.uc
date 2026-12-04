'use strict';
import { t } from '../lib/i18n.uc';
import { bars_new, bar_scaled } from 'lvgl.widget';
import { rate_fmt } from 'lvgl.rate';
import { C, box, label, header } from '../lib/console.uc';

let state, down, up;
const graph_w = 270, graph_h = 27;
function meter(parent, y, title, color, points) {
	let card = box(parent, 12, y, 296, 87, C.panel, 10);
	label(card, 13, 8, 87, 22, title, 15, color);
	let value = label(card, 111, 6, 174, 33, '', 21, C.ink);
	let bars = bars_new(card, color, 13, 48, graph_w, graph_h, points);
	return {value,bars};
}
function refresh(meter, history) {
	let latest = history[-1] ?? 0;
	let rate = rate_fmt(latest);
	meter.value.text(latest < 1000 ? sprintf('%d B/s', latest) : rate.value + ' ' + rate.unit + '/s');
	meter.bars.points(0, map(history, value => bar_scaled(value, max(1,state.bucket), graph_h)));
}
function build(parent, ctx) {
	state = ctx.state;
	box(parent, 0, 0, 320, 240, C.bg, 0);
	header(parent, t('WAN 流量'));
	down = meter(parent, 46, t('下载速率'), C.mint, ctx.points);
	up = meter(parent, 140, t('上传速率'), C.gold, ctx.points);
}
function update() { refresh(down, state.rx); refresh(up, state.tx); }
return {needs:['wan'], build, enter:update, update};
