'use strict';
import * as uloop from 'uloop';
import { share_watch_stamp, share_cleanup, share_autostart_pending, share_restore_autostart } from './storage_share.uc';

let timer,task,previous,next_restore=0,retry_delay=0;
export function watch_shares() {
	if (timer) return;
	timer=uloop.timer(-1,() => {
		if (task && task.finished()) task=null;
		if (!task) {
			let stamp=share_watch_stamp(), pending=share_autostart_pending(), now=clock(true)[0];
			if (!stamp) previous=null;
			if (!pending) {next_restore=0;retry_delay=0;}
			let clean=!!stamp && stamp!==previous, restore=pending && now>=next_restore;
			if (clean || restore) {
				task=uloop.task(()=>{
					let cleanup=clean ? share_cleanup() : {ok:true};
					if (restore) share_restore_autostart();
					return cleanup;
				},result=>{
					task=null;
					if (clean) previous=result?.ok ? stamp : null;
				});
				// A disk or network mount may arrive much later than the panel.
				if (restore && task) {
					retry_delay=min(60,max(10,retry_delay*2));
					next_restore=now+retry_delay;
				}
			}
		}
		timer.set(10000);
	});
	timer.set(50);
};
