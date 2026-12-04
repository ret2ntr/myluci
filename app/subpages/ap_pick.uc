'use strict';
import { t } from '../lib/i18n.uc';
import { C, header, label, row, scroller } from '../lib/console.uc';

function build(parent,ctx) {
	let p=ctx.params;
	header(parent,p.title);
	let body=scroller(parent,ctx,12,46,296,188), y=0, submitted=false;
	function select(v) {
		return () => {
			if (submitted) return;
			submitted=true;
			// A follow-up editor can only open after the originating page is active again.
			let after=p.accept?.(v);
			ctx.back(after);
		};
	}
	for (let opt in p.options) {
		let selected=opt.value===p.value;
		row(body,ctx,y,opt.label,opt.detail ?? '',select(opt.value),{
			h:43,tag:selected?t('当前'):'',tone:selected?C.mint:C.ink});
		y+=47;
	}
	if (!length(p.options)) label(body,10,16,270,27,t('暂无可用选项'),17,C.muted);
}
return {build};
