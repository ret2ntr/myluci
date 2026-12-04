'use strict';
import { C, header, label, row, scroller } from '../lib/console.uc';
import { language, t } from '../lib/i18n.uc';

function build(parent,ctx) {
	header(parent,'语言 / Language');
	let area=scroller(parent,ctx,12,48,296,188);
	let status=label(area,8,120,280,38,'',15,C.gold), busy=false;
	function select(code) {
		return () => {
			if (busy) return;
			busy=true;
			if (code==language()) {ctx.back();return;}
			let result=ctx.set_language(code);
			if (!result.ok) {busy=false;status.text(result.error);}
		};
	}
	row(area,ctx,0,'简体中文','',select('zh'),{h:51,tag:language()=='zh'?t('当前'):'›'});
	row(area,ctx,57,'English','',select('en'),{h:51,tag:language()=='en'?t('当前'):'›'});
}
return {build};
