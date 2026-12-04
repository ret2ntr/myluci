'use strict';
import * as uci from 'uci';
import * as ubus from 'ubus';
import { t } from './i18n.uc';
const config = 'glinet_panel', section = '@panel[0]';

export function read_settings(c) {
	c ??= uci.cursor();
	let pin = c.get(config,section,'pin') ?? '';
	return {
		minutes:int(c.get(config,section,'auto_lock') ?? 5),
		blank:c.get(config,section,'idle_mode') == 'blank',
		has_pin:!!match(pin,/^[0-9]{6}$/)
	};
};

export function current_pin(c) {
	let s = c.get(config,section,'pin') ?? '';
	return match(s,/^[0-9]{6}$/) ? s : '';
};

export function store_display(c, minutes, blank, level) {
	if (minutes < 1 || minutes > 30 || (level != null && (level < 10 || level > 100))) return false;
	return c.set(config,section,'auto_lock','' + minutes)
		&& c.set(config,section,'idle_mode',blank ? 'blank' : 'on')
		&& (level == null || c.set(config,section,'brightness','' + level))
		&& c.commit(config);
};

export function store_pin(c, oldpin, newpin) {
	if (current_pin(c) != oldpin || (newpin != '' && !match(newpin,/^[0-9]{6}$/))) return false;
	let ok = newpin != '' ? c.set(config,section,'pin',newpin) : c.delete(config,section,'pin');
	return ok && c.commit(config);
};

// rpcd owns the init script, so it can finish restarting the panel after this process exits.
let restarting;
export function restart_panel(label) {
	label.text(t('已保存，正在重启小屏…'));
	try {
		restarting = ubus.defer({object:'rc',method:'init',
			data:{name:'glinet-panel-ui',action:'restart'},cb:(code,result) => {
				if (code || result?.result) label.text(t('已保存，请在 LuCI 重启小屏'));
			}});
		if (!restarting) label.text(t('已保存，请在 LuCI 重启小屏'));
	} catch (e) { label.text(t('已保存，请在 LuCI 重启小屏')); }
};
