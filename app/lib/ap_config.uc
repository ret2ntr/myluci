'use strict';
import * as uci from 'uci';
import * as fs from 'fs';
import * as nl from 'nl80211';
import * as ubus from 'ubus';

const pkg = 'wireless';
const encodings = ['psk2', 'sae-mixed', 'sae', 'owe', 'none'];
const bool_options = ['enabled','hidden','isolate','allow_open'];

function flag(v) { return v in ['1','on','yes','true','enabled']; }
function error(msg) { return {ok:false,error:msg}; }
function revision() {
	let s = fs.stat('/etc/config/wireless');
	return s ? sprintf('%s-%s-%s',s.inode,s.mtime,s.size) : null;
}
function is_mlo(s) {
	return s['.name'] == 'panel_mlo_ap' || flag(s.mlo) || s.mld != null ||
		s.mld_addr != null || (type(s.device) == 'array' && length(s.device) > 1);
}
function text_valid(s,min,max) {
	if (type(s) != 'string' || length(s) < min || length(s) > max) return false;
	for (let i = 0; i < length(s); i++)
		if (ord(s,i) < 32 || ord(s,i) == 127) return false;
	return true;
}
export function wifi_key_valid(key,hex_psk) {
	return text_valid(key,8,63) || (!!hex_psk && type(key)=='string' && !!match(key,/^[0-9a-fA-F]{64}$/));
};

function model(s,c,rev) {
	if (!s || s['.type'] != 'wifi-iface' || s.mode != 'ap' || is_mlo(s)) return null;
	let radio = type(s.device) == 'array' ? s.device[0] : s.device;
	let r = radio ? c.get_all(pkg,radio) : null;
	if (!r || r['.type'] != 'wifi-device') return null;
	return {id:s['.name'],ssid:s.ssid ?? '',radio,band:r.band,enabled:!flag(s.disabled),
		radio_enabled:!flag(r.disabled),hidden:flag(s.hidden) || flag(s.ignore_broadcast_ssid),
		isolate:flag(s.isolate) || flag(s.ap_isolate),encryption:s.encryption ?? 'none',
		has_key:wifi_key_valid(s.key,s.encryption=='psk2'),has_passphrase:wifi_key_valid(s.key,false),
		channel:r.channel ?? 'auto',htmode:r.htmode ?? '',
		mlo:false,revision:rev};
}

export function list_aps(cursor) {
	let c = cursor ?? uci.cursor(), aps = [], rev = cursor ? null : revision();
	c.foreach(pkg,'wifi-iface',s => {
		let ap = model(s,c,rev);
		if (ap) push(aps,ap);
	});
	return aps;
};
export function get_ap(id,cursor) {
	let c = cursor ?? uci.cursor();
	return model(c.get_all(pkg,id),c,cursor ? null : revision());
};

// A station may have pending changes while Travelmate is connecting.
export function wireless_sections_pending(c,sections) {
	let changes = c.changes(pkg);
	if (!changes) return true;
	for (let edit in changes[pkg] ?? []) {
		if (edit[1] in sections) return true;
		if (edit[0]=='rename' && length(edit)==3 && edit[2] in sections) return true;
	}
	return false;
};

// Read the selected AP's secret only when its password page requests it.
export function read_ap_key(expected,cursor) {
	if (!expected?.id) return null;
	let c = cursor ?? uci.cursor(), section = c.get_all(pkg,expected.id);
	let ap = model(section,c,cursor ? null : revision());
	if (!ap || !ap.has_key || !(ap.encryption in ['psk2','sae-mixed','sae']) ||
	    ap.radio !== expected.radio || ap.ssid !== expected.ssid ||
	    ap.encryption !== expected.encryption || ap.revision !== expected.revision ||
	    wireless_sections_pending(c,[ap.id,ap.radio])) return null;
	return section.key;
};

function live_radio(radio) {
	let phyname = ubus.call({object:'iwinfo',method:'phyname',data:{section:radio}})?.phyname;
	let info = ubus.call({object:'iwinfo',method:'info',data:{device:radio}});
	if (!phyname || !length(info?.htmodes)) return null;
	let phys = nl.request(nl.const.NL80211_CMD_GET_WIPHY,nl.const.NLM_F_DUMP,
		{split_wiphy_dump:true});
	for (let p in phys)
		if (p.wiphy_name == phyname) return {bands:p.wiphy_bands,htmodes:info.htmodes};
	return null;
}

function chan(mhz,band) {
	if (band == '2g' && mhz == 2484) return 14;
	if (band == '2g' && mhz >= 2412 && mhz <= 2472) return (mhz - 2407) / 5;
	if (band == '5g' && mhz >= 5005 && mhz < 5925) return (mhz - 5000) / 5;
	if (band == '6g' && mhz == 5935) return 2;
	if (band == '6g' && mhz >= 5955 && mhz <= 7115) return (mhz - 5950) / 5;
	return 0;
}

