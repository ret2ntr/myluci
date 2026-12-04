'use strict';
import * as fs from 'fs';
import { sha256 } from 'digest';

export function network_share_key(id,boot) {
	if (type(id)!='string' || !match(id,/^(smb|nfs|sftp|webdav|webdavs)-[0-9a-f]{16}$/)) return null;
	boot ??= trim(fs.readfile('/proc/sys/kernel/random/boot_id') ?? '');
	return boot ? substr(sha256(boot+'\nnetwork\n'+id),0,20) : null;
};

// A journal is removed only after the published name, credential and both
// mounts have been withdrawn. Also block a replacement attachment during cleanup.
export function network_share_recorded(item) {
	let key=network_share_key(item?.id);
	return !!(key && fs.lstat('/etc/ksmbd/panel-shares/'+key));
};
