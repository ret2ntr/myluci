'use strict';
import * as uloop from 'uloop';
import { share_watch_stamp, share_cleanup } from './storage_share.uc';

let timer,task,previous;
export function watch_shares() {
	if (timer) return;
	timer=uloop.timer(-1,() => {
		if (!task) {
			let stamp=share_watch_stamp();
			if (!stamp) previous=null;
			else if (stamp!==previous)
				task=uloop.task(share_cleanup,result=>{
					task=null;
					previous=result?.ok ? stamp : null;
				});
		}
		timer.set(10000);
	});
	timer.set(50);
};
