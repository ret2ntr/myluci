'use strict';
import * as uci from 'uci';

export const DEFAULT_NAME = 'SLATE 7 PRO';
export const MAX_NAME_CHARS = 24;
const pkg='glinet_panel', section='@panel[0]', option='device_name';

export function name_length(s) {
	if (type(s)!='string') return -1;
	let count=0;
	for (let i=0;i<length(s);count++) {
		let b=ord(s,i++);
		if (b<128) {
			if (b<32 || b==127) return -1;
			continue;
		}
		if (b<0xc2 || b>0xf4) return -1;
		let bytes=b<0xe0 ? 2 : (b<0xf0 ? 3 : 4);
		let cp=b & (0x7f >> bytes);
		for (let n=1;n<bytes;n++) {
			if (i>=length(s)) return -1;
			let part=ord(s,i++);
			if ((part & 0xc0)!=0x80) return -1;
			cp=(cp << 6) | (part & 63);
		}
		if (cp<160 || (bytes==3 && cp<0x800) || (bytes==4 && cp<0x10000) ||
		    (cp>=0xd800 && cp<=0xdfff) || cp>0x10ffff) return -1;
	}
	return count;
};

function valid(value) {
	let n=name_length(value);
	return n>0 && n<=MAX_NAME_CHARS && length(trim(value))>0;
}

export function read_name(cursor) {
	let c=cursor ?? uci.cursor();
	let value=c.get(pkg,section,option);
	return valid(value) ? {name:value,custom:true} : {name:DEFAULT_NAME,custom:false};
};

export function save_name(value,expected,cursor) {
	if (value!==null && !valid(value)) return {ok:false,error:'请输入 1 至 24 个可显示字符'};
	let c=cursor ?? uci.cursor();
	if (!c.load(pkg) || c.get(pkg,section)!='panel')
		return {ok:false,error:'无法读取设备设置'};
	if (length(c.changes(pkg)?.[pkg] ?? []))
		return {ok:false,error:'请先应用待保存的设备设置'};
	let current=read_name(c);
	if (expected && (expected.name!==current.name || expected.custom!==current.custom))
		return {ok:false,error:'名称已变化，请返回重试'};
	let stored=c.get(pkg,section,option);
	if (value===DEFAULT_NAME) value=null;
	if (value===stored) return {ok:true};
	let ok=value===null ? c.delete(pkg,section,option) : c.set(pkg,section,option,value);
	if (!ok || !c.commit(pkg)) return {ok:false,error:'保存名称失败，请重试'};
	return {ok:true};
};
