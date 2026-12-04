'use strict';
import { t } from '../lib/i18n.uc';

import * as fs from 'fs';
import { C, box, header, label, act } from '../lib/console.uc';
import { keyboard } from '../lib/panel_keyboard.uc';
import { password_toggle, password_text } from '../lib/panel_controls.uc';
import { name_length, MAX_NAME_CHARS } from '../lib/panel_name.uc';
import { wifi_key_valid } from '../lib/ap_config.uc';

const count = 5;
let ctx, is_name, device_name, generic, accept, pad, mode_button, limit, empty_prompt, limit_message;
let preview, status, composition, previous, next, candidates = [], remaining;
let visibility, password_error;
let value = '', reading = '', page = 0, pinyin = false, dict, finished = false;

function pop_character(s) {
	let pos = length(s) - 1;
	if (pos < 0) return '';
	while (pos > 0 && (ord(s,pos) & 0xc0) == 0x80) pos--;
	return substr(s,0,pos);
}

function group() {
	return dict?.[reading] ?? '';
}

function input_length(s) {
	return device_name || ctx.params.max_chars ? name_length(s) : length(s);
}

function draw_password() {
	let shown=visibility.revealed;
	let text=shown ? value : substr('****************',0,min(length(value),16));
	password_text(preview,text || empty_prompt,shown && !!length(value),15);
}

function clear_draft() {
	value=''; reading='';
	if (visibility) {
		visibility.reset();
		password_text(preview,'',false,15);
		remaining.text('');
	}
}

function update(message) {
	let size=input_length(value);
	if (is_name) preview.text(message ?? (value || empty_prompt));
	else {
		preview.set({y:message ? 0 : 7});
		password_error.text(message ?? '');
		password_error.hidden(!message);
		draw_password();
	}
	remaining.text(sprintf('%d/%d',size,limit));
	pad.show(true,ctx.params.submit_label ?? t('完成'),false,pinyin);
	if (!is_name) return;
	mode_button.label.text(pinyin?t('英文'):t('拼音'));

	let chars=group();
	// The dictionary is a sequence of three-byte BMP Han characters.
	let pages=int((length(chars)/3+count-1)/count);
	let show=pinyin && length(chars)>0;
	status.hidden(show);
	status.text(pinyin?(reading?t('没有匹配字，可退格重输'):t('输入拼音，点按候选字')):t('支持中文拼音和英文输入'));
	composition.hidden(!pinyin);
	if (pinyin)
		composition.text(reading ? reading+(pages>1?sprintf('  %d/%d',page+1,pages):'') : t('拼音'));
	previous.obj.hidden(!show || page==0);
	next.obj.hidden(!show || page+1>=pages);
	for (let i=0;i<count;i++) {
		let ch=substr(chars,3*(page*count+i),3);
		candidates[i].obj.hidden(!show || !length(ch));
		if (length(ch)) {
			candidates[i].label.text(ch);
		}
	}
}

function append(ch) {
	if (input_length(value+ch) > limit) {
		update(limit_message);
		return false;
	}
	value += ch;
	return true;
}

function choose(index) {
	if (!pinyin || finished) return;
	let ch = substr(group(),3 * (page*count+index),3);
	if (!length(ch) || !append(ch)) return;
	reading=''; page=0; update();
}

function choose_key(index) {
	return () => choose(index);
}

function key(ch) {
	if (finished) return;
	if (ch == null) {
		if (pinyin && length(reading)) {reading=pop_character(reading);page=0;}
		else value=pop_character(value);
	} else if (pinyin && ch==' ' && length(reading)) {
		choose(0); return;
	} else if (pinyin && match(ch,/^[a-zA-Z]$/)) {
		if (length(reading)>=6) {update(t('请先选字或修改拼音'));return;}
		reading+=lc(ch);page=0;
	} else if (!append(ch)) return;
	update();
}

