'use strict';
import { t } from '../lib/i18n.uc';
import { header, scroller } from '../lib/console.uc';
import { net_list } from '../lib/wifi_view.uc';
let refresh;
function build(parent,ctx) {
	header(parent,t('热点二维码'));
	refresh=net_list(ctx,scroller(parent,ctx,12,46,296,188),true);
}
return {needs:['wireless'],build,enter:() => refresh(),update:() => refresh()};
