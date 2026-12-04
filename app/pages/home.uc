'use strict';
import { t } from '../lib/i18n.uc';

import * as lv from 'lv';
import { on_tap, C, box, label, act, set_text } from '../lib/console.uc';
import { read_name } from '../lib/panel_name.uc';

let state, device_name, clock, headline, detail, client_count, lamp;
let last = {};

function put(key, widget, value) {
	if (last[key] === value) return;
	last[key] = value;
	widget.text(value);
}

function station_interfaces() {
	let found = {};
	for (let radio, status in state.radios ?? {})
		for (let iface in status.interfaces ?? []) {
			if (iface.config?.mode != 'sta') continue;
			let nets = iface.config.network;
			for (let name in type(nets) == 'array' ? nets : split(nets ?? '', ' '))
				if (name) found[name] = true;
		}
	return found;
}

function uplink() {
	let stations = station_interfaces();
	let chosen, best = 999999999;
	for (let name, net in state.iface ?? {}) {
		if (!net.up || name == 'loopback' || net.l3_device == 'lo') continue;
		let wireless = !!(stations[name] || match(name, /(^|_)wwan[46]?$/));
		let wan = !!match(name, /^wan([46]|_[46])?$/);
		let addr = net['ipv4-address']?.[0]?.address ?? net['ipv6-address']?.[0]?.address;
		let score = 999999999;
		for (let route in net.route ?? []) {
			if (route.mask != 0 || (route.target != '0.0.0.0' && route.target != '::')) continue;
			if (route.table && route.table != 254 && route.table != 'main') continue;
			// Compare IPv4 before IPv6, then use the route metric within that family.
			let metric = int(route.metric ?? net.metric ?? 0);
			score = min(score, (route.target == '::' ? 1000000 : 0) + max(0, metric));
		}
		let routed = score < 999999999;
		if (!routed && (wan || wireless) && addr) score = 10000000 + int(net.metric ?? 0);
		if (score >= best) continue;
		best = score;
		let kind = wireless ? t('无线中继') : (wan ? 'WAN' : name);
		let title = t(routed ? (wireless ? '无线中继已连接' : (wan ? 'WAN 已连接' : '上行已连接')) : '上行接口就绪');
		chosen = { title, info: addr ?? kind, routed };
	}
	return chosen ?? { title:t('上行未连接'), info:t('可使用网线或无线中继'), routed:false };
}

function update(source) {
	if (!source || source == 'clock')
		put('clock', clock, state.clock_24 || '--:--');
	if (source && source != 'interfaces' && source != 'wireless') return;
	let link = uplink();
	put('headline', headline, link.title);
	put('detail', detail, link.info);
	if (last.routed !== link.routed) {
		lamp.style({ bg_color:link.routed ? C.mint : C.gold });
		last.routed = link.routed;
	}
	let total = 0;
	for (let network in state.networks ?? []) total += int(network.clients ?? 0);
	put('clients', client_count, sprintf('%d', total));
}

// Small filled shapes keep the silhouettes distinct even on the 320 px glass.
function icon(parent, kind, ink, surface) {
	if (kind == 'hotspot') {
		box(parent, 12, 12, 3, 14, ink, 1);
		box(parent, 32, 12, 3, 14, ink, 1);
		box(parent, 10, 25, 27, 12, ink, 4);
		box(parent, 14, 29, 3, 3, surface, 1);
		box(parent, 28, 29, 5, 3, surface, 1);
	} else if (kind == 'repeater') {
		for (let i = 0; i < 4; i++)
			box(parent, 10 + 6*i, 31 - 5*i, 4, 5 + 5*i, ink, 1);
	} else if (kind == 'panelsettings') {
		for (let i = 0; i < 3; i++) {
			box(parent, 11, 15 + 9*i, 24, 2, ink, 1);
			box(parent, i == 1 ? 24 : 15, 12 + 9*i, 5, 8, ink, 2);
		}
	} else {
		for (let i = 0; i < 4; i++)
			box(parent, 12 + (i%2)*13, 13 + int(i/2)*13, 9, 9, ink, 2);
	}
}

function tile(parent, ctx, x, y, name, title, style, ink, surface) {
	let enabled = false;
	for (let entry in ctx.root_entries)
		if (entry.name == name) enabled = true;
	let tile = act(parent, ctx, x, y, 147, 51, '', () => {
		if (enabled) ctx.go_root(name);
	}, style);
	tile.obj.clickable(enabled);
	let color = enabled ? ink : C.muted;
	icon(tile.obj, name, color, surface);
	label(tile.obj, 46, 14, 99, 28, title, 17, color);
}

function hit(parent,ctx,x,w,go) {
	let area=box(parent,x,0,w,77,C.panel,8);
	area.style({bg_opa:lv.OPA_TRANSP});
	area.clickable(true);
	on_tap(area,ctx,go);
}

function build(parent, ctx) {
	state = ctx.state;
	box(parent, 0, 0, 320, 240, C.bg, 0);
	box(parent, 12, 13, 4, 16, C.mint, 2);
	device_name = label(parent, 23, 8, 205, 28, '', 17, C.ink);
	clock = label(parent, 234, 9, 49, 23, '--:--', 15, C.muted);

	let hero = box(parent, 10, 40, 300, 77, C.panel, 12);
	lamp = box(hero, 12, 12, 7, 7, C.gold, 4);
	label(hero, 26, 5, 120, 22, t('网络上行 ›'), 13, C.muted);
	headline = label(hero, 11, 25, 194, 31, '', 21, C.ink);
	detail = label(hero, 12, 54, 194, 21, '', 13, C.muted);
	box(hero, 207, 13, 1, 51, C.rule, 0);
	label(hero, 220, 8, 78, 21, t('无线终端 ›'), 13, C.muted);
	client_count = label(hero, 218, 30, 77, 41, '', 28, C.mint);
	let targets=map(ctx.root_entries,entry => entry.name);
	hit(hero,ctx,0,207,() => ctx.go_root(last.routed && 'interfaces' in targets ? 'interfaces' : 'repeater'));
	if ('clients' in targets) hit(hero,ctx,209,91,() => ctx.go_root('clients'));

	tile(parent, ctx, 10, 124, 'hotspot', t('本机热点'), 'primary', C.bg, C.mint);
	tile(parent, ctx, 163, 124, 'repeater', t('无线中继'), 'soft', C.gold, C.raised);
	tile(parent, ctx, 10, 182, 'panelsettings', t('设备设置'), null, C.ink, C.panel);
	tile(parent, ctx, 163, 182, 'tools', t('更多工具'), null, C.ink, C.panel);
}

function enter() {
	set_text(device_name, read_name().name, 17);
	update();
}

return { needs:['interfaces','wireless','clock'], build, enter, update };
