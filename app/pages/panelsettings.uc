'use strict';
import { C, header, scroller, row } from '../lib/console.uc';
import { read_settings } from '../lib/panel_settings.uc';
import { read_name } from '../lib/panel_name.uc';

let ctx, area;
function refresh() {
	let s = read_settings();
	area.clean();
	row(area,ctx,0,'设备登录密码','root · SSH 与网页管理',
		() => ctx.open('admin_password',{}),{h:43,tag:'修改'});
	row(area,ctx,46,'设备名称',read_name().name,
		() => ctx.open('panel_name',{}),{h:43,tag:'编辑'});
	row(area,ctx,92,'显示与休眠',sprintf('闲置 %d 分钟后%s',s.minutes,s.blank ? '熄屏' : '显示锁屏'),
		() => ctx.open('panel_display',{}),{h:43,tag:'调整'});
	row(area,ctx,138,'屏幕解锁 PIN',s.has_pin ? '已启用 6 位数字密码' : '使用 6 位数字解锁小屏',
		() => ctx.open('panel_passcode',{remove:false}),{h:43,tag:s.has_pin ? '修改' : '设置'});
	if (s.has_pin)
		row(area,ctx,184,'移除屏幕 PIN','需要验证当前 PIN',
			() => ctx.open('panel_passcode',{remove:true}),{h:43,tone:C.gold});
}

function build(parent,context) {
	ctx = context;
	header(parent,'设备设置');
	area = scroller(parent,ctx,12,48,296,188);
}
return {build,enter:refresh};
