'use strict';
import { t } from './i18n.uc';

import * as nl from 'nl80211';
import * as ubus from 'ubus';
import * as uci from 'uci';
import * as uloop from 'uloop';
import * as fs from 'fs';
import { bands } from './uplink.uc';

const C = nl.const;
const done_events = [C.NL80211_CMD_NEW_SCAN_RESULTS, C.NL80211_CMD_SCAN_ABORTED];

function millis() {
	let t = clock(true);
	return t[0] * 1000 + int(t[1] / 1000000);
}

function le16(s, at) {
	return ord(s, at) | (ord(s, at + 1) << 8);
}

// Walk the counted pairwise-cipher list to reach the AKM suites of an RSN
// or vendor WPA element. Unknown and incomplete suites stay unselectable.
function read_akms(s, start, oui, suites) {
	if (length(s) < start + 8 || le16(s,start) != 1) return;
	let pos = start + 8 + 4 * le16(s,start + 6);
	if (length(s) < pos + 2) return;
	let count = le16(s,pos);
	pos += 2;
	if (length(s) < pos + 4 * count) return;
	for (let i = 0; i < count; i++, pos += 4)
		if (substr(s,pos,3) == oui) suites[ord(s,pos + 3)] = true;
}

function protection(ies, privacy) {
	const rsn_oui = '\x00\x0f\xac', wpa_oui = '\x00\x50\xf2';
	let rsn = {}, wpa = {}, has_rsn = false, has_wpa = false, other = false;
	for (let ie in ies) {
		if (ie.type == 48) {
			has_rsn = true;
			read_akms(ie.data,0,rsn_oui,rsn);
		} else if (ie.type == 221 && substr(ie.data,0,4) == wpa_oui + '\x01') {
			has_wpa = true;
			read_akms(ie.data,4,wpa_oui,wpa);
		} else if (ie.type == 68) other = true;
	}
	let psk = rsn[2] || rsn[4] || rsn[6];
	let sae = rsn[8] || rsn[9] || rsn[24] || rsn[25];
	if (sae && psk) return ['sae-mixed','WPA2/3'];
	if (sae) return ['sae','WPA3'];
	if (rsn[18]) return ['owe','OWE'];
	if (psk) return ['psk2',wpa[2] ? 'WPA/WPA2' : 'WPA2'];
	if (rsn[12] || rsn[13]) return [null,'WPA3-EAP'];
	if (rsn[1] || rsn[3] || rsn[5] || rsn[11]) return [null,'RSN-EAP'];
	if (wpa[2]) return ['psk','WPA'];
	if (wpa[1]) return [null,'WPA-EAP'];
	if (has_rsn || has_wpa || other) return [null,'Other security'];
	if (privacy) return [null,'WEP/other'];
	return ['none','Open'];
}

function wifi_version(ies, band) {
	let generation = 0, has_cck = false, has_ofdm = false;
	for (let ie in ies) {
		let ext = ie.type == 255 && length(ie.data) ? ord(ie.data,0) : -1;
		if (ext == 108 || ext == 106) generation = 7;
		if (ext == 35 || ext == 36) generation = max(generation,6);
		if (ie.type == 191 || ie.type == 192) generation = max(generation,5);
		if (ie.type == 45 || ie.type == 61) generation = max(generation,4);
		if (ie.type == 42) has_ofdm = true;
		if (ie.type == 1 || ie.type == 50)
			for (let i = 0; i < length(ie.data); i++) {
				let rate = ord(ie.data,i) & 127;
				if (rate in [2,4,11,22]) has_cck = true;
				if (rate in [12,18,24,36,48,72,96,108]) has_ofdm = true;
			}
	}
	if (generation == 6 && band == '6g') return 'Wi-Fi 6E';
	if (generation) return 'Wi-Fi ' + generation;
	if (band == '5g' && has_ofdm) return '11a';
	if (band == '2g' && has_ofdm) return '11g';
	if (band == '2g' && has_cck) return '11b';
	return 'Wi-Fi ?';
}

function channel_of(f, band) {
	if (band == '2g') return f == 2484 ? 14 : int((f - 2407) / 5);
	if (band == '6g') return f == 5935 ? 2 : int((f - 5950) / 5);
	return int((f - (f < 5000 ? 4000 : 5000)) / 5);
}

export function access_point(b, radios, wanted) {
	if (!(b.capability & 1) || !b.bssid) return null;
	let f = b.frequency;
	let band = f >= 5925 && f <= 7125 ? '6g' :
		(f >= 4900 && f < 5925 ? '5g' : (f >= 2400 && f <= 2500 ? '2g' : ''));
	if (!radios[band]) return null;
	let ies = [...(b.information_elements ?? []), ...(b.beacon_ies ?? [])];
	let ssid = '';
	for (let ie in ies)
		if (ie.type == 0 && length(ie.data) && ord(ie.data,0) != 0) { ssid = ie.data; break; }
	if (length(ssid) > 32 || (wanted != null && ssid !== wanted)) return null;
	for (let i = 0; i < length(ssid); i++)
		if (ord(ssid,i) < 32 || ord(ssid,i) == 127) return null;
	let sec = protection(ies,b.capability & 16);
	return {radio:radios[band], band, bssid:uc(b.bssid), ssid, hidden:!length(ssid) || wanted != null,
		enc:sec[0], security:sec[1], wifi:wifi_version(ies,band), channel:channel_of(f,band),
		dbm:type(b.signal_mbm) == 'int' ? int(b.signal_mbm / 100) : null};
};

