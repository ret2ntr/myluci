'use strict';
import { t } from './i18n.uc';

import * as fs from 'fs';
import * as ubus from 'ubus';
import * as uci from 'uci';
import { crypt, getpwnam, getspnam } from 'luci.core';

// BusyBox's no-echo line reader accepts 4094 bytes. The target's default
// SHA-256 crypt implementation accepts at most 256 password bytes.
export const MAX_CURRENT = 4094;
export const MAX_NEW = 256;

function lock_panel() {
	let fd=fs.open('/var/lock/panel-admin-password.lock','a',0600);
	if (fd && fd.lock('nx')) return fd;
	if (fd) fd.close();
	return null;
}

const system_ops = {
	lock:lock_panel,
	read:() => {
		let account=getpwnam('root');
		if (account?.uid !== 0) return null;
		// Require the real shadow record. A failed lookup is never interpreted
		// as the empty password used on a freshly installed OpenWrt system.
		return getspnam('root')?.pwdp ?? null;
	},
	crypt,
	policy:() => {
		let c=uci.cursor();
		if (!c.load('rpcd')) die('policy unavailable');
		return c.get_all('rpcd','policy');
	},
	set:value => {
		let conn=ubus.connect();
		if (!conn) return false;
		// rpc-sys passes the password to /bin/passwd through a pipe.
		conn.call('rpc-sys','password_set',{user:'root',password:value});
		return !conn.error(true);
	}
};

function fail(message) {return {ok:false,error:message};}
function valid_text(value,maximum) {
	if (type(value)!='string' || length(value)>maximum) return false;
	for (let i=0;i<length(value);i++) {
		let b=ord(value,i);
		if (b<32 || b==127) return false;
	}
	return true;
}
function match_password(input,stored,ops) {
	if (type(stored)!='string') return false;
	if (stored=='') return input=='';
	if (!length(input) || stored=='x' || match(stored,/^[!*]/)) return false;
	return ops.crypt(input,stored) === stored;
}
function enabled(v) {return v===true || v in ['1','on','true','yes','enabled'];}
function policy_error(value,policy) {
	if (!enabled(policy?.enabled)) return null;
	let minimum=int(policy.pw_length ?? 0), count=0;
	// LuCI applies its policy to JS string length (UTF-16 code units).
	for (let i=0;i<length(value);i++) {
		let byte=ord(value,i);
		if ((byte & 0xc0)!=0x80) count+=byte>=0xf0?2:1;
	}
	if (count<minimum) return t('新密码至少需要 %d 个字符',minimum);
	if (enabled(policy.digits) && !match(value,/[0-9]/)) return '新密码须包含数字';
	if (enabled(policy.uc_lc) && (!match(value,/[a-z]/) || !match(value,/[A-Z]/)))
		return '新密码须包含大小写字母';
	if (enabled(policy.special_characters) && !match(value,/[^a-zA-Z0-9]/))
		return '新密码须包含符号';
	return null;
}

export function check_current(old,ops) {
	if (!valid_text(old,MAX_CURRENT)) return fail('当前密码格式无效');
	ops ??= system_ops;
	try {
		let stored=ops.read();
		if (type(stored)!='string') return fail('无法读取系统账户');
		return match_password(old,stored,ops)?{ok:true}:fail('当前密码不正确或账户已锁定');
	} catch (e) {return fail('无法验证当前密码');}
};

function update_locked(old,next,ops) {
	let stored=ops.read();
	if (type(stored)!='string') return fail('无法读取系统账户');
	if (!match_password(old,stored,ops)) return fail('当前密码不正确或账户已锁定');
	let problem=policy_error(next,ops.policy?.());
	if (problem) return fail(problem);

	// Other administration tools do not take our panel lock.
	if (ops.read() !== stored) return fail('账户已变化，请重新输入当前密码');
	if (old===next) return {ok:true,changed:false};

	// rpcd waits for passwd but some versions discard the child's exit status.
	// A timeout or failed acknowledgement can also follow a successful change.
	let acknowledged=false;
	try {acknowledged=ops.set(next);} catch (e) {}
	let after;
	try {
		after=ops.read();
		if (type(after)!='string') return fail('无法确认结果，请用新密码验证登录');
		if (after!==stored && match_password(next,after,ops)) return {ok:true,changed:true};
	} catch (e) {return fail('无法确认结果，请用新密码验证登录');}
	if (after!==stored) return fail('账户已变化，请重新验证登录密码');
	return fail(acknowledged?'系统未保存新密码':'系统未能更新密码');
}

export function change_password(old,next,ops) {
	if (!valid_text(old,MAX_CURRENT)) return fail('当前密码格式无效');
	if (!valid_text(next,MAX_NEW) || !length(next)) return fail('新密码须为 1 至 256 字节且不含控制字符');
	ops ??= system_ops;
	let guard,result;
	try {
		guard=ops.lock();
		if (!guard) return fail('正在修改密码，请稍后重试');
		result=update_locked(old,next,ops);
	} catch (e) {result=fail('无法完成验证，请检查系统账户');}
	if (type(guard)=='resource') guard.close();
	return result;
};