function fits(freqs,band,num,family,width) {
	let primary = freqs[num];
	if (!primary) return false;
	function usable(f) {
		return !!f && !f.disabled && !f.no_ir && !f.no_20mhz &&
			!((family == 'HE' || family == 'EHT') && f.no_he) &&
			!(family == 'EHT' && f.no_eht) && !(width >= 80 && f.no_80mhz) &&
			!(width >= 160 && f.no_160mhz) && !(width == 320 && f.no_320mhz);
	}
	if (!usable(primary)) return false;
	if (width == 20) return true;
	if (band == '2g')
		return width == 40 && num < 14 &&
			((!primary.no_ht40_plus && num + 4 < 14 && usable(freqs[num+4])) ||
			 (!primary.no_ht40_minus && num - 4 > 0 && usable(freqs[num-4])));
	if (band == '6g' && num == 2) return false;
	let base = band == '6g' ? 1 : (num >= 149 ? 149 : (num >= 100 ? 100 : 36));
	if (num < base || (num-base) % 4) return false;
	let n = width / 20, slot = (num-base) / 4;
	if ((slot % 2 == 0 && primary.no_ht40_plus) || (slot % 2 == 1 && primary.no_ht40_minus))
		return false;
	let step = width == 320 ? n / 2 : n;
	for (let start = slot - (slot % step); start >= 0 && start > slot-n; start -= step) {
		let valid = true;
		for (let i = 0; i < n; i++)
			if (!usable(freqs[base + 4*(start+i)])) { valid = false; break; }
		if (valid) return true;
	}
	return false;
}

// Each channel is valid at the chosen width. Each width is valid on the chosen channel.
export function channel_options(radio,band,channel,htmode,facts) {
	let result = {channels:[],htmodes:[]};
	facts ??= live_radio(radio);
	let current = match(htmode ?? '',/^(HT|VHT|HE|EHT)(20|40|80|160|320)$/);
	if (!facts || !current) {
		result.error = 'Radio capabilities unavailable';
		return result;
	}
	let freqs = {}, family = current[1], order = [];
	for (let b in facts.bands) {
		if (!b) continue;
		if (family == 'HT' && !b.ht_capa) continue;
		if (family == 'VHT' && !b.vht_capa) continue;
		if (family == 'HE' || family == 'EHT') {
			let found = false;
			for (let cap in b.iftype_data)
				if (cap.iftypes?.ap && length(family == 'HE' ? cap.he_cap_phy : cap.eht_cap_phy)) found = true;
			if (!found) continue;
		}
		for (let f in b.freqs) {
			let num = chan(f.freq,band);
			if (num) { freqs[num] = f; push(order,num); }
		}
	}
	for (let mode in facts.htmodes) {
		let m = match(mode,/^(HT|VHT|HE|EHT)(20|40|80|160|320)$/);
		if (!m || m[1] != family) continue;
		let width = int(m[2]), any = false;
		if (width == 320 && band != '6g') continue;
		for (let num in order) {
			if (!fits(freqs,band,num,family,width)) continue;
			if (mode == htmode) push(result.channels,'' + num);
			if (channel == 'auto' || int(channel) == num) any = true;
		}
		if (any) push(result.htmodes,mode);
	}
	if (length(result.channels)) unshift(result.channels,'auto');
	else if (length(order) && !length(filter(order,n => !freqs[n].disabled)))
		result.error = 'All channels disabled by the radio';
	else if (length(order) && !length(filter(order,n => !freqs[n].disabled && !freqs[n].no_ir)))
		result.error = 'Radio cannot initiate a hotspot on this band';
	else result.error = 'No usable channel at this width';
	return result;
};

export function radio_options(id,cursor,draft,facts) {
	let ap = get_ap(id,cursor);
	if (!ap) return {channels:[],htmodes:[],error:'Hotspot unavailable'};
	return channel_options(ap.radio,ap.band,draft?.channel ?? ap.channel,
		draft?.htmode ?? ap.htmode,facts);
};

