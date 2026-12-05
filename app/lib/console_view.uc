/*
 * SPDX-License-Identifier: GPL-2.0-only
 * Adapted from blogic/ucode-mod-lvgl, ucode/lvgl/page.uc.
 * Modified for myluci on 2026-12-05 (navigation and display lifecycle).
 */
'use strict';
import * as lv from 'lv';
import { IMAGE_BACK, IMAGE_LOCK } from 'lvgl.assets';
import { page_load, subpage_load } from 'lvgl.loader';
import { state, source_subscribe, source_release, source_watch } from 'lvgl.sampler';
import { on_tap, C, box } from './console.uc';
import { language, save_language, t } from './i18n.uc';

let activity, wake, idle, schedule, brightness;
let nav={};
let work=[], pages=[], roots={}, entries=[], stack=[], history=[];
let surface, lock, keypad, current, root_name;
let page_languages={}, pin_options;
let locked=true, pinning=false, extra;
const main_roots=['hotspot','repeater','panelsettings','tools'];

export function activity_watch(fn) {activity=fn;};
export function wake_watch(fn) {wake=fn;};
export function idle_watch(fn) {idle=fn;};
export function defer_watch(fn) {schedule=fn;};
export function brightness_watch(fns) {brightness=fns;};

function defer(fn) {push(work,fn);schedule?.();}
export function nav_flush() {
	let queue=work;
	work=[];
	for (let fn in queue) fn();
};
function screen() {
	let obj=lv.screen_create();
	obj.style({bg_color:C.bg,bg_opa:lv.OPA_COVER,border_width:0,pad_all:0});
	obj.scrollbar(lv.SCROLLBAR_OFF);
	obj.scrollable(false);
	return obj;
}
function leave() {
	if (!current) return;
	let old=current;
	current=null;
	old.page.leave?.();
	source_release(old.page.needs);
	old.obj.hidden(true);
}
function show(entry) {
	entry.obj.hidden(false);
	current=entry;
	source_subscribe(entry.page.needs);
	entry.page.enter?.();
	if (!entry.page.enter)
		for (let name in entry.page.needs) entry.page.update?.(name);
}
function unwind() {
	while (length(stack)) pop(stack).obj.delete();
}
function icon(parent,x,image,fn) {
	let hit=box(parent,x,2,36,36,C.bg,9);
	hit.style({bg_color:C.raised},lv.PART_MAIN|lv.STATE_PRESSED);
	hit.clickable(true);
	let mark=lv.image(hit);
	mark.src(image);
	mark.style({image_recolor:C.muted,image_recolor_opa:lv.OPA_COVER});
	mark.set({align:lv.ALIGN_CENTER});
	mark.clickable(false);
	on_tap(hit,{activity:() => activity?.()},fn);
}
function later(entry,fn) {
	if (current != entry) return false;
	defer(() => {if (current == entry) fn();});
	return true;
}
function make(page,parent,params,kind,opts) {
	let obj=box(parent,0,0,320,240,C.bg,0);
	let entry={page,obj,language:language()};
	let ctx={...extra,...opts,state,config:page.config,params,root_entries:entries,
		activity:() => activity?.(), defer:fn => later(entry,fn),
		open:(name,p) => later(entry,() => nav.open(name,p)),
		back:after => later(entry,() => {
			if (nav.back() && type(after)=='function') after();
		}),
		go_root:name => later(entry,() => nav.go(name)),
		set_language:code => {
			if (current !== entry || locked || pinning)
				return {ok:false,error:t('保存语言失败，请重试')};
			let result=save_language(code);
			if (result.ok) later(entry,() => nav.go('panelsettings'));
			return result;
		},
		brightness:{get:() => brightness?.get() ?? 100,set:v => brightness?.set(v),save:() => brightness?.save()}};
	if (kind=='lock') {
		obj.clickable(true);
		obj.on(lv.EVENT_PRESSED,() => {lv.touch_drop();wake?.();});
	} else if (kind=='pin') {
		ctx.unlock=() => later(entry,nav.wake);
	} else {
		obj.clickable(true);
		obj.on(lv.EVENT_PRESSED,ctx.activity);
	}
	try {
		page.build(obj,ctx);
		if (kind=='root' || kind=='child') {
			if (page.name!='home') icon(obj,3,IMAGE_BACK,ctx.back);
			icon(obj,283,IMAGE_LOCK,() => later(entry,() => idle?.()));
		}
	} catch(e) {
		obj.delete();
		warn(sprintf('console: could not build %s: %s\n',page.name,e));
		return null;
	}
	obj.hidden(true);
	return entry;
}
export function ui_build(list,lock_page,pin_page,pin,clock_24h,options) {
	pages=list; extra={...options,clock_24h};
	entries=map(pages,p => ({name:p.name,title:p.config?.title}));
	for (let p in pages) page_languages[p.name]=language();
	root_name='home';
	surface=screen();
	lock=make(lock_page,surface,{},'lock',{clock_24h});
	if (pin) {
		pin_options={pin};
		keypad=make(pin_page,surface,{},'pin',pin_options);
	}
	if (!lock || (pin && !keypad)) die('Cannot build lock screen or keypad');
	source_watch(name => {
		if (current && name in current.page.needs) current.page.update?.(name);
	});
	lv.screen_load(surface);
	show(lock);
};
export function view_status() {
	return {locked,pin:pinning,depth:length(stack),index:index(map(entries,e => e.name),root_name),
		page:length(stack) ? stack[-1].page.name : root_name,root:root_name,pages:map(entries,e => e.name)};
};
function select_root(name) {
	if (type(name)=='int') name=pages[name]?.name;
	let i=index(map(entries,e => e.name),name);
	if (i<0) return false;
	let page=pages[i], old=roots[name], next=old;
	if (page_languages[name] !== language()) {
		// A page's module may hold widget arrays, timers or translated constants.
		// Load a fresh instance before discarding the previous language's widgets.
		page=page_load(name,page.config);
		if (!page) return false;
		next=null;
	}
	if (!next) next=make(page,surface,{},'root',{});
	if (!next) return false;
	leave();unwind();
	if (old && old!==next) old.obj.delete();
	roots[name]=next; pages[i]=page; page_languages[name]=language();
	locked=false;pinning=false;root_name=name;
	show(next);
	return true;
};
export function view_goto(name) {
	let ok=select_root(name);
	if (ok) history=[];
	return ok;
};
function navigate(name) {
	let previous=root_name;
	if (!select_root(name)) return false;
	if (name=='home') history=[];
	else if (name!=previous) push(history,previous);
	return true;
}
export function view_open(name,params) {
	if (locked || pinning || length(stack)>=5 || type(name)!='string' || !match(name,/^[a-zA-Z0-9_]+$/)) return false;
	let page=subpage_load(name);
	if (!page) return false;
	let entry=make(page,surface,params ?? {},'child',{});
	if (!entry) return false;
	leave();push(stack,entry);show(entry);
	return true;
};
export function view_back() {
	if (pinning) {
		idle?.();
		return true;
	}
	if (locked) return false;
	if (!length(stack)) {
		if (root_name=='home') return false;
		return select_root(length(history) ? pop(history) : (root_name in main_roots ? 'home' : 'tools'));
	}
	leave();pop(stack).obj.delete();
	show(length(stack) ? stack[-1] : roots[root_name]);
	return true;
};
function localized_entry(old,kind,opts) {
	if (old.language == language()) return old;
	let page=page_load(old.page.name,old.page.config);
	let next=page ? make(page,surface,{},kind,opts) : null;
	if (!next) return old;
	old.obj.delete();
	return next;
}
export function view_lock() {
	// Leave first so a PIN animation or concealed editor can release its widgets.
	leave();
	lock=localized_entry(lock,'lock',{clock_24h:extra.clock_24h});
	unwind();history=[];root_name='home';locked=true;pinning=false;show(lock);
};
export function view_pin() {
	if (!keypad) return false;
	leave();keypad=localized_entry(keypad,'pin',pin_options);
	locked=false;pinning=true;show(keypad);
	return true;
};
export function view_wake() {return view_goto('home');};

nav={open:view_open,back:view_back,go:navigate,wake:view_wake};
