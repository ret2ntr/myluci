#!/bin/sh
# Install or restore the screen application on a GL-BE10000 running OpenWrt.
set -eu
umask 077
export LC_ALL=C

usage() { echo "Usage: sh scripts/panel.sh install|restore" >&2; exit 2; }
die() { echo "panel: $*" >&2; exit 1; }
[ "$#" = 1 ] || usage
case $1 in install|restore) action=$1 ;; *) usage ;; esac

app=$(CDPATH='' cd -P "$(dirname "$0")/.." && pwd)/app
target=/usr/share/ucode/glinet-panel-ui
service=/etc/init.d/glinet-panel-ui
state=/root/.myluci-panel
base=$state/original
pending=$state/pending
lock=/tmp/myluci-panel.lock

[ "$(id -u)" = 0 ] || die 'Run this script as root on the router.'
[ "$(cat /tmp/sysinfo/board_name 2>/dev/null)" = 'glinet,gl-be10000' ] ||
	die 'This overlay targets the GL.iNet GL-BE10000 (Slate 7 Pro).'
[ -d "$target" ] && [ ! -L "$target" ] && [ -x "$service" ] ||
	die 'Install the OpenWrt glinet-panel-ui package first.'
command -v ubus >/dev/null || die 'ubus is required.'
command -v ucode >/dev/null || die 'ucode is required.'

# The normal exits below release this lock. A reboot also clears it.
mkdir "$lock" 2>/dev/null ||
	die "Another panel operation holds $lock. After an interrupted run, remove this directory only once that process has exited."
work=''
armed=0
prep=$state/preparing
finish() {
	rc=$?
	trap - 0 HUP INT TERM
	if [ "$armed" = 1 ] && [ -d "$pending" ]; then
		echo 'Restoring the files from before this operation...' >&2
		if ! recover; then
			echo "Rollback incomplete. Keep $pending and rerun this script." >&2
		fi
		rc=1
	fi
	[ -z "$work" ] || rm -rf "$work"
	rmdir "$lock"
	exit "$rc"
}
trap finish 0
trap 'exit 1' HUP INT TERM
work=$(mktemp -d /tmp/myluci-panel.XXXXXX)
mkdir -p "$state"

# All paths in an installation journal are relative to this one app directory.
# Reject directory/file symlinks rather than writing through them.
check_path() {
	case $1 in ''|/*|*..*|*/.*|.*|*//*|*[!A-Za-z0-9_./-]*) die "Invalid overlay path: $1" ;; esac
	case $1 in panel.uc|pages/*.uc|subpages/*.uc|lib/*.uc|lib/pinyin/*|fonts/*) ;; *) die "Unexpected overlay path: $1" ;; esac
	rel=$1
	[ ! -L "$target/$rel" ] || die "Refusing a symbolic link: $rel"
	[ ! -e "$target/$rel" ] || [ -f "$target/$rel" ] || die "Expected file: $rel"
	while [ "${rel%/*}" != "$rel" ]; do
		rel=${rel%/*}
		[ ! -L "$target/$rel" ] || die "Refusing a symbolic link: $rel"
		[ ! -e "$target/$rel" ] || [ -d "$target/$rel" ] || die "Expected directory: $rel"
	done
}

# Make each visible replacement a rename on the destination filesystem.
replace_file() {
	if [ "${3:-}" = overlay ]; then
		(umask 022; mkdir -p "$(dirname "$2")") || return 1
	else
		mkdir -p "$(dirname "$2")" || return 1
	fi
	tmpfile=$(mktemp "$(dirname "$2")/.myluci.XXXXXX") || return 1
	if cp -p "$1" "$tmpfile" && { [ "${3:-}" != overlay ] || { chown 0:0 "$tmpfile" && chmod 0644 "$tmpfile"; }; } &&
	   mv -f "$tmpfile" "$2"; then return 0; fi
	rm -f "$tmpfile"
	return 1
}

capture() {
	# Save each affected file's old contents or explicitly record its absence.
	list=$1 snapshot=$2
	mkdir -p "$snapshot/files"
	cp "$list" "$snapshot/paths"
	: > "$snapshot/new-files"
	: > "$snapshot/new-dirs"
	while IFS= read -r path; do
		if [ -f "$target/$path" ]; then
			replace_file "$target/$path" "$snapshot/files/$path"
		else
			echo "$path" >> "$snapshot/new-files"
		fi
		dir=$path
		while [ "${dir%/*}" != "$dir" ]; do
			dir=${dir%/*}
			[ -d "$target/$dir" ] || echo "$dir" >> "$snapshot/new-dirs"
		done
	done < "$list"
}

prune_dirs() {
	sort -ru "$1" > "$work/prune" || return 1
	while IFS= read -r dir; do
		# User-created files (and original directories) survive restoration.
		rmdir "$target/$dir" 2>/dev/null || :
	done < "$work/prune"
}

restore_snapshot() {
	snap=$1
	while IFS= read -r path; do
		check_path "$path"
		if [ -f "$snap/files/$path" ]; then
			replace_file "$snap/files/$path" "$target/$path" || return 1
		elif grep -Fxq "$path" "$snap/new-files"; then
			rm -f "$target/$path" || return 1
		else
			echo "Missing backup for $path" >&2; return 1
		fi
	done < "$snap/paths"
	prune_dirs "$snap/new-dirs"
}

healthy() { ubus -t 15 wait_for lvgl >/dev/null && ubus -t 5 call lvgl status > "$work/status.json"; }
check_pages() {
	ucode -e '
		import { readfile } from "fs";
		let pages=json(readfile(ARGV[0])).pages;
		for (let name in ["home","hotspot","repeater","panelsettings","tools"])
			if (!(name in (pages ?? []))) exit(1);
	' "$work/status.json"
}
recover() {
	"$service" stop >/dev/null 2>&1 || :
	restore_snapshot "$pending" || return 1
	if [ -f "$pending/was-running" ]; then "$service" start && healthy || return 1; fi
	mv "$pending" "$prep" || return 1
	rm -rf "$prep"
}
if [ -d "$pending" ]; then
	echo 'Recovering an interrupted panel operation...'
	recover || die "Cannot recover $pending. Its backups were retained."
fi
rm -rf "$prep"

if [ "$action" = install ]; then
	for f in panel.uc pages/home.uc pages/lock.uc pages/tools.uc pages/hotspot.uc pages/panelsettings.uc pages/repeater.uc lib/pinyin/characters.json fonts/console-coverage.txt fonts/console-14.bin fonts/console-17.bin fonts/console-21.bin fonts/console-27.bin fonts/ssid-14.bin fonts/ssid-17.bin; do
		[ -s "$app/$f" ] || die "Incomplete app directory; missing $f"
	done
	for f in panel.uc lib/sources.uc lib/theme.uc lib/qr.uc; do
		[ -r "$target/$f" ] || die "Missing stock panel file $f."
	done
	(cd "$app" && find . ! -type f ! -type d -print > "$work/unsupported" &&
		find . -type f -print > "$work/files")
	[ ! -s "$work/unsupported" ] || die 'Only regular files and directories are supported in app/.'
	sed 's,^\./,,' "$work/files" | sort > "$work/shipped"
	# Stock helpers resolve as they will on the device. Compile the runtime and
	# each lazy-loaded page without starting another LVGL process.
	mkdir -p "$work/check/lib"
	cp -R "$app/." "$work/check/"
	for helper in "$target"/lib/*.uc; do
		dest=$work/check/lib/${helper##*/}
		[ -f "$dest" ] || cp "$helper" "$dest"
	done
	for script in "$work/check/panel.uc" "$work/check"/pages/*.uc "$work/check"/subpages/*.uc "$work/check/lib/scan_worker.uc"; do
		ucode -c -o /dev/null "$script" || die "Compile failed: ${script##*/}"
	done
	if [ ! -x /etc/init.d/travelmate ]; then
		echo 'Note: install travelmate to use the wireless repeater.' >&2
	fi
