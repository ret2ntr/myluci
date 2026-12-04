'use strict';
import * as uci from 'uci';
import * as fs from 'fs';

export const bands = { '2g':'2.4 GHz', '5g':'5 GHz', '6g':'6 GHz' };
export const names = { none:'Open', owe:'Enhanced open', sae:'WPA3', 'sae-mixed':'WPA2/3', psk2:'WPA2', psk:'WPA' };

export function needs_key(enc) { return enc != 'owe' && enc != 'none'; };

export function input_error(t, key) {
	if (!length(t.ssid) || length(t.ssid) > 32 || !names[t.enc]) return 'Unsupported network';
	if (t.bssid && !match(t.bssid, /^([0-9A-F]{2}:){5}[0-9A-F]{2}$/)) return 'Invalid access point';
	if (!needs_key(t.enc)) return null;
	if (length(key) == 64 && index(t.enc, 'psk') == 0 && match(key, /^[0-9a-fA-F]{64}$/)) return null;
	if (length(key) < 8 || length(key) > 63) return 'Use 8 to 63 characters';
	return null;
};

function checked(ok) { if (!ok) die('Could not write profile'); }

// Both records use the same SSID, radio and optional BSSID, as in LuCI.
export function save_profile(c, iface, t, key) {
	if (input_error(t, key) || c.get('wireless', t.radio) != 'wifi-device' || !length(iface))
		return false;
	let sid, tid, first_sta, first_pos, radio_order = [], other_radio = false;
	let matches = s => s.device == t.radio && s.ssid == t.ssid && uc(s.bssid ?? '') == (t.bssid ?? '');
	c.foreach('wireless', 'wifi-device', s => { push(radio_order, s['.name']); });
	c.foreach('wireless', 'wifi-iface', s => {
		if (s.mode != 'sta' || s.network != iface) return;
		if (!first_sta) { first_sta = s['.name']; first_pos = s['.index']; }
		if (matches(s)) sid ??= s['.name'];
		if (s.device != t.radio) other_radio = true;
	});
	c.foreach('travelmate', 'uplink', s => { if (matches(s)) tid ??= s['.name']; });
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
	for (let opt, val in {mode:'sta', device:t.radio, network:iface, ssid:t.ssid, encryption:t.enc, disabled:'1'})
		checked(c.set('wireless',sid,opt,val));
	let pmf = t.enc == 'sae-mixed' ? '1' : (t.enc in ['sae','owe'] ? '2' : null);
	for (let opt, val in {key:needs_key(t.enc) ? key : null, ieee80211w:pmf, bssid:t.bssid || null, hidden:(t.hidden ?? !!t.bssid) ? '1' : null}) {
		if (val != null) checked(c.set('wireless',sid,opt,val));
		else if (c.get('wireless',sid,opt) != null) checked(c.delete('wireless',sid,opt));
	}
	for (let opt, val in {device:t.radio, ssid:t.ssid, enabled:'1'})
		checked(c.set('travelmate',tid,opt,val));
	if (t.bssid) checked(c.set('travelmate',tid,'bssid',t.bssid));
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
export function join_network(t, key) {
	let lock = fs.open('/var/lock/panel-repeater.lock','a',0600);
	if (!lock || !lock.lock('nx')) return 'Another join is in progress';
	let c = uci.cursor();
	let problem = input_error(t, key);
	if (problem) return problem;
	if (c.get('wireless',t.radio) != 'wifi-device') return 'Radio unavailable';
	let iface = c.get('travelmate','global','trm_iface');
	for (let pkg in (iface ? ['wireless','travelmate'] : ['wireless','travelmate','network','firewall']))
		if (length(c.changes(pkg)?.[pkg] ?? [])) return 'Apply pending edits in LuCI';
	if (!iface && (c.get('network','trm_wwan') || c.get('network','trm_wwan6')))
		return 'Run interface wizard in LuCI';
	if (system([SERVICE,'enable']) != 0) return 'Cannot enable Travelmate';
	if (!iface && system([SERVICE,'setup']) != 0) return 'Interface setup failed';
	c = uci.cursor();
	iface = c.get('travelmate','global','trm_iface');
	if (!iface) return 'Missing uplink interface';
	let running = system([SERVICE,'running']) == 0;
	if (running && system([SERVICE,'stop']) != 0) return 'Travelmate is busy';
	let saved = false;
	try { saved = save_profile(uci.cursor(), iface, t, key); } catch (e) {}
	if (!saved) {
		if (running) system([SERVICE,'start']);
		return 'Save failed. Try again';
	}
	return system([SERVICE,'restart']) == 0 ? 'Profile saved' : 'Saved; start Travelmate in LuCI';
};

export function connection() {
	try {
		let rt = json(fs.readfile('/var/run/travelmate/travelmate.runtime.json')).data;
		if (index(rt.travelmate_status, 'connected,') == 0) {
			let m = match(rt.station_id, /^[^\/]+\/(.+)\/[^\/]+$/);
			return m ? 'Connected: ' + m[1] : 'Connected';
		}
		if (rt.travelmate_status == 'processing') return 'Connecting...';
	} catch (e) {}
	return 'No wireless uplink';
};
