'use strict';
import { C, box, label, act, header } from '../lib/console.uc';
import { keyboard } from '../lib/panel_keyboard.uc';
import { check_current, change_password, MAX_CURRENT, MAX_NEW } from '../lib/admin_password.uc';

const fields = {
	current:['1/3  当前密码','输入 root 当前密码。尚未设置可留空。'],
	proposed:['2/3  新密码',sprintf('最多 %d 字节，可含空格和符号。',MAX_NEW)],
	repeat:['3/3  确认新密码','再输入一次新密码。']
};
let ctx, form, heading, mask, notice, pad, previous, format;
let review, result_title, result_info, edit, save;
let stage='current', old='', fresh='', typed='', count=0;
let unicode=false, pending='';

function clear_input() {
	typed=''; count=0; unicode=false; pending='';
}

function wipe() {
	old=''; fresh=''; clear_input();
}

function feedback(text) {
	let help=unicode ? (pending ? sprintf('已输入 %d 位十六进制数字，点加入',length(pending)) :
		'输入 Unicode 十六进制码位，点加入') : fields[stage][1];
	notice.text(text || help);
	notice.style({text_color:text ? C.gold : C.muted});
}

function masked() {
	// Only the number of entered characters is sent to LVGL.
	mask.text(count>8 ? sprintf('********  (%d)',count) : substr('********',0,count));
}

function paint(message) {
	let input=stage in fields, checking=stage=='checking';
	form.hidden(!input && !checking);
	review.hidden(input || checking);
	previous.obj.hidden(stage!='proposed' && stage!='repeat');
	format.obj.hidden(!input);
	format.label.text(unicode ? 'ABC' : 'U+');
	let caption=unicode ? '加入' : (stage=='repeat' ? '核对' : '下一步');
	pad.show(input,input ? caption : null,unicode);
	if (checking) {
		heading.text(fields.current[0]); mask.text('');
		notice.text('正在验证当前密码…');
		notice.style({text_color:C.muted});
		return;
	}
	if (input) {
		heading.text(fields[stage][0]); masked(); feedback(message);
		return;
	}
	let same=stage=='unchanged', done=stage=='done' || same, busy=stage=='saving';
	result_title.text(same ? '新旧密码相同' : (done ? '管理密码已更新' : (busy ? '正在保存…' : '确认修改管理密码？')));
	result_info.text(same ? '仍可使用原密码登录 SSH 和 LuCI。' :
		(done ? '下次登录 SSH 或 LuCI 时使用新密码。' : '将更新 root 的 SSH 和 LuCI 登录密码。'));
	edit.obj.hidden(done || busy);
	save.obj.hidden(busy);
	save.label.text(done ? '完成' : '保存');
}

function append_char(ch) {
	let limit=stage=='current' ? MAX_CURRENT : MAX_NEW;
	if (length(typed)+length(ch)>limit) {
		feedback(sprintf('密码最多可输入 %d 字节',limit));
		return;
	}
	typed+=ch; count++; masked(); feedback(null);
}

function type_key(ch) {
	if (!(stage in fields)) return;
	if (ch==null) {
		if (unicode && length(pending)) pending=substr(pending,0,length(pending)-1);
		else if (length(typed)) {
			let start=length(typed)-1;
			while (start>0 && (ord(typed,start)&0xc0)==0x80) start--;
			typed=substr(typed,0,start); count--;
		}
		masked(); feedback(null);
	} else if (unicode) {
		if (!match(ch,/^[0-9A-Fa-f]$/)) return;
		if (length(pending)>=6) {feedback('码位最多 6 位，可删除后重输'); return;}
		pending+=ch; feedback(null);
	} else append_char(ch);
}

function toggle_format() {
	if (!(stage in fields)) return;
	let discarded=!!length(pending);
	unicode=!unicode; pending='';
	paint(discarded ? '未加入的码位已清除' : null);
}

function insert_unicode() {
	if (!length(pending)) {feedback('请先输入码位，或点 ABC 返回'); return;}
	let cp=hex(pending);
	pending='';
	if (cp<0x20 || (cp>=0x7f && cp<=0x9f) || (cp>=0xd800 && cp<=0xdfff) || cp>0x10ffff) {
		feedback('无效码位或控制字符，请重新输入');
		return;
	}
	append_char(uchr(cp));
}

function next_field() {
	if (!(stage in fields)) return;
	if (unicode) {insert_unicode(); return;}
	if (stage=='current') {
		old=typed; clear_input(); stage='checking'; paint();
		ctx.defer(() => {
			if (stage!='checking') return;
			let reply;
			try { reply=check_current(old); } catch (e) {}
			if (reply?.ok) { stage='proposed'; paint(); return; }
			wipe(); stage='current'; paint(reply?.error || '验证失败，请重试');
		});
		return;
	} else if (stage=='proposed') {
		if (!length(typed)) { feedback('请输入新密码'); return; }
		fresh=typed; stage='repeat';
	} else {
		if (typed!==fresh) {
			clear_input(); masked();
			feedback('两次输入不同，请重输或点上一步');
			return;
		}
		stage='review';
	}
	clear_input(); mask.text(''); paint();
}

function go_previous() {
	if (stage=='proposed') { wipe(); stage='current'; }
	else if (stage=='repeat' || stage=='review') { fresh=''; clear_input(); stage='proposed'; }
	else return;
	paint();
}

function commit() {
	if (stage=='done' || stage=='unchanged') { ctx.back(); return; }
	if (stage!='review') return;
	stage='saving'; paint();
	ctx.defer(() => {
		if (stage!='saving') return;
		let reply;
		try { reply=change_password(old,fresh); } catch (e) {}
		wipe();
		if (reply?.ok) { stage=reply.changed===false ? 'unchanged' : 'done'; paint(); return; }
		stage='current';
		paint(reply?.error || '保存失败，请重新输入');
	});
}

function build(parent,context) {
	ctx=context;
	header(parent,'登录密码');
	format=act(parent,ctx,150,4,52,33,'U+',toggle_format,'soft');
	previous=act(parent,ctx,208,4,72,33,'上一步',go_previous,'soft');
	form=box(parent,5,41,310,55,C.panel,5);
	heading=label(form,7,3,139,22,'',15,C.ink);
	mask=label(form,149,3,150,22,'',17,C.mint);
	notice=label(form,7,29,298,21,'',13,C.muted);
	pad=keyboard(parent,ctx,type_key,next_field,true);

	review=box(parent,0,42,320,194,C.bg,0);
	let card=box(review,10,11,300,100,C.panel,8);
	result_title=label(card,13,12,273,28,'',21,C.ink);
	result_info=label(card,13,57,274,26,'',13,C.muted);
	edit=act(review,ctx,10,132,139,47,'重新输入',go_previous,'soft');
	save=act(review,ctx,155,132,155,47,'保存',commit,'primary');
}

return {build,enter:() => {wipe(); stage='current'; paint();},leave:() => {
	wipe(); stage='closed'; mask.text(''); notice.text('');
}};
