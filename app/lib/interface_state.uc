'use strict';
import * as fs from 'fs';
import { ubus_call } from 'lvgl.sampler';
import { t } from './i18n.uc';

// LuCI reports kernel flags, carrier, bridge ports and addresses together.
// Keep bridge discovery available on installations without its RPC plugin.
function devices_read() {
	let devices = ubus_call('luci-rpc', 'getNetworkDevices');
	if (devices != null) return devices;
	devices = {};
	for (let path in fs.glob('/sys/class/net/*/bridge') ?? []) {
		let dir = fs.dirname(path), name = fs.basename(dir);
		let flags = fs.readfile(dir + '/flags'), carrier = fs.readfile(dir + '/carrier');
		devices[name] = {bridge:true, ports:fs.lsdir(dir + '/brif'),
			flags:{up:flags != null ? !!(hex(trim(flags)) & 1) : null},
			link:{carrier:carrier != null ? trim(carrier) == '1' : null}};
	}
	return devices;
}

function device(net) { return net.l3_device || net.device; }

// Pair related IPv4/IPv6 protocols, never merely a trailing digit (docker6).
function parent_name(name, net, nets) {
	let suffix = match(name, /^(.+)(_[46])$/) || match(name, /^(.+)(6)$/);
	if (!suffix) return name;
	let base = suffix[1], parent = nets[base];
	if (!parent) return name;
	if (!(net.dynamic && suffix[2] != '6') && net.proto != (suffix[2] == '_4' ? 'dhcp' : 'dhcpv6')) return name;
	let dev = device(net), parent_dev = device(parent);
	if (net.device == '@' + base || (dev && dev == parent_dev)) return base;
	if ((!dev || !parent_dev) && ((suffix[2] != '6' && net.dynamic) || base == 'wan')) return base;
	return name;
}

export function interface_groups(nets, devices) {
	nets ??= {};
	devices ??= devices_read();
	let groups = {};
	for (let name in sort(keys(nets))) {
		let net = nets[name];
		if (net.device == 'lo' || net.l3_device == 'lo') continue;
		let base = parent_name(name, net, nets);
		let dev = device(net);
		if (!devices[dev || '']?.bridge) dev = device(nets[base]);
		let bridge = devices[dev || '']?.bridge ? devices[dev] : null;
		let key = bridge ? 'bridge:' + dev : 'iface:' + base;
		let group = groups[key] ??= {name:base, device:dev, bridge, names:[]};
		push(group.names, name);
		// Preserve the configured name of a managed bridge (e.g. LAN / br-lan).
		if (bridge && net.proto && net.proto != 'none' && (!group.managed || dev == 'br-' + base))
			group.managed = base;
	}
	for (let name in sort(keys(devices)))
		if (devices[name].bridge)
			groups['bridge:' + name] ??= {device:name, bridge:devices[name], names:[]};
	return groups;
};

export function bridge_link(bridge) {
	if (bridge.flags?.up === false) return t('未启用');
	if (bridge.link?.carrier == null || bridge.flags?.up == null) return t('状态未知');
	return bridge.link.carrier ? t('有链路') : t('无链路');
};

function address_text(addr) {
	if (!addr.address) return null;
	let mask = addr.mask;
	if (mask == null && addr.netmask) {
		let bytes = iptoarr(addr.netmask);
		if (bytes) {
			mask = 0;
			for (let byte in bytes)
				for (; byte; byte &= byte - 1) mask++;
		}
	}
	return mask == null ? addr.address : sprintf('%s/%d', addr.address, mask);
}

export function interface_addresses(group, nets) {
	let v4 = [], v6 = [], dns = [];
	for (let addr in group.bridge?.ipaddrs ?? []) push(v4, address_text(addr));
	for (let addr in group.bridge?.ip6addrs ?? []) push(v6, address_text(addr));
	for (let name in group.names) {
		let net = nets[name];
		for (let addr in net['ipv4-address'] ?? []) push(v4, address_text(addr));
		for (let addr in net['ipv6-address'] ?? []) push(v6, address_text(addr));
		for (let prefix in net['ipv6-prefix-assignment'] ?? []) {
			let addr = prefix['local-address'];
			if (addr) push(v6, address_text({address:addr.address, mask:addr.mask ?? prefix.mask}));
		}
		for (let server in net['dns-server'] ?? []) push(dns, server);
	}
	return {IPv4:v4, IPv6:v6, DNS:dns};
};