else
	[ -f "$base/paths" ] || { echo 'No managed panel installation to restore.'; exit 0; }
	: > "$work/shipped"
fi

: > "$work/known"
[ ! -f "$base/paths" ] || cp "$base/paths" "$work/known"
cat "$work/known" "$work/shipped" | sort -u > "$work/all"
: > "$work/change"
: > "$work/first"
while IFS= read -r path; do
	check_path "$path"
	if [ "$action" = install ] && [ -f "$app/$path" ]; then src=$app/$path
	elif [ -f "$base/files/$path" ]; then src=$base/files/$path
	elif [ -f "$base/new-files" ] && grep -Fxq "$path" "$base/new-files"; then src=''
	else die "Missing baseline for $path"
	fi
	if [ -n "$src" ]; then
		[ ! -f "$target/$path" ] || ! cmp -s "$src" "$target/$path" || continue
	else
		[ -e "$target/$path" ] || continue
	fi
	echo "$path" >> "$work/change"
	grep -Fxq "$path" "$work/known" || echo "$path" >> "$work/first"
done < "$work/all"

if [ -s "$work/change" ]; then
	capture "$work/change" "$prep"
	if "$service" running >/dev/null 2>&1 || ubus -t 2 call lvgl status >/dev/null 2>&1; then
		touch "$prep/was-running"
	fi

	if [ -s "$work/first" ]; then
		mkdir -p "$base/files"
		for name in paths new-files new-dirs; do touch "$base/$name"; done
		while IFS= read -r path; do
			if [ -f "$prep/files/$path" ]; then
				mkdir -p "$base/files/$(dirname "$path")"
				# Both backups live on the same filesystem.
				rm -f "$base/files/$path"
				ln "$prep/files/$path" "$base/files/$path" || cp -p "$prep/files/$path" "$base/files/$path"
			else
				echo "$path" >> "$base/new-files"
			fi
		done < "$work/first"
		cat "$prep/new-dirs" >> "$base/new-dirs"
		cat "$work/known" "$work/first" | sort -u > "$base/paths.next"
		mv "$base/paths.next" "$base/paths"
	fi
	# Publish the undo journal before stopping the service or writing app files.
	mv "$prep" "$pending"
	armed=1
	sync
	if [ -f "$pending/was-running" ]; then "$service" stop; fi
	while IFS= read -r path; do
		if [ "$action" = install ] && [ -f "$app/$path" ]; then
			replace_file "$app/$path" "$target/$path" overlay
		elif [ -f "$base/files/$path" ]; then
			replace_file "$base/files/$path" "$target/$path"
		else
			rm -f "$target/$path"
		fi
	done < "$work/change"
	if [ "$action" = restore ]; then prune_dirs "$base/new-dirs"; fi
	"$service" start
	healthy || die 'The panel service did not become ready.'
	if [ "$action" = install ]; then check_pages || die 'The panel is missing an essential page.'; fi
	sync
	mv "$pending" "$prep"
	armed=0
	rm -rf "$prep"
elif [ "$action" = install ]; then
	if ! ubus -t 2 call lvgl status > "$work/status.json" 2>/dev/null || ! check_pages; then
		"$service" restart
		healthy && check_pages || die 'Panel files match but the service did not load its pages.'
	fi
fi

if [ "$action" = restore ]; then
	prune_dirs "$base/new-dirs"
	rm -rf "$base"
	echo 'Restored the panel to its pre-install state.'
else
	echo "Panel installed. Original files and the new-files list are kept in $base when changes were needed."
fi