function finish() {
	if (finished) return;
	if (pinyin && length(reading)) {update(t('请先选字或删除拼音'));return;}
	if (is_name && !generic && !length(value)) {update(device_name ? t('请输入屏幕名称') : t('请输入热点名称'));return;}
	if (device_name && input_length(value)<0) {update(t('名称包含无效字符'));return;}
	if (generic && ctx.params.min_chars && input_length(value)<ctx.params.min_chars) {update(limit_message);return;}
	if (is_name && input_length(value)>limit) {update(limit_message);return;}
	if (!generic && !is_name && (ctx.params.require_key || length(value)) && !wifi_key_valid(value,ctx.params.hex_psk)) {
		update(ctx.params.hex_psk ? t('输入 8 至 63 字节或 64 位十六进制密码') : t('密码须为 8 至 63 字节'));
		return;
	}
	finished=true;
	accept?.(value);
	clear_draft();
	ctx.back();
}

function toggle_mode() {
	if (finished) return;
	if (pinyin && length(reading)) {update(t('请先选字或删除拼音'));return;}
	if (!dict) {
		try {dict=json(fs.readfile('/usr/share/ucode/glinet-panel-ui/lib/pinyin/characters.json'));} catch (e) {}
		if (type(dict)!='object') {update(t('拼音词库暂不可用'));return;}
	}
	pinyin=!pinyin; page=0; update();
}

function build(parent,context) {
	ctx=context;
	device_name=ctx.params?.kind=='device_name';
	generic=ctx.params.kind=='text' || ctx.params.kind=='secret';
	is_name=device_name || ctx.params.kind=='ssid' || ctx.params.kind=='text';
	accept=ctx.params?.accept;
	limit=generic ? (ctx.params.max_chars ?? ctx.params.max_bytes ?? 255) : device_name ? MAX_NAME_CHARS : (is_name ? 32 : (ctx.params?.hex_psk ? 64 : 63));
	empty_prompt=generic ? ctx.params.title : (is_name ? (device_name ? t('输入屏幕名称') : t('输入热点名称')) : t('输入新密码'));
	limit_message=generic ? (ctx.params.length_error ?? t('最多 %d 字节',limit)) : device_name ? t('名称最多 %d 个字符',limit) :
		(is_name ? t('名称最多 32 字节') : t('密码最多 %d 字节',limit));
	value=is_name ? (ctx.params.value ?? '') : '';
	header(parent,ctx.params.title ?? (device_name ? t('新名称') : (is_name ? t('热点名称') : t('连接密码'))));
	let input=box(parent,6,is_name ? 42 : 40,308,is_name ? 25 : 35,C.panel,5);
	preview=label(input,7,2,241,21,'',15,C.ink);
	remaining=label(input,252,is_name ? 3 : 7,53,20,'',13,C.muted);
	pad=keyboard(parent,ctx,key,finish,is_name);
	if (is_name) {
		act(parent,ctx,155,4,55,35,t('清空'),() => {
			if (finished) return;
			value=''; reading=''; page=0; update();
		},'soft');
		mode_button=act(parent,ctx,215,4,65,35,t('拼音'),toggle_mode,'primary');
		status=label(parent,9,72,300,23,'',15,C.muted);
		composition=label(parent,7,202,141,25,'',15,C.mint);
		previous=act(parent,ctx,2,68,35,29,'‹',() => {if (page>0) page--;update();},'soft');
		next=act(parent,ctx,283,68,35,29,'›',() => {
			if ((page+1)*count*3<length(group())) page++;
			update();
		},'soft');
		for (let i=0;i<count;i++)
			push(candidates,act(parent,ctx,40+48*i,68,45,29,'',choose_key(i),'soft'));
	} else {
		visibility=password_toggle(parent,ctx,202,4,78,35,draw_password);
		password_error=label(input,7,17,240,18,'',13,C.gold);
	}
	update();
}

return {build,leave:clear_draft};
