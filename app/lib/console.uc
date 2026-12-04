'use strict';
import * as lv from 'lv';
import { readfile } from 'fs';
import { FONT_REG_13, FONT_SEMI_15, FONT_SEMI_21, FONT_REG_26 } from 'lvgl.assets';

export const C = {bg:0x10191f, panel:0x1b2a31, raised:0x2b3c42, ink:0xf0f2e9,
	muted:0xa8bcb9, mint:0x83e5bc, gold:0xffca7c, rule:0x405359, red:0xffa898};
const font_dir='/usr/share/ucode/glinet-panel-ui/fonts/';
let fonts={}, coverage;

function full_face_needed(text) {
	// readfile returns bytes. The generated strings are valid UTF-8, so whole
	// codepoints can be searched directly without depending on the locale.
	for (let i=0; i<length(text);) {
		let byte=ord(text,i);
		if (byte<128) { i++; continue; }
		let bytes=byte<224 ? 2 : (byte<240 ? 3 : 4);
		coverage ??= readfile(font_dir+'console-coverage.txt') ?? '';
		if (index(coverage,substr(text,i,bytes))<0) return true;
		i+=bytes;
	}
	return false;
}

function face(size,text) {
	let n = size <= 15 ? 14 : (size <= 17 ? 17 : (size <= 21 ? 21 : 27));
	// Empty small labels carry changing names, notes and keyboard candidates.
	let wide=(!length(text) && n<=17) || full_face_needed(text);
	let family=wide ? 'ssid-' : 'console-';
	if (wide && n>17) n=17;
	let key=family+n;
	if (!(key in fonts)) {
		let font=lv.font_load(font_dir+key+'.bin');
		fonts[key]=font != null && font>=0 ? font :
			({'14':FONT_REG_13,'17':FONT_SEMI_15,'21':FONT_SEMI_21,'27':FONT_REG_26})[n];
	}
	return fonts[key];
}
export function text_width(text,size) {
	return lv.text_width(face(size,text),text);
};
export function set_text(widget,text,size) {
	widget.style({text_font:face(size ?? 15,text ?? '')});
	widget.text(text ?? '');
};
export function box(parent,x,y,w,h,color,radius) {
	let obj=lv.obj(parent);
	obj.set({x,y,w,h});
	obj.style({bg_color:color ?? C.bg,bg_opa:lv.OPA_COVER,radius:radius ?? 0,border_width:0,pad_all:0});
	obj.scrollbar(lv.SCROLLBAR_OFF);
	obj.scrollable(false);
	obj.clickable(false);
	return obj;
};
export function label(parent,x,y,w,h,text,size,color) {
	let obj=lv.label(parent);
	obj.set({x,y,w,h});
	obj.style({text_font:face(size ?? 15,text ?? ''),text_color:color ?? C.ink,pad_all:0});
	obj.long_mode(lv.LABEL_LONG_DOTS);
	obj.text(text ?? '');
	obj.clickable(false);
	return obj;
};
export function on_tap(obj,ctx,fn) {
	if (!fn) return;
	obj.clickable(true);
	let start, moved=false;
	function track() {
		let pt=lv.touch_point();
		if (pt && start && (pt.x-start.x>12 || start.x-pt.x>12 || pt.y-start.y>12 || start.y-pt.y>12)) moved=true;
	}
	obj.on(lv.EVENT_PRESSED,() => {ctx.activity();start=lv.touch_point();moved=false;});
	obj.on(lv.EVENT_PRESSING,track);
	obj.on(lv.EVENT_RELEASED,track);
	obj.on(lv.EVENT_CLICKED,() => {track();if (!moved) fn();});
};
export function act(parent,ctx,x,y,w,h,text,fn,style) {
	let bg=({'primary':C.mint,'soft':C.raised,'quiet':C.bg})[style] ?? C.panel;
	let obj=box(parent,x,y,w,h,bg,8);
	obj.style({bg_color:style=='primary' ? 0x56bf9d : C.rule},lv.PART_MAIN | lv.STATE_PRESSED);
	let caption=label(obj,0,0,w,19,text,15,style=='primary'?C.bg:C.ink);
	caption.style({text_align:lv.TEXT_ALIGN_CENTER});
	caption.set({align:lv.ALIGN_CENTER});
	on_tap(obj,ctx,fn);
	return {obj,label:caption};
};
export function header(parent,title) {
	return label(parent,46,8,232,31,title,21,C.ink);
};
export function scroller(parent,ctx,x,y,w,h) {
	let obj=box(parent,x,y,w,h,C.bg,0);
	obj.scrollable(true);
	obj.scroll_dir(lv.DIR_VER);
	obj.flag('scroll_elastic',false);
	obj.clickable(true);
	obj.on(lv.EVENT_PRESSED,ctx.activity);
	return obj;
};
export function row(parent,ctx,y,title,detail,fn,opts) {
	opts ??= {};
	let w=opts.w ?? 296, h=opts.h ?? 44;
	let obj=box(parent,0,y,w,h,C.panel,8);
	let trail=opts.tag ?? (fn ? '›' : '');
	let tail=trail ? min(int(w/2),max(25,lv.text_width(face(14,trail),trail)+14)) : 0;
	let available=w-tail-20;
	if (detail != null && detail != '') {
		label(obj,11,2,available,22,title,17,C.ink);
		label(obj,11,h-21,opts.full_detail ? w-22 : available,19,detail,13,C.muted);
	} else if (opts.wrap_title) {
		let caption=label(obj,11,2,available,h-4,title,17,C.ink);
		caption.long_mode(lv.LABEL_LONG_WRAP);
	} else label(obj,11,int((h-21)/2),available,22,title,17,C.ink);
	if (trail) {
		let tag_y=opts.full_detail && detail ? 3 : int((h-20)/2);
		let tag=label(obj,w-tail-8,tag_y,tail,21,trail,15,opts.tone ?? C.mint);
		tag.style({text_align:lv.TEXT_ALIGN_RIGHT});
	}
	obj.style({bg_color:C.raised},lv.PART_MAIN | lv.STATE_PRESSED);
	on_tap(obj,ctx,fn);
	return obj;
};
