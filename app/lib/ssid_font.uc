'use strict';
import * as lv from 'lv';

const dir = '/usr/share/ucode/glinet-panel-ui/fonts/';

function needs_cjk(text) {
	// The panel's C locale applies regular expressions bytewise. Inspect the
	// UTF-8 code point so accents and other scripts keep their original face.
	for (let i = 0; i + 2 < length(text); i++) {
		let b = ord(text,i);
		if ((b & 0xf0) != 0xe0) continue;
		let c = ord(text,i+1), d = ord(text,i+2);
		if ((c & 0xc0) != 0x80 || (d & 0xc0) != 0x80) continue;
		let cp = ((b & 15) << 12) | ((c & 63) << 6) | (d & 63);
		if ((cp >= 0x2ff0 && cp <= 0x312f) || (cp >= 0x31a0 && cp <= 0x31bf) ||
		    (cp >= 0x3400 && cp <= 0x4dbf) || (cp >= 0x4e00 && cp <= 0x9fff) ||
		    (cp >= 0xf900 && cp <= 0xfaff) || (cp >= 0xff01 && cp <= 0xffef))
			return true;
		i += 2;
	}
	return false;
}

export function ssid_font(label, text, heading) {
	if (!label || !needs_cjk(text)) return;
	// font_load caches by path across page instances.
	let font = lv.font_load(dir + (heading ? 'ssid-17.bin' : 'ssid-14.bin'));
	if (font != null && font >= 0) label.style({text_font:font});
};

export function set_network_rows(list, key, items, row_of) {
	if (!list.set(key,items,row_of ?? (row => row))) return false;
	for (let i = 0; i < length(items); i++)
		ssid_font(list.rows[i].label?.obj,items[i].label ?? items[i].ssid,false);
	return true;
};
