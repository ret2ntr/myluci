'use strict';

import * as lv from 'lv';
import { C, box, label, header, act, set_text } from '../lib/console.uc';
import { t } from '../lib/i18n.uc';

const network = [ 'qrcodes', 'clients', 'traffic', 'wifi', 'radio' ];
const device = [ 'interfaces', 'ports', 'system', 'weather' ];
const excluded = [ 'home', 'tools', 'hotspot', 'repeater', 'panelsettings', 'wifitoggles', 'brightness', 'reboot' ];
const names = {
	qrcodes:['热点二维码','扫码连接 Wi-Fi'], clients:['已连设备','信号与地址'],
	traffic:['流量监测','下载与上传'], wifi:['无线网络','SSID 与频段'],
	radio:['无线电状态','信道与带宽'],
	interfaces:['网络接口','IPv4 / IPv6'], ports:['物理端口','链路与速率'],
	system:['系统状态','温度与负载'], weather:['当地天气','实况与预报'],
	touch:['触摸测试','检查触点'], fonts:['字体预览','显示字样'], colours:['颜色测试','检查色彩']
};
const titles = ['网络','设备'];
const accents = [C.mint,C.gold];

function categories(available) {
	let by_name = {}, groups = [[],[]];
	for (let entry in available)
		if (!(entry.name in excluded)) by_name[entry.name] = entry;
	for (let i = 0; i < 2; i++)
		for (let name in i ? device : network)
			if (by_name[name]) {
				push(groups[i], by_name[name]);
				delete by_name[name];
			}
	for (let entry in available)
		if (by_name[entry.name]) {
			push(groups[1], entry);
			delete by_name[entry.name];
		}
	return groups;
}

function build(parent, ctx) {
	let groups = categories(ctx.root_entries);
	let current = length(groups[0]) || !length(groups[1]) ? 0 : 1;
	let pages = [0,0], tabs = [], cells = [], prev, next, position, empty;
	box(parent, 0, 0, 320, 240, C.bg, 0);
	header(parent, t('更多工具'));

	function paint() {
		let items = groups[current], page = pages[current], accent = accents[current];
		let count = int((length(items)+5)/6);
		for (let i = 0; i < 2; i++) {
			let selected = i == current;
			tabs[i].obj.style({bg_color:selected ? accents[i] : C.panel});
			tabs[i].label.style({text_color:selected ? C.bg : C.muted});
			tabs[i].obj.clickable(!!length(groups[i]));
		}
		prev.obj.hidden(count < 2);
		next.obj.hidden(count < 2);
		position.hidden(count < 2);
		if (count > 1) position.text(sprintf('%d / %d', page+1, count));
		empty.hidden(!!length(items));
		for (let i = 0; i < 6; i++) {
			let entry = items[page*6+i], cell = cells[i];
			cell.button.obj.hidden(!entry);
			cell.entry = entry;
			if (!entry) continue;
			let words = names[entry.name];
			cell.mark.style({bg_color:accent});
			cell.name.set({y:words ? 1 : 12});
			set_text(cell.name, words ? t(words[0]) : (entry.title || entry.name), 17);
			set_text(cell.detail, words ? t(words[1]) : '', 13);
		}
	}

	function change_page(delta) {
		let count = int((length(groups[current])+5)/6);
		if (count > 1) {
			pages[current] = (pages[current]+delta+count)%count;
			paint();
		}
	}
	function choose_tab(index) {
		return () => {current=index;paint();};
	}
	function open_cell(index) {
		return () => {
			let entry = cells[index].entry;
			if (entry) ctx.go_root(entry.name);
		};
	}

	prev = act(parent, ctx, 140, 4, 42, 35, '‹', () => change_page(-1), 'soft');
	position = label(parent, 185, 12, 46, 21, '', 13, C.muted);
	position.style({text_align:lv.TEXT_ALIGN_CENTER});
	next = act(parent, ctx, 234, 4, 42, 35, '›', () => change_page(1), 'soft');
	for (let i = 0; i < 2; i++)
		push(tabs, act(parent, ctx, 12+i*151, 42, 145, 34, t(titles[i]), choose_tab(i), 'soft'));
	empty = label(parent, 18, 100, 280, 28, t('当前没有可用工具'), 15, C.muted);
	for (let i = 0; i < 6; i++) {
		let x = 12+(i%2)*151, y = 82+int(i/2)*52;
		let tile = act(parent, ctx, x, y, 145, 46, '', open_cell(i));
		let mark = box(tile.obj, 9, 11, 3, 24, C.mint, 2);
		let name = label(tile.obj, 19, 1, 124, 25, '', 17, C.ink);
		let detail = label(tile.obj, 19, 24, 124, 21, '', 13, C.muted);
		push(cells, {button:tile,mark,name,detail});
	}
	paint();
}

return {needs:[], build};