function apply_ap(c,id,patch,expected,live,facts) {
	let rev = live ? revision() : null;
	if (length(c.changes(pkg)?.[pkg] ?? [])) return error('Apply pending wireless edits first');
	let section = c.get_all(pkg,id), ap = model(section,c,rev);
	if (!ap) return error('Hotspot unavailable');
	if (expected != null)
		for (let k,v in expected)
			if (exists(ap,k) && ap[k] !== v) return error('Settings changed. Reopen hotspot');
	if (type(patch) != 'object') return error('Invalid settings');
	for (let k,v in patch) {
		if (k in bool_options) {
			if (type(v) != 'bool') return error('Invalid switch value');
		}
		else if (!(k in ['ssid','encryption','key','channel','htmode']) || type(v) != 'string')
			return error('Invalid hotspot option');
	}
	let options = {}, radio_opts = {}, enabled = patch.enabled ?? ap.enabled;
	let starting = enabled && !ap.enabled, enc = patch.encryption ?? ap.encryption;
	let new_auth = enc != ap.encryption, changed_radio =
		(patch.channel != null && patch.channel != ap.channel) ||
		(patch.htmode != null && patch.htmode != ap.htmode);
	if (patch.ssid != null || starting) {
		let ssid = patch.ssid ?? ap.ssid;
		if (!text_valid(ssid,1,32)) return error('SSID must be 1 to 32 bytes');
		if (ssid != ap.ssid) options.ssid = ssid;
	}
	if (new_auth && !(enc in encodings)) return error('Unsupported encryption');
	if (ap.band == '6g' && (new_auth || starting) && !(enc in ['sae','owe','wpa3','wpa3-192']))
		return error('6 GHz requires WPA3 or OWE');
	if ((starting || (enabled && new_auth)) && enc in ['owe','none'] && !patch.allow_open)
		return error('Confirm passwordless hotspot');
	if (patch.key != null || new_auth || starting) {
		if (enc in ['psk2','sae','sae-mixed']) {
			let key = patch.key ?? section.key;
			if (!wifi_key_valid(key,enc=='psk2')) return error('Use an 8 to 63 byte password');
			if (patch.key != null) options.key = key;
		}
		else if (patch.key != null) return error('Select personal encryption first');
		else if (new_auth) options.key = null;
	}
	if (new_auth) {
		options.encryption = enc;
		options.ieee80211w = null;
	}
	if (patch.enabled != null && enabled != ap.enabled) options.disabled = enabled ? '0' : '1';
	for (let opt,alias in {hidden:'ignore_broadcast_ssid',isolate:'ap_isolate'}) {
		if (patch[opt] == null || patch[opt] == ap[opt]) continue;
		options[opt] = patch[opt] ? '1' : '0';
		if (section[alias] != null) options[alias] = options[opt];
	}
	if (starting && !ap.radio_enabled) return error('Enable this radio in LuCI first');
	if (changed_radio) {
		let shared_mlo = false;
		c.foreach(pkg,'wifi-iface',s => {
			if (is_mlo(s) && !flag(s.disabled) && ap.radio in
				(type(s.device) == 'array' ? s.device : [s.device])) shared_mlo = true;
		});
		if (shared_mlo) return error('Disable MLO before editing its radio');
	}
	if (changed_radio || starting) {
		let channel = patch.channel ?? ap.channel, htmode = patch.htmode ?? ap.htmode;
		if (changed_radio && replace(htmode,/[0-9]+$/,'') != replace(ap.htmode,/[0-9]+$/,''))
			return error('Choose a bandwidth for this radio');
		let choices = channel_options(ap.radio,ap.band,channel,htmode,facts);
		if (!(channel in choices.channels) || !(htmode in choices.htmodes))
			return error(choices.error ?? 'Channel and bandwidth unavailable');
		if (channel != ap.channel) radio_opts.channel = channel;
		if (htmode != ap.htmode) radio_opts.htmode = htmode;
	}
	let changed = false;
	for (let dest,opts in {[id]:options,[ap.radio]:radio_opts}) {
		for (let k,v in opts) {
			if (c.get(pkg,dest,k) === v) continue;
			let ok = v == null ? c.delete(pkg,dest,k) : c.set(pkg,dest,k,v);
			if (!ok) { c.unload(pkg); return error('Could not stage hotspot settings'); }
			changed = true;
		}
	}
	if (!changed) return {ok:true,changed:false};
	if (live && revision() != rev) { c.unload(pkg); return error('Settings changed. Reopen hotspot'); }
	if (!c.commit(pkg)) { c.revert(pkg); return error('Cannot save hotspot'); }
	c.unload(pkg);
	if (live) {
		let conn = ubus.connect();
		if (!conn) return {ok:true,changed:true,warning:'Saved. Reload Wi-Fi in LuCI'};
		conn.call('network','reload',{});
		if (conn.error(true)) return {ok:true,changed:true,warning:'Saved. Reload Wi-Fi in LuCI'};
	}
	return {ok:true,changed:true};
}

export function save_ap(id,patch,expected,cursor,facts) {
	if (cursor) return apply_ap(cursor,id,patch,expected,false,facts);
	let lock = fs.open('/var/lock/panel-ap-settings.lock','a',0600);
	if (!lock || !lock.lock('nx')) return error('Wireless settings are busy');
	return apply_ap(uci.cursor(),id,patch,expected,true,facts);
};
