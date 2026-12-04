'use strict';
import { t } from '../lib/i18n.uc';
import { C, box, label, header } from '../lib/console.uc';

let state, meters = {};
const specs = [
	['cpu','处理器','%',0,100], ['temp','芯片温度','°C',30,90],
	['mem','内存占用','%',0,100], ['flash','存储占用','%',0,100]
];

function build(parent, ctx) {
	state = ctx.state;
	box(parent, 0, 0, 320, 240, C.bg, 0);
	header(parent, t('系统状态'));
	for (let i = 0; i < length(specs); i++) {
		let spec = specs[i];
		let card = box(parent, 12+(i%2)*151, 46+int(i/2)*94, 145, 87, C.panel, 10);
		label(card, 10, 5, 124, 21, t(spec[1]), 13, C.muted);
		let value = label(card, 10, 27, 125, 36, '', 27, C.ink);
		box(card, 11, 70, 121, 5, C.rule, 3);
		let fill = box(card, 11, 70, 1, 5, C.mint, 3);
		meters[spec[0]] = {value,fill,last:false};
	}
}
function update() {
	for (let spec in specs) {
		let value = state[spec[0]], meter = meters[spec[0]];
		if (meter.last === value) continue;
		meter.last = value;
		meter.value.text(value != null ? sprintf('%d%s', value, spec[2]) : '—');
		let fraction = (int(value ?? 0) - spec[3]) / (spec[4] - spec[3] + 0.0);
		let width = max(0, min(121, int(fraction*121)));
		meter.fill.hidden(!width || value == null);
		meter.fill.set({w:max(1,width)});
		meter.fill.style({bg_color:fraction >= 0.9 ? C.red : (fraction >= 0.7 ? C.gold : C.mint)});
	}
}
return {needs:['cpu','sysinfo','temp'], build, enter:update, update};
