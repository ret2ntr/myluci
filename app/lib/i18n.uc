'use strict';
import * as uci from 'uci';

const config = 'glinet_panel', section = '@panel[0]';

// lvgl.loader compiles each page with loadfile(). Its module variables are
// independent, but each page runs in the same VM and sees this shared state.
function shared() {
	return global.myluci_panel_i18n ??= {language:'zh',english:{}};
}

export function init_language(code,system,wifi) {
	let state = shared();
	if (system && wifi) state.english = {...system,...wifi};
	state.language = code === 'en' ? 'en' : 'zh';
};

export function language() { return shared().language; };

// Only call with a UI caption or a known message. Arguments can contain raw
// user data such as an SSID, which must never be used as translation keys.
export function t(key,...args) {
	let state = shared();
	let pattern = state.language == 'en' ? (state.english[key] ?? key) : key;
	return length(args) ? sprintf(pattern,...args) : pattern;
};

export function save_language(code,cursor) {
	if (!(code === 'en' || code === 'zh')) return {ok:false,error:t('不支持此语言')};
	let c = cursor ?? uci.cursor();
	if (c.get(config,section) != 'panel')
		return {ok:false,error:t('无法读取设备设置')};
	let pending = c.changes(config);
	if (pending == null) return {ok:false,error:t('无法读取设备设置')};
	if (length(pending[config]))
		return {ok:false,error:t('请先应用待保存的设备设置')};
	let stored = c.get(config,section,'language');
	if (stored !== code && !(stored == null && code == 'zh')) {
		if (!c.set(config,section,'language',code) || !c.commit(config)) {
			c.unload(config);
			return {ok:false,error:t('保存语言失败，请重试')};
		}
		c.unload(config);
	}
	init_language(code);
	return {ok:true};
};
