'use strict';
import { t, language } from '../lib/i18n.uc';
import { EN_REGIONS } from '../lib/i18n_wifi.uc';
import * as lv from 'lv';
import { C, act, box, header, label, row, scroller, set_text } from '../lib/console.uc';
import { band_title } from '../lib/ap_form.uc';
import { country_state, save_country } from '../lib/wireless_country.uc';

// Short Chinese region names from ICU 78.3 (Unicode License v3, see
// ../lib/pinyin/UNICODE-LICENSE). AN is the retired Netherlands Antilles.
const names={
	'00':'世界规则',
	AD:'安道尔',AE:'阿拉伯联合酋长国',AF:'阿富汗',AG:'安提瓜和巴布达',AI:'安圭拉',AL:'阿尔巴尼亚',
	AM:'亚美尼亚',AN:'荷属安的列斯群岛',AO:'安哥拉',AQ:'南极洲',AR:'阿根廷',AS:'美属萨摩亚',
	AT:'奥地利',AU:'澳大利亚',AW:'阿鲁巴',AX:'奥兰群岛',AZ:'阿塞拜疆',BA:'波斯尼亚和黑塞哥维那',
	BB:'巴巴多斯',BD:'孟加拉国',BE:'比利时',BF:'布基纳法索',BG:'保加利亚',BH:'巴林',
	BI:'布隆迪',BJ:'贝宁',BL:'圣巴泰勒米',BM:'百慕大',BN:'文莱',BO:'玻利维亚',
	BQ:'荷属加勒比区',BR:'巴西',BS:'巴哈马',BT:'不丹',BV:'布韦岛',BW:'博茨瓦纳',
	BY:'白俄罗斯',BZ:'伯利兹',CA:'加拿大',CC:'科科斯（基林）群岛',CD:'刚果（金）',CF:'中非共和国',
	CG:'刚果（布）',CH:'瑞士',CI:'科特迪瓦',CK:'库克群岛',CL:'智利',CM:'喀麦隆',
	CN:'中国',CO:'哥伦比亚',CR:'哥斯达黎加',CU:'古巴',CV:'佛得角',CW:'库拉索',
	CX:'圣诞岛',CY:'塞浦路斯',CZ:'捷克',DE:'德国',DJ:'吉布提',DK:'丹麦',
	DM:'多米尼克',DO:'多米尼加共和国',DZ:'阿尔及利亚',EC:'厄瓜多尔',EE:'爱沙尼亚',EG:'埃及',
	EH:'西撒哈拉',ER:'厄立特里亚',ES:'西班牙',ET:'埃塞俄比亚',FI:'芬兰',FJ:'斐济',
	FK:'福克兰群岛',FM:'密克罗尼西亚',FO:'法罗群岛',FR:'法国',GA:'加蓬',GB:'英国',
	GD:'格林纳达',GE:'格鲁吉亚',GF:'法属圭亚那',GG:'根西岛',GH:'加纳',GI:'直布罗陀',
	GL:'格陵兰',GM:'冈比亚',GN:'几内亚',GP:'瓜德罗普',GQ:'赤道几内亚',GR:'希腊',
	GS:'南乔治亚和南桑威奇群岛',GT:'危地马拉',GU:'关岛',GW:'几内亚比绍',GY:'圭亚那',HK:'香港',
	HM:'赫德岛和麦克唐纳群岛',HN:'洪都拉斯',HR:'克罗地亚',HT:'海地',HU:'匈牙利',ID:'印度尼西亚',
	IE:'爱尔兰',IL:'以色列',IM:'马恩岛',IN:'印度',IO:'英属印度洋领地',IQ:'伊拉克',
	IR:'伊朗',IS:'冰岛',IT:'意大利',JE:'泽西岛',JM:'牙买加',JO:'约旦',
	JP:'日本',KE:'肯尼亚',KG:'吉尔吉斯斯坦',KH:'柬埔寨',KI:'基里巴斯',KM:'科摩罗',
	KN:'圣基茨和尼维斯',KP:'朝鲜',KR:'韩国',KW:'科威特',KY:'开曼群岛',KZ:'哈萨克斯坦',
	LA:'老挝',LB:'黎巴嫩',LC:'圣卢西亚',LI:'列支敦士登',LK:'斯里兰卡',LR:'利比里亚',
	LS:'莱索托',LT:'立陶宛',LU:'卢森堡',LV:'拉脱维亚',LY:'利比亚',MA:'摩洛哥',
	MC:'摩纳哥',MD:'摩尔多瓦',ME:'黑山',MF:'法属圣马丁',MG:'马达加斯加',MH:'马绍尔群岛',
	MK:'北马其顿',ML:'马里',MM:'缅甸',MN:'蒙古',MO:'澳门',MP:'北马里亚纳群岛',
	MQ:'马提尼克',MR:'毛里塔尼亚',MS:'蒙特塞拉特',MT:'马耳他',MU:'毛里求斯',MV:'马尔代夫',
	MW:'马拉维',MX:'墨西哥',MY:'马来西亚',MZ:'莫桑比克',NA:'纳米比亚',NC:'新喀里多尼亚',
	NE:'尼日尔',NF:'诺福克岛',NG:'尼日利亚',NI:'尼加拉瓜',NL:'荷兰',NO:'挪威',
	NP:'尼泊尔',NR:'瑙鲁',NU:'纽埃',NZ:'新西兰',OM:'阿曼',PA:'巴拿马',
	PE:'秘鲁',PF:'法属波利尼西亚',PG:'巴布亚新几内亚',PH:'菲律宾',PK:'巴基斯坦',PL:'波兰',
	PM:'圣皮埃尔和密克隆群岛',PN:'皮特凯恩群岛',PR:'波多黎各',PS:'巴勒斯坦',PT:'葡萄牙',PW:'帕劳',
	PY:'巴拉圭',QA:'卡塔尔',RE:'留尼汪',RO:'罗马尼亚',RS:'塞尔维亚',RU:'俄罗斯',
	RW:'卢旺达',SA:'沙特阿拉伯',SB:'所罗门群岛',SC:'塞舌尔',SD:'苏丹',SE:'瑞典',
	SG:'新加坡',SH:'圣赫勒拿',SI:'斯洛文尼亚',SJ:'斯瓦尔巴和扬马延',SK:'斯洛伐克',SL:'塞拉利昂',
	SM:'圣马力诺',SN:'塞内加尔',SO:'索马里',SR:'苏里南',SS:'南苏丹',ST:'圣多美和普林西比',
	SV:'萨尔瓦多',SX:'荷属圣马丁',SY:'叙利亚',SZ:'斯威士兰',TC:'特克斯和凯科斯群岛',TD:'乍得',
	TF:'法属南部领地',TG:'多哥',TH:'泰国',TJ:'塔吉克斯坦',TK:'托克劳',TL:'东帝汶',
	TM:'土库曼斯坦',TN:'突尼斯',TO:'汤加',TR:'土耳其',TT:'特立尼达和多巴哥',TV:'图瓦卢',
	TW:'台湾',TZ:'坦桑尼亚',UA:'乌克兰',UG:'乌干达',UM:'美国本土外小岛屿',US:'美国',
	UY:'乌拉圭',UZ:'乌兹别克斯坦',VA:'梵蒂冈',VC:'圣文森特和格林纳丁斯',VE:'委内瑞拉',VG:'英属维尔京群岛',
	VI:'美属维尔京群岛',VN:'越南',VU:'瓦努阿图',WF:'瓦利斯和富图纳',WS:'萨摩亚',YE:'也门',
	YT:'马约特',ZA:'南非',ZM:'赞比亚',ZW:'津巴布韦'
};

