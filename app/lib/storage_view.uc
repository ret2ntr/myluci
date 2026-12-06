'use strict';
import * as lv from 'lv';
import { C, act, header, label, row, scroller, text_width } from './console.uc';
import { t } from './i18n.uc';

export function size_text(bytes) {
	if (bytes == null || bytes < 0) return '—';
	let value=bytes+0.0, units=['B','KiB','MiB','GiB','TiB'], i=0;
	while (value>=1024 && i<length(units)-1) {value/=1024;i++;}
	return sprintf(i && value<10?'%.1f %s':'%.0f %s',value,units[i]);
};

export function space_text(s) {
	return t('可用 %s / 共 %s',size_text(s?.free),size_text(s?.total ?? s?.size));
};

// Storage pages share one scrollable list. Never translate disk labels, paths or addresses.
export function storage_list(parent,ctx,title,refresh) {
	let heading=header(parent,title);
	if (refresh) {
		heading.set({w:163});
		act(parent,ctx,211,4,68,33,t('刷新'),refresh,'soft');
	}
	let area=scroller(parent,ctx,12,46,296,190), y=0;
	return {
		clear:(from_top)=>{
			if (from_top) {
				area.delete();
				area=scroller(parent,ctx,12,46,296,190);
			} else area.clean();
			y=0;
		},
		section:name=>{
			label(area,4,y+3,288,22,name,15,C.mint);
			y+=26;
		},
		item:(name,info,action,tag,tone)=>{
			row(area,ctx,y,name,info,action,{h:45,full_detail:true,tag:tag,tone:tone});
			y+=49;
		},
		note:(text,tone)=>{
			if (!text) return;
			let lines=1;
			for (let line in split(text,'\n'))
				lines+=int(text_width(line,15)/270);
			lines=max(2,min(5,lines+length(split(text,'\n'))-1));
			let h=lines*21+4;
			let w=label(area,8,y,280,h,text,15,tone ?? C.muted);
			w.long_mode(lv.LABEL_LONG_WRAP); y+=h+4;
		}
	};
};
