'use strict';
import * as fs from 'fs';
import * as ubus from 'ubus';
import * as uci from 'uci';
import { sha256 } from 'digest';
import { channel_options, wifi_key_valid, wireless_sections_pending } from './ap_config.uc';

const pkg = 'wireless';
const section = 'panel_mlo_ap';
const band_ids = {'2g': 2, '5g': 5, '6g': 6};
const band_names = {'2g': '2.4 GHz', '5g': '5 GHz', '6g': '6 GHz'};

function flag(value) {
	return value in ['1', 'true', 'on', 'yes'];
}

function lookup_radio(radio) {
	let id = radio['.name'], band = radio.band, ch = '' + (radio.channel ?? 'auto');
	let caps = channel_options(id,band,ch,radio.htmode);
	return {
		phy: ubus.call({object:'iwinfo',method:'phyname',data:{section:id}})?.phyname,
		usable: !caps.error && (ch in caps.channels) && (radio.htmode in caps.htmodes),
		error: caps.error
	};
}

function radio_state(s, lookup) {
	let id = s['.name'], live = lookup(s) ?? {}, reason;
	let band = s.band, disabled = flag(s.disabled);
	if (disabled) reason = 'Radio is disabled';
	else if (!match(s.htmode ?? '', /^EHT[0-9]+$/)) reason = 'Choose a Wi-Fi 7 EHT mode';
	else if (!live.phy || s.radio == null) reason = 'No multi-radio PHY';
	else if (!live.usable) reason = live.error ?? ('No usable channel for ' + band_names[band]);
	return {id, band, htmode:s.htmode, disabled, phy:live.phy, index:s.radio,
		available:!reason, reason};
}

function revision(s) {
	if (!s) return 'new';
	// UCI section order is unrelated to this managed AP; ignore internal keys.
	let record = {};
	for (let k in sort(keys(s)))
		if (substr(k,0,1) != '.') record[k] = s[k];
	return sha256(sprintf('%J',record));
}

function owns(s) {
	return s && s['.type'] == 'wifi-iface' && s.mode == 'ap' && flag(s.mlo) &&
		s.panel_managed_mlo == '1';
}

export function read_mlo_key(expected,cursor) {
	let c = cursor ?? uci.cursor(), s = c.get_all(pkg,section);
	if (!expected?.exists || !owns(s) || expected.revision !== revision(s) ||
	    !(s.encryption in ['sae','sae-mixed','psk2']) || !wifi_key_valid(s.key,false) ||
	    wireless_sections_pending(c,[section,...expected.devices])) return null;
	return s.key;
};

export function mlo_state(cursor, lookup) {
	let c = cursor ?? uci.cursor(), radios = [];
	c.foreach(pkg, 'wifi-device', s => {
		if (s.type == 'mac80211' && band_ids[s.band])
			push(radios, radio_state(s, lookup ?? lookup_radio));
	});
	sort(radios, (a,b) => band_ids[a.band] - band_ids[b.band]);
	let s = c.get_all(pkg, section), exists = !!owns(s), devices = [];
	if (exists) devices = type(s.device) == 'array' ? s.device : (s.device ? [s.device] : []);
	else {
		for (let a in radios) {
			if (!a.available) continue;
			for (let b in radios) {
				if (b.available && a.phy == b.phy && a.index != b.index && a.band != b.band) {
					devices = [a.id,b.id];
					break;
				}
			}
			if (length(devices)) break;
		}
	}
	return {exists, enabled:exists && !flag(s.disabled), ssid:exists ? (s.ssid ?? '') : '',
		has_key:exists && wifi_key_valid(s.key,false), devices, radios, revision:revision(s), conflict:!!s && !exists};
};

function field_valid(value, low, high) {
	if (type(value) != 'string' || length(value) < low || length(value) > high) return false;
	for (let i = 0; i < length(value); i++)
		if (ord(value,i) < 32 || ord(value,i) == 127) return false;
	return true;
}

function validate_links(radios, ids, enabling) {
	if (type(ids) != 'array' || length(ids) < 2) return 'Select at least two bands';
	let phy, bands = {}, links = {}, devs = {};
	for (let r in radios) devs[r.id] = r;
	for (let id in ids) {
		let r = devs[id];
		if (!r) return 'Selected radio is missing';
		if (enabling && !r.available) return r.reason;
		if (phy && r.phy && phy != r.phy) return 'Links must share one PHY';
		if (bands[r.band] || (r.index != null && links[r.index])) return 'Select distinct radio links';
		phy ??= r.phy;
		bands[r.band] = true;
		if (r.index != null) links[r.index] = true;
	}
	return null;
}

// Stage against a private cursor; the caller commits all fields together.
// An off-only request remains possible even after a link is removed.
export function stage_mlo(c, draft, lookup, expected) {
	let old = c.get_all(pkg,section);
	if (old && !owns(old)) return 'Reserved MLO section is in use';
	if (expected && expected.revision != revision(old)) return 'MLO changed. Reopen settings';
	if (type(draft?.enabled) != 'bool') return 'Choose the MLO state';
	let off_only = !draft.enabled && draft.ssid == null && draft.devices == null && !draft.key;
	if (off_only) {
		if (old && !c.set(pkg, section, 'disabled', '1')) return 'Could not stage MLO';
		return null;
	}
	let state = mlo_state(c, lookup);
	let name = draft.ssid ?? state.ssid, key = draft.key || old?.key;
	if (!field_valid(name,1,32)) return 'SSID must be 1 to 32 bytes';
	if (!wifi_key_valid(key,false)) return 'Use an 8 to 63 byte password';
	let devices = draft.devices ?? state.devices;
	let error = validate_links(state.radios,devices,draft.enabled);
	if (error) return error;
	if (!old && !c.set(pkg,section,'wifi-iface')) return 'Could not create MLO AP';
	let options = {panel_managed_mlo:'1', mode:'ap', mlo:'1', network:old?.network ?? 'lan',
		encryption:'sae', ieee80211w:'2', ssid:name, key, device:devices,
		disabled:draft.enabled ? '0' : '1'};
	for (let k,v in options)
		if (!c.set(pkg,section,k,v)) return 'Could not stage MLO';
	return null;
};

function wireless_stamp() {
	let stat = fs.stat('/etc/config/wireless');
	return stat ? sprintf('%s:%s:%s',stat.inode,stat.mtime,stat.size) : null;
}

export function save_mlo(draft, expected) {
	let lock = fs.open('/var/lock/panel-ap-settings.lock','a',0600);
	if (!lock || !lock.lock('nx')) return 'Wireless settings are busy';
	let stamp = wireless_stamp(), c = uci.cursor();
	if (length(c.changes(pkg)?.[pkg] ?? [])) return 'Apply pending wireless edits first';
	let error = stage_mlo(c,draft,null,expected);
	if (error) return error;
	if (!length(c.changes(pkg)?.[pkg] ?? [])) return null;
	if (stamp != wireless_stamp()) return 'Wireless changed. Reopen settings';
	if (!c.commit(pkg)) return 'Could not save wireless settings';
	return system(['/sbin/wifi','reload']) == 0 ? null : 'Saved. Reload Wi-Fi in LuCI';
};