let ctx,body,title,nav,original,stage,letter,selected,message,busy,active;
let render;

function region_name(code) { return language()=='en' ? EN_REGIONS[code] : names[code]; }
function region(code,empty) {
	if (!code) return empty;
	let name=region_name(code);
	return name?code+' · '+name:code;
}
function read() {
	try { original=country_state(); } catch(e) { original=null; }
	original ??= {error:'无法读取无线地区'};
}
function go(next) {
	if (!active || busy) return;
	stage=next;
	ctx.defer(render);
}
function pick(code) {
	return () => {
		if (!(code in original.codes)) return;
		selected=code;
		go('confirm');
	};
}
function note(parent,y,text) {
	let msg=label(parent,8,y,280,43,text,15,C.gold);
	msg.long_mode(lv.LABEL_LONG_WRAP);
}

function overview() {
	let list=scroller(body,ctx,12,0,296,143),y=0;
	let status=message || (original.error ? t(original.error) : '');
	if (status) {note(list,y,status);y+=46;}
	let cfg=original.mixed?t('各无线设备设置不同'):region(original.configured,t('未指定'));
	let effective=original.effective_mixed?t('各无线设备规则不同'):region(original.effective,t('驱动未报告'));
	row(list,ctx,y,t('已配置地区'),cfg,null,{h:44});
	row(list,ctx,y+48,t('当前生效地区'),effective,null,{h:44});
	y+=96;
	if (original.mixed || original.effective_mixed) {
		for (let radio in original.radios) {
			let name=radio.id+(radio.band?' · '+band_title(radio.band):'');
			row(list,ctx,y,name,t('配置 %s · 生效 %s',radio.country || t('未指定'),radio.effective || t('未报告')),null,{h:44});
			y+=48;
		}
	}
	for (let domain in original.domains) {
		let scope=domain.scope=='global'?t('全局规则'):domain.scope;
		row(list,ctx,y,scope,region(domain.country,t('未报告')),null,{h:44});
		y+=48;
	}
	if (length(original.radios) && length(original.codes))
		act(body,ctx,12,150,296,41,t('选择国家或地区'),() => go('index'),'primary');
	else label(body,16,161,286,23,t('暂无可设置的地区'),15,C.muted);
}
function start_letter(prefix) {
	return () => {letter=prefix;go('list');};
}
function alphabet() {
	label(body,13,1,295,23,t('选择设备实际所在的国家或地区'),15,C.ink);
	let shortcuts=filter(['CN','DE','US'],code => code in original.codes);
	for (let i=0;i<length(shortcuts);i++) {
		let code=shortcuts[i];
		act(body,ctx,12+i*100,29,96,37,language()=='en'?region_name(code):region(code),pick(code),'soft');
	}
	let initials=[];
	for (let code in original.codes) {
		let initial=code=='00'?'00':substr(code,0,1);
		if (!(initial in initials)) push(initials,initial);
	}
	sort(initials);
	for (let i=0;i<length(initials);i++) {
		let initial=initials[i];
		act(body,ctx,12+(i%7)*43,74+int(i/7)*31,39,29,initial,
			initial=='00'?pick('00'):start_letter(initial),'soft');
	}
}
function country_list() {
	let list=scroller(body,ctx,12,0,296,193),y=0;
	for (let code in original.codes) {
		if (substr(code,0,1)!=letter) continue;
		let name=region_name(code) || code;
		let wrap=language()=='en' && length(name)>22;
		let height=wrap?56:39;
		row(list,ctx,y,name,'',pick(code),{h:height,tag:code,wrap_title:wrap});
		y+=height+4;
	}
}
function commit() {
	if (stage!='confirm' || !active || busy || !(selected in original.codes)) return;
	busy=true;
	ctx.defer(() => {
		if (!active) return;
		let reply;
		try { reply=save_country(selected,original); } catch(e) {}
		message=reply?.ok ? (reply.warning ? t(reply.warning) : (reply.reloaded?t('已请求无线重载，可刷新查看生效地区'):t('地区设置未改变')))
			: t(reply?.error || '地区设置保存失败');
		if (reply?.state) original=reply.state; else read();
		busy=false;selected=null;stage='overview';
		render();
	});
}
function confirmation() {
	let configured=!original.mixed && original.configured==selected;
	let card=box(body,12,2,296,59,C.panel,8);
	label(card,12,3,271,21,configured?t('已配置地区'):t('新地区'),15,C.muted);
	label(card,12,25,271,30,region(selected),21,C.ink).long_mode(lv.LABEL_LONG_SCROLL);
	if (configured && !original.effective_mixed && original.effective==selected) {
		label(body,17,78,287,27,t('此地区设置已生效'),17,C.ink);
		act(body,ctx,12,150,296,41,t('返回概览'),() => go('overview'),'soft');
		return;
	}
	label(body,16,72,288,25,configured?t('将重新加载此地区的无线规则。'):t('将应用到全部无线设备并重载 Wi-Fi。'),15,C.ink);
	label(body,16,100,288,25,t('正在使用的热点或中继可能短暂断开。'),15,C.gold);
	act(body,ctx,12,150,96,41,t('取消'),() => go('overview'),'soft');
	act(body,ctx,115,150,193,41,t('确认并重载'),commit,'primary');
}
function header_action() {
	if (busy) return;
	if (stage=='overview') {message='';read();ctx.defer(render);}
	else go(stage=='index'?'overview':'index');
}
render=function() {
	if (!active) return;
	body.clean();
	set_text(title,({overview:t('无线地区'),index:t('选择地区'),list:t('%s · 选择地区',letter),confirm:t('确认地区')})[stage],21);
	nav.label.text(({overview:t('刷新'),index:t('概览'),list:t('字母索引'),confirm:t('重新选择')})[stage]);
	if (stage=='overview') overview();
	else if (stage=='index') alphabet();
	else if (stage=='list') country_list();
	else confirmation();
};
function build(parent,context) {
	ctx=context;active=true;busy=false;stage='overview';message='';selected=null;
	read();
	title=header(parent,t('无线地区'));
	nav=act(parent,ctx,202,4,79,35,t('刷新'),header_action,'soft');
	body=box(parent,0,42,320,198,C.bg,0);
	render();
}
return {build,leave:() => {active=false;selected=null;}};
