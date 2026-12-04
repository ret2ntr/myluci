'use strict';
import { t } from '../lib/i18n.uc';
import { C } from '../lib/console.uc';
import { status_list } from '../lib/status_list.uc';
let ctx, render;
function open_port(device) { return () => ctx.open('port', {device}); }
function update() {
	let rows = [];
	for (let port in ctx.state.ports) {
		let speed = port.up && port.speed ? sprintf('%d Mb/s',port.speed) : null;
		push(rows, {key:port.device, name:port.name, detail:speed ? port.device + '  ·  ' + speed : port.device,
			tag:port.up ? t('已连接') : t('未连接'), tone:port.up ? C.mint : C.muted,
			tap:open_port(port.device)});
	}
	render(rows);
}
function build(parent, context) {
	ctx = context;
	render = status_list(parent, ctx, t('物理端口'), t('未发现物理端口'));
}
return {needs:['ports'], build, enter:update, update};
