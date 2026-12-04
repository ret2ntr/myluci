'use strict';
import * as fs from 'fs';
import * as uci from 'uci';
import * as ubus from 'ubus';

const pkg = 'wireless';

// wireless-regdb's v20 country table follows an eight-byte big-endian header.
// Collection pointers are four-byte word offsets from the start of the file.
export function country_codes(data) {
	if (type(data) != 'string' || length(data) < 12 ||
	    substr(data,0,4) !== 'RGDB' || hexenc(substr(data,4,4)) !== '00000014')
		return [];

	let codes = [], seen = {}, first_collection = length(data);
	for (let i = 8; i + 4 <= first_collection; i += 4) {
		let code = substr(data,i,2);
		let offset = (ord(data,i+2)*256 + ord(data,i+3))*4;
		if (!offset)
			return hexenc(code) == '0000' ? sort(codes) : [];
		if (!match(code,/^(00|[A-Z]{2})$/) || seen[code] ||
		    offset < i+8 || offset+3 > length(data))
			return [];
		let header_len = ord(data,offset), nrules = ord(data,offset+1);
		if (header_len < 3 || offset + ((header_len+1) & ~1) + 2*nrules > length(data))
			return [];
		first_collection = min(first_collection,offset);
		seen[code] = true;
		push(codes,code);
	}
	return [];
};

export function effective_domains(text) {
	let domains = [], scope = 'global';
	for (let line in split(text ?? '','\n')) {
		line = trim(line);
		if (line == 'global') { scope = 'global'; continue; }
		let phy = match(line,/^(phy#[0-9]+)([[:space:]:]|$)/);
		if (phy) { scope = phy[1]; continue; }
		let country = match(line,/^country ([A-Z0-9]{2}):/);
		if (country) push(domains,{scope,country:country[1]});
	}
	return domains;
};

function read_reg() {
	let pipe = fs.popen('/usr/sbin/iw reg get 2>/dev/null','r');
	if (!pipe) return null;
	let out = pipe.read('all');
	return pipe.close() == 0 ? out : null;
}

function radio_phy(id) {
	return ubus.call({object:'iwinfo',method:'phyname',data:{section:id}})?.phyname;
}

function revision() {
	let st = fs.stat('/etc/config/wireless');
	return st ? sprintf('%s-%s-%s',st.inode,st.mtime,st.size) : null;
}

function effective_for(phy,domains) {
	let global_code = null, override = null;
	let idx = match(phy ?? '',/^phy([0-9]+)$/);
	for (let d in domains) {
		if (d.scope == 'global') global_code = d.country;
		else if (idx && d.scope == 'phy#'+idx[1]) override = d.country;
	}
	if (idx) return override ?? global_code;
	// An unmapped radio may use any of the reported per-PHY domains.
	for (let d in domains)
		if (d.country !== global_code) return null;
	return global_code;
}

export function country_state(cursor,ops) {
	let c = cursor ?? uci.cursor();
	let db = ops?.db ?? (()=>fs.readfile('/lib/firmware/regulatory.db'));
	let get_reg = ops?.reg ?? read_reg, get_phy = ops?.phy ?? radio_phy;
	let stamp = ops?.stamp ?? revision;
	let codes = country_codes(db()), domains = effective_domains(get_reg()), radios = [];
	let rev = stamp(), mixed = false, effective_mixed = false;
	let ok = c.foreach(pkg,'wifi-device',s => {
		if (s.type != 'mac80211') return;
		let id = s['.name'], phy = get_phy(id) ?? null;
		let country = s.country ?? null, effective = effective_for(phy,domains);
		if (length(radios)) {
			if (country !== radios[0].country) mixed = true;
			if (effective !== radios[0].effective) effective_mixed = true;
		}
		push(radios,{id,band:s.band ?? null,country,phy,effective});
	});
	let state = {codes,radios,domains,revision:rev,mixed,effective_mixed,
		configured:mixed ? null : radios[0]?.country,
		effective:effective_mixed ? null : radios[0]?.effective};
	if (!ok || !length(radios)) state.error = '找不到可配置的 mac80211 无线设备';
	else if (!length(codes)) state.error = '无法读取无线监管数据库';
	else if (rev == null) state.error = '无法读取无线配置文件';
	return state;
};

function same_config(expected,current) {
	if (expected?.revision == null || expected.revision !== current.revision ||
	    type(expected.radios) != 'array' || length(expected.radios) != length(current.radios))
		return false;
	for (let i = 0; i < length(current.radios); i++)
		for (let key in ['id','band','country'])
			if (expected.radios[i]?.[key] !== current.radios[i][key]) return false;
	return true;
}

function failure(msg) { return {ok:false,error:msg}; }

function reload_wireless() {
	// This is the OpenWrt /sbin/wifi reload operation. netifd diffs its configuration.
	let conn = ubus.connect();
	if (!conn) return false;
	conn.call('network','reload',{});
	return !conn.error(true);
}

function apply_country(c,ops,code,expected,live) {
	let pending = c.changes(pkg);
	if (pending == null) return failure('无法读取无线配置');
	if (length(pending[pkg])) return failure('无线配置有待应用的修改，请先处理');
	let state = country_state(c,ops);
	if (state.error) return failure(state.error);
	if (type(code) != 'string' || !(code in state.codes))
		return failure('监管数据库不支持此国家或地区代码');
	if (!same_config(expected,state)) return failure('无线配置已更改，请刷新后重试');

	let changed = state.mixed || state.configured !== code;
	if (!changed && state.effective === code)
		return {ok:true,changed:false,reloaded:false,state};

	if (changed) {
		for (let r in state.radios) {
			if (r.country === code) continue;
			if (!c.set(pkg,r.id,'country',code)) {
				c.unload(pkg);
				return failure('无法设置无线区域');
			}
		}
		let stamp = ops?.stamp ?? revision;
		// Check the live delta directory separately from our unsaved cursor edits.
		let external = live ? uci.cursor().changes(pkg) : {};
		if (stamp() !== state.revision || external == null || length(external[pkg])) {
			c.unload(pkg);
			return failure('无线配置已更改，请刷新后重试');
		}
		let saved = c.commit(pkg);
		c.unload(pkg);
		if (!saved) return failure('无法保存无线区域');
	}

	let reload = ops?.reload ?? (live ? reload_wireless : null);
	let reloaded = false;
	try { reloaded = reload && reload() === true; } catch (_) {}
	let result = {ok:true,changed,reloaded:!!reloaded};
	try { result.state = country_state(c,ops); } catch (_) {}
	if (!reloaded) result.warning = '配置已保存，无线重载失败';
	else if (result.state?.effective == null || result.state.effective !== code)
		result.warning = '已请求无线重载，内核区域尚未确认，请稍后刷新';
	return result;
}

export function save_country(code,expected,cursor,ops) {
	let guard = ops?.lock ? ops.lock() : null;
	if (!ops?.lock && !cursor) {
		guard = fs.open('/var/lock/panel-ap-settings.lock','a',0600);
		if (guard && !guard.lock('nx')) { guard.close(); guard = null; }
	}
	if (!guard) return failure('无线设置正忙，请稍后重试');
	let result;
	try { result = apply_country(cursor ?? uci.cursor(),ops,code,expected,!cursor); }
	catch (_) { result = failure('无法读取或保存无线区域'); }
	if (type(guard) == 'resource') guard.close();
	return result;
};