function scan_device(dev, wanted) {
	// Subscribe first so short scans cannot finish before we start listening.
	while (nl.waitfor(done_events,0)) {}
	nl.error();
	let start = millis();
	nl.request(C.NL80211_CMD_TRIGGER_SCAN,0,{dev,scan_flags:4,scan_ssids:[wanted ?? '']});
	if (nl.error()) return null;
	let deadline = start + 16000;
	while (millis() < deadline) {
		let event = nl.waitfor(done_events,max(1,deadline - millis()));
		if (!event) return null;
		if (event.msg?.dev != dev) continue;
		if (event.cmd == C.NL80211_CMD_SCAN_ABORTED) return null;
		let dump = nl.request(C.NL80211_CMD_GET_SCAN,C.NLM_F_DUMP,{dev});
		if (nl.error()) return null;
		// A dump can also contain APs from a previous scan on this PHY.
		let age = millis() - start + 250;
		return filter(dump ?? [], row => row.bss && (row.bss.seen_ms_ago ?? 0) <= age);
	}
	return null;
}

function scan_phy(phy, group, wanted) {
	// A short-lived unassociated station can scan all radios on a shared PHY
	// even when the configured APs are down or bound to a single band.
	let dev = 'pscan' + fs.readlink('/proc/self'), rows = null;
	let created = system(['/usr/sbin/iw','phy',phy,'interface','add',dev,'type','managed']) == 0;
	if (created) {
		try {
			if (system(['/sbin/ip','link','set','dev',dev,'up']) == 0)
				rows = scan_device(dev,wanted);
		} catch (e) {}
		system(['/usr/sbin/iw','dev',dev,'del']);
	}
	if (rows != null) return {rows,failed:0};
	// Some drivers cannot add a station while operating. Scan their existing
	// interfaces separately. A busy band does not discard the other results.
	let all = [], failed = 0;
	for (let band, radio in group.radios) {
		let ok = false;
		for (let name in group.ifaces[radio] ?? []) {
			let alt = scan_device(name,wanted);
			if (alt == null) continue;
			for (let row in alt) push(all,row);
			ok = true;
			break;
		}
		if (!ok) failed++;
	}
	return {rows:all,failed};
}

export function scan_all(wanted) {
	let guard = fs.open('/var/lock/panel-wifi-scan.lock','a',0600);
	if (!guard || !guard.lock('x')) return {error:'Scan unavailable',nets:[]};
	let conn = ubus.connect(), status = conn?.call('network.wireless','status') ?? {};
	let groups = {}, failed = 0, seen = {}, nets = [], count = 0;
	uci.cursor().foreach('wireless','wifi-device',s => {
		if (!bands[s.band]) return;
		count++;
		let radio = s['.name'];
		let phy = conn?.call('iwinfo','phyname',{section:radio})?.phyname;
		if (!phy) { failed++; return; }
		groups[phy] ??= {radios:{},ifaces:{}};
		groups[phy].radios[s.band] = radio;
		groups[phy].ifaces[radio] = map(status[radio]?.interfaces ?? [], i => i.ifname);
	});
	for (let phy, group in groups) {
		let result = scan_phy(phy,group,wanted);
		failed += result.failed;
		for (let row in result.rows) {
			let ap = access_point(row.bss,group.radios,wanted);
			if (!ap) continue;
			let id = ap.band + '/' + ap.bssid;
			if (seen[id]) continue;
			seen[id] = true;
			push(nets,ap);
		}
	}
	sort(nets,(a,b) => (b.dbm ?? -200) - (a.dbm ?? -200) || (a.bssid < b.bssid ? -1 : (a.bssid > b.bssid ? 1 : 0)));
	return {nets,error:!count || failed == count ? 'Could not scan. Try again' :
		(failed ? 'Some bands unavailable' : null)};
};

export function network_row(net, open) {
	let security = net.security == 'Open' ? t('开放') :
		(net.security == 'Other security' ? t('其他加密') : net.security);
	let signal = net.dbm == null ? '? dBm' : net.dbm + ' dBm';
	let detail = join(' · ',[security,net.wifi,bands[net.band],'CH' + net.channel]);
	return {title:net.ssid || t('隐藏网络'), tag:signal, detail,
		tap:() => open('uplink_join',net)};
};

export function scan_message(error) {
	return error == 'Some bands unavailable' ? t('部分频段暂不可扫描') : t('扫描失败，请重试');
};

export function link_text(status) {
	if (index(status,'Connected: ') == 0) return t('已连接 %s',substr(status,11));
	if (status == 'Connected') return t('无线中继已连接');
	if (status == 'Connecting...') return t('正在连接上游网络');
	return t('未连接上游网络');
};

// The panel already owns a netlink socket for its live radio statistics. Run
// scanning in a fresh VM so scan events and replies have a separate socket.
export function start_scan(wanted, callback) {
	return uloop.task(() => {
		let cmd = '/usr/bin/ucode /usr/share/ucode/glinet-panel-ui/lib/scan_worker.uc';
		if (wanted != null) cmd += ' ' + hexenc(wanted);
		let pipe = fs.popen(cmd,'r');
		if (!pipe) return null;
		let out = pipe.read('all'), status = pipe.close();
		if (status != 0 || !length(out)) return null;
		try { return json(out); } catch (e) { return null; }
	},callback);
};
