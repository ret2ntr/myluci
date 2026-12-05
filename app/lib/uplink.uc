'use strict';
import * as uci from 'uci';
import * as fs from 'fs';

export const bands = { '2g':'2.4 GHz', '5g':'5 GHz', '6g':'6 GHz' };
export const names = { none:'Open', owe:'Enhanced open', sae:'WPA3', 'sae-mixed':'WPA2/3', psk2:'WPA2', psk:'WPA' };

export function needs_key(enc) { return enc != 'owe' && enc != 'none'; };

function target_error(t) {
	if (type(t?.ssid) != 'string' || !length(t.ssid) || length(t.ssid) > 32 || !names[t.enc]) return 'Unsupported network';
	if (t.bssid && (type(t.bssid) != 'string' || !match(t.bssid, /^([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}$/))) return 'Invalid access point';
	return null;
}

export function input_error(t, key) {
	let error = target_error(t);
	if (error) return error;
	if (!needs_key(t.enc)) return null;
	if (type(key) != 'string') return 'Use 8 to 63 characters';
	if (length(key) == 64 && index(t.enc, 'psk') == 0 && match(key, /^[0-9a-fA-F]{64}$/)) return null;
	if (length(key) < 8 || length(key) > 63) return 'Use 8 to 63 characters';
	return null;
};

function checked(ok) { if (!ok) die('Could not write profile'); }

function on_interface(s, iface) {
	return s.network === iface || (type(s.network) == 'array' && length(s.network) == 1 && s.network[0] === iface);
}

function profile_pair(c, iface, t) {
	let bssid = uc(t.bssid || '');
	let exact = { bssid }, roaming = { bssid:'' };
	function collect(s, field) {
		if (s.device !== t.radio || s.ssid !== t.ssid) return;
		let ap = uc(s.bssid || '');
		let pair = ap === bssid ? exact : (ap === '' ? roaming : null);
		if (!pair) return;
		if (pair[field]) pair.ambiguous = true;
		else pair[field] = s;
	}
	c.foreach('wireless', 'wifi-iface', s => {
		if (s.mode == 'sta' && on_interface(s, iface)) collect(s, 'station');
	});
	c.foreach('travelmate', 'uplink', s => collect(s, 'uplink'));
	if (!exact.station && !exact.uplink && roaming.station?.encryption === t.enc && roaming.uplink)
		return roaming;
	return exact;
}

function reusable(pair, t) {
	return !!(pair.station && pair.uplink && !pair.ambiguous &&
		pair.station.encryption === t.enc && !input_error(t, pair.station.key));
}

function has_edits(c, packages) {
	for (let pkg in packages)
		if (length(c.changes(pkg)?.[pkg] ?? [])) return true;
	return false;
}

// Travelmate stages disabled=0 on the station while it waits for DHCP.
// A lone toggle cannot affect the identity or credentials of a paired STA.
function pending_toggle(c, iface, t, active_only) {
	let edits = c.changes('wireless')?.wireless ?? [];
	if (!iface || length(edits) != 1 || has_edits(c, ['travelmate']) || c.get('wireless', t.radio) != 'wifi-device')
		return null;
	let op = edits[0];
	if (length(op) != 4 || op[0] !== 'set' || op[2] !== 'disabled' || !(op[3] in ['0','1']))
		return null;
	let pair = profile_pair(c, iface, t);
	if (pair.station?.['.name'] !== op[1] || !reusable(pair, t)) return null;
	if (active_only && (pair.uplink.enabled === '0' || c.get('travelmate','global','trm_enabled') !== '1')) return null;
	return op[3];
}

function clean_profiles(c) {
	let packages = ['wireless','travelmate'];
	if (has_edits(c, packages)) return false;
	// A caller may have saved deltas on this cursor. They appear as
	// pending edits again after reloading the packages from disk.
	for (let pkg in packages)
		if (!c.load(pkg)) return false;
	return !has_edits(c, packages);
}

export function has_saved_profile(t, c) {
	let supplied = !!c;
	c ??= uci.cursor();
	if (target_error(t)) return false;
	if (!clean_profiles(c)) {
		let toggle = pending_toggle(c, c.get('travelmate','global','trm_iface'), t);
		// A supplied cursor can hide earlier, already-saved deltas. Verify
		// the durable profile with a fresh cursor before allowing this case.
		return toggle !== null && (!supplied || has_saved_profile(t));
	}
	let iface = c.get('travelmate','global','trm_iface');
	return !!(iface && c.get('wireless',t.radio) == 'wifi-device' && reusable(profile_pair(c, iface, t), t));
};

// Both records use the same SSID, radio and optional BSSID, as in LuCI.
export function save_profile(c, iface, t, key) {
	if (target_error(t) || !clean_profiles(c) || c.get('wireless', t.radio) != 'wifi-device' ||
		!length(iface) || iface !== c.get('travelmate','global','trm_iface'))
		return false;
	let pair = profile_pair(c, iface, t);
	if (pair.ambiguous || (key === null ? !reusable(pair, t) : !!input_error(t, key)))
		return false;
	// A scanned AP can share a roaming profile's SSID but use a different key.
	// Keep the roaming credentials when a user sets a new password on this AP.
	if (key !== null && needs_key(t.enc) && t.bssid && !pair.bssid && pair.station?.key !== key)
		pair = { bssid:uc(t.bssid) };
	let sid = pair.station?.['.name'], tid = pair.uplink?.['.name'];
	let first_sta, first_pos, radio_order = [], other_radio = false;
	c.foreach('wireless', 'wifi-device', s => { push(radio_order, s['.name']); });
	c.foreach('wireless', 'wifi-iface', s => {
		if (s.mode != 'sta' || !on_interface(s, iface)) return;
		if (!first_sta) { first_sta = s['.name']; first_pos = s['.index']; }
		if (s.device != t.radio) other_radio = true;
	});
	if (!sid) {
		let i = 1;
		while (c.get('wireless', 'trm_uplink' + i)) i++;
		sid = 'trm_uplink' + i;
		checked(c.set('wireless', sid, 'wifi-iface'));
	}
	if (!tid) {
		tid = c.add('travelmate', 'uplink');
		checked(tid);
		let vpn = c.get('travelmate','global','trm_stdvpniface');
		if (vpn) {
			checked(c.set('travelmate',tid,'vpn','1'));
			checked(c.set('travelmate',tid,'vpniface',vpn));
		}
	}
	if (key !== null) {
		for (let opt, val in {mode:'sta', device:t.radio, network:iface, ssid:t.ssid, encryption:t.enc})
			checked(c.set('wireless',sid,opt,val));
		let pmf = t.enc == 'sae-mixed' ? '1' : (t.enc in ['sae','owe'] ? '2' : null);
		let hidden = t.hidden || pair.station?.hidden == '1' || (t.hidden == null && pair.bssid);
		for (let opt, val in {key:needs_key(t.enc) ? key : null, ieee80211w:pmf, bssid:pair.bssid || null, hidden:hidden ? '1' : null}) {
			if (val != null) checked(c.set('wireless',sid,opt,val));
			else if (c.get('wireless',sid,opt) != null) checked(c.delete('wireless',sid,opt));
		}
	}
	checked(c.set('wireless',sid,'disabled','1'));
	for (let opt, val in {device:t.radio, ssid:t.ssid, enabled:'1'})
		checked(c.set('travelmate',tid,opt,val));
	if (pair.bssid && key !== null) checked(c.set('travelmate',tid,'bssid',pair.bssid));
	if (pair.uplink?.revive == null) checked(c.set('travelmate',tid,'revive','10'));
	checked(c.set('travelmate','global','trm_enabled','1'));
	let allowed = c.get('travelmate','global','trm_radio');
	if (allowed && !(t.radio in (type(allowed) == 'array' ? allowed : [allowed])))
		checked(c.list_append('travelmate','global','trm_radio',t.radio));
	if (first_sta && first_sta != sid)
		checked(c.reorder('wireless',sid,first_pos));
	if (other_radio) {
		let anchor = c.get('travelmate','global','trm_revradio') == '1' ? radio_order[-1] : radio_order[0];
		if (anchor != t.radio) {
			let pos;
			c.foreach('wireless','wifi-device', s => { if (s['.name'] == anchor) pos = s['.index']; });
			checked(c.reorder('wireless',t.radio,pos));
		}
	}
	checked(c.commit('travelmate'));
	checked(c.commit('wireless'));
	return true;
};

const SERVICE = '/etc/init.d/travelmate';
function runtime_state() {
	try { return json(fs.readfile('/var/run/travelmate/travelmate.runtime.json')).data; }
	catch (e) { return null; }
}

export function join_network(t, key) {
	let lock = fs.open('/var/lock/panel-repeater.lock','a',0600);
	if (!lock || !lock.lock('nx')) return 'Another join is in progress';
	let c = uci.cursor();
	let problem = key === null ? target_error(t) : input_error(t, key);
	if (problem) return problem;
	if (c.get('wireless',t.radio) != 'wifi-device') return 'Radio unavailable';
	let iface = c.get('travelmate','global','trm_iface');
	if (has_edits(c, iface ? ['wireless','travelmate'] : ['wireless','travelmate','network','firewall'])) {
		if (key === null && pending_toggle(c, iface, t, true) === '0' && runtime_state()?.travelmate_status == 'processing')
			return 'Uplink is connecting';
		return 'Apply pending edits in LuCI';
	}
	if (key === null && (!iface || !reusable(profile_pair(c, iface, t), t))) return 'Saved password unavailable';
	if (!iface && (c.get('network','trm_wwan') || c.get('network','trm_wwan6')))
		return 'Run interface wizard in LuCI';
	if (system([SERVICE,'enable']) != 0) return 'Cannot enable Travelmate';
	if (!iface && system([SERVICE,'setup']) != 0) return 'Interface setup failed';
	c = uci.cursor();
	iface = c.get('travelmate','global','trm_iface');
	if (!iface) return 'Missing uplink interface';
	let running = system([SERVICE,'running']) == 0;
	if (running && system([SERVICE,'stop']) != 0) return 'Travelmate is busy';
	problem = 'Save failed. Try again';
	try {
		c = uci.cursor();
		if (has_edits(c, ['wireless','travelmate'])) problem = 'Apply pending edits in LuCI';
		else if (key === null && !reusable(profile_pair(c, iface, t), t)) problem = 'Saved password unavailable';
		else if (save_profile(c, iface, t, key)) problem = null;
	} catch (e) {}
	if (problem) {
		if (running) system([SERVICE,'start']);
		return problem;
	}
	return system([SERVICE,'restart']) == 0 ? 'Profile saved' : 'Saved; start Travelmate in LuCI';
};

export function connection(t) {
	try {
		let rt = runtime_state();
		if (index(rt.travelmate_status, 'connected,') == 0) {
			let id = rt.station_id || '', first = index(id, '/'), last = rindex(id, '/');
			let ssid = first > 0 && last > first + 1 && last < length(id) - 1 ? substr(id, first + 1, last - first - 1) : null;
			if (t) {
				if (ssid !== t.ssid || substr(id, 0, first) !== t.radio) return 'No wireless uplink';
				let c = uci.cursor(), iface = c.get('travelmate','global','trm_iface');
				if (!iface || (has_edits(c, ['wireless','travelmate']) && pending_toggle(c, iface, t) !== '0'))
					return 'No wireless uplink';
				let pair = profile_pair(c, iface, t);
				// Travelmate reports the configured BSSID, or "-" for roaming.
				if (!pair.station || !pair.uplink || pair.ambiguous || pair.station.encryption !== t.enc ||
					(pair.bssid || '-') !== uc(substr(id, last + 1))) return 'No wireless uplink';
			}
			return ssid != null ? 'Connected: ' + ssid : 'Connected';
		}
		if (rt.travelmate_status == 'processing') return 'Connecting...';
	} catch (e) {}
	return 'No wireless uplink';
};
