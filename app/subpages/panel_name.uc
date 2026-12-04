'use strict';
import { t } from '../lib/i18n.uc';
import * as lv from 'lv';
import { C, box, label, act, header, set_text } from '../lib/console.uc';
import { DEFAULT_NAME, read_name, save_name } from '../lib/panel_name.uc';

let ctx, original, initial, draft, caption, preview, message;
let saving=false, problem='';

function refresh() {
	let changed=draft!==initial;
	set_text(caption,changed ? t('新名称') : t('当前名称'),15);
	set_text(preview,draft ?? DEFAULT_NAME,17);
	let hint=changed ? (draft==null ? t('保存后恢复默认名称') : t('保存后显示在主页和锁屏')) : t('此名称显示在主页和锁屏');
	set_text(message,problem || hint,15);
	message.style({text_color:problem ? C.gold : C.muted});
}

function edit() {
	if (saving) return;
	ctx.open('ap_text',{kind:'device_name',title:t('新名称'),value:draft ?? DEFAULT_NAME,
		accept:value => {
			draft=value==DEFAULT_NAME && !original.custom ? null : value;
			problem='';
		}});
}

function restore() {
	if (saving) return;
	draft=null; problem=''; refresh();
}

function commit() {
	if (saving) return;
	if (draft===initial) {ctx.back(); return;}
	saving=true;
	ctx.defer(() => {
		let reply;
		try {reply=save_name(draft,original);} catch(e) {}
		if (reply?.ok) {ctx.back(); return;}
		saving=false;
		problem=t(reply?.error || '保存失败，请重试');
		refresh();
	});
}

function build(parent,context) {
	ctx=context;
	original=read_name();
	initial=original.custom ? original.name : null;
	draft=initial;
	header(parent,t('屏幕名称'));
	act(parent,ctx,216,4,64,33,t('保存'),commit,'primary');
	let card=box(parent,12,46,296,103,C.panel,8);
	caption=label(card,13,7,270,21,t('当前名称'),15,C.muted);
	preview=label(card,13,31,270,63,'',17,C.ink);
	preview.long_mode(lv.LABEL_LONG_WRAP ?? 0);
	message=label(parent,14,148,292,24,'',15,C.muted);
	act(parent,ctx,12,177,144,46,t('编辑'),edit,'primary');
	act(parent,ctx,163,177,145,46,t('恢复默认'),restore,'soft');
}
return {build,enter:refresh};
