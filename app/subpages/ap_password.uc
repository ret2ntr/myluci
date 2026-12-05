'use strict';
import * as lv from 'lv';
import { C, act, box, header, label, scroller, text_width } from '../lib/console.uc';
import { t } from '../lib/i18n.uc';

let ctx,body,visibility,shown=false;

function draw(reveal) {
	body.clean();
	shown=reveal;
	visibility.label.text(t(shown?'隐藏密码':'显示密码'));
	let y=0;
	function card(title,value) {
		let h=text_width(value,15)>272 ? 132 : 56;
		let tile=box(body,0,y,296,h,C.panel,8);
		label(tile,12,5,272,21,title,15,C.muted);
		let field=label(tile,12,28,272,h-30,value,15,C.ink);
		field.long_mode(lv.LABEL_LONG_WRAP);
		y+=h+6;
	}
	if (ctx.params.stored)
		card(t('当前密码'),shown?(ctx.params.read() ?? t('配置已变化，请返回重开热点')):'••••••••');
	if (ctx.params.has_draft)
		card(t('新密码待保存'),shown?ctx.params.draft():'••••••••');
}

function build(parent,context) {
	ctx=context;
	if (type(ctx.params.edit)!='function' || type(ctx.params.read)!='function' ||
	    type(ctx.params.draft)!='function') die('Select a hotspot first');
	header(parent,t('连接密码'));
	body=scroller(parent,ctx,12,47,296,140);
	visibility=act(parent,ctx,12,193,144,40,t('隐藏密码'),() => draw(!shown),'soft');
	act(parent,ctx,164,193,144,40,t('修改'),() => ctx.back(ctx.params.edit),'primary');
}

return {build,enter:() => draw(true),leave:() => {shown=false;body.clean();}};
