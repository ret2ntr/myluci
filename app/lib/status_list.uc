'use strict';
import * as lv from 'lv';
import { on_tap, C, box, label, header, scroller } from './console.uc';

// Keep the scroll offset and touch targets when the sampler publishes a new value.
export function status_list(parent, ctx, title, empty_text) {
	box(parent, 0, 0, 320, 240, C.bg, 0);
	header(parent, title);
	let pane = scroller(parent, ctx, 12, 45, 296, 190);
	let empty = label(pane, 12, 12, 270, 25, empty_text, 15, C.muted);
	let slots = [];

	function slot_new() {
		let obj = box(pane, 0, 0, 296, 45, C.panel, 8);
		let name = label(obj, 11, 2, 272, 22, '', 17, C.ink);
		let detail = label(obj, 11, 24, 272, 21, '', 13, C.muted);
		detail.long_mode(lv.LABEL_LONG_WRAP ?? 0);
		let tag = label(obj, 218, 4, 67, 21, '', 13, C.mint);
		tag.style({text_align:lv.TEXT_ALIGN_RIGHT});
		let slot = {obj,name,detail,tag, item:null, pressed:null};
		obj.style({bg_color:C.raised}, lv.PART_MAIN | lv.STATE_PRESSED);
		obj.on(lv.EVENT_PRESSED, () => {
			ctx.activity();
			slot.pressed = slot.item?.key;
		});
		on_tap(obj,ctx,() => {
			if (slot.pressed != null && slot.pressed == slot.item?.key) slot.item?.tap?.();
			slot.pressed = null;
		});
		return slot;
	}

	return function(items) {
		empty.hidden(!!length(items));
		let y = 0;
		for (let i = 0; i < length(items); i++) {
			let item = items[i], slot = slots[i] ?? slot_new();
			slots[i] = slot;
			let tall = !item.detail ? 40 : (length(item.detail) > 35 ? 64 : 46);
			slot.obj.set({y,h:tall});
			slot.obj.hidden(false);
			slot.obj.clickable(!!item.tap);
			slot.name.set({y:item.detail ? 2 : 9,w:item.tag ? 202 : 274});
			if (slot.item?.name !== item.name) slot.name.text(item.name);
			slot.detail.set({h:tall-24});
			if (slot.item?.detail !== item.detail) slot.detail.text(item.detail ?? '');
			if (slot.item?.tag !== item.tag) slot.tag.text(item.tag ?? '');
			slot.tag.style({text_color:item.tone ?? C.mint});
			slot.item = item;
			y += tall + 5;
		}
		for (let i = length(items); i < length(slots); i++) {
			slots[i].obj.hidden(true);
			slots[i].item = null;
		}
	};
};
