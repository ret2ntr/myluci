'use strict';
import { C, header, scroller, row } from '../lib/console.uc';
import { t, language } from '../lib/i18n.uc';
import { read_settings } from '../lib/panel_settings.uc';
import { read_name } from '../lib/panel_name.uc';

let ctx, area, available;
function refresh() {
	let s = read_settings();
	area.clean();
	let y=0;
	function item(title,detail,tap,opts) {
		row(area,ctx,y,title,detail,tap,{h:43,...(opts ?? {})});
		y+=46;
	}
	item('语言 / Language',language()=='en'?'English':'简体中文',() => ctx.open('panel_language',{}));
	item(t('设备名称'),read_name().name,() => ctx.open('panel_name',{}),{tag:t('编辑')});
	item(t('存储'),t('本地硬盘、共享与网络挂载'),() => ctx.open('storage',{}));
	item(t('设备登录密码'),t('root · SSH 与网页管理'),() => ctx.open('admin_password',{}),{tag:t('修改')});
	if ('brightness' in available)
		item(t('屏幕亮度'),sprintf('%d%%',ctx.brightness.get()),() => ctx.go_root('brightness'));
	item(t('brightness' in available?'休眠设置':'显示与休眠'),
		t(s.blank?'闲置 %d 分钟后熄屏':'闲置 %d 分钟后显示锁屏',s.minutes),
		() => ctx.open('panel_display',{}),{tag:t('调整')});
	item(t('屏幕解锁 PIN'),t(s.has_pin?'已启用 6 位数字密码':'使用 6 位数字解锁小屏'),
		() => ctx.open('panel_passcode',{remove:false}),{tag:t(s.has_pin?'修改':'设置')});
	if (s.has_pin)
		item(t('移除屏幕 PIN'),t('需要验证当前 PIN'),() => ctx.open('panel_passcode',{remove:true}),{tone:C.gold});
	if ('reboot' in available)
		item(t('重启设备'),t('重启前确认'),() => ctx.go_root('reboot'),{tone:C.gold});
}

function build(parent,context) {
	ctx = context;
	available=map(ctx.root_entries,e=>e.name);
	header(parent,t('设备设置'));
	area = scroller(parent,ctx,12,48,296,188);
}
return {build,enter:refresh};
