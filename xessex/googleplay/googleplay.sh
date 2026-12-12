#!/usr/bin/env bash
# Google Play download source, with xessex/googleplay/ggplay_dl.py (from FiorenMas, rewritten from
# Aurora Store: anonymous accounts of the Aurora dispenser, device profile of a Pixel 9a arm64).
# In the config: googleplay-dlurl = "<package name>". It comes before the other sources,
# which are used when Google Play fails or does not have the version that is built.
# Google Play only has the version it serves now; the original Google signature of the
# downloaded base APK is checked like any other download.

_GP_DIR="${TEMP_DIR:-temp}/googleplay"

get_googleplay_resp() {
	__GP_PKG__=$1
	mkdir -p "$_GP_DIR"
	local zip="$_GP_DIR/$1.zip" json="$_GP_DIR/$1.json" log="$_GP_DIR/$1.log" out attempt
	if [ ! -s "$json" ] || [ ! -s "$zip" ]; then
		pr "Downloading '$1' from Google Play"
		for attempt in 1 2 3; do
			if out=$("${GP_PYTHON:-python3}" "${CWD:-$(pwd)}/xessex/googleplay/ggplay_dl.py" "$1" "$zip" 2>"$log"); then
				grep '^{' <<<"$out" | tail -1 >"$json"
				break
			fi
			wpr "Google Play attempt $attempt/3 failed for $1:"
			tail -5 "$log" >&2
			rm -f "$zip" "$json"
			sleep 10
		done
	fi
	if [ ! -s "$json" ] || [ "$(jq -r '.success // false' "$json")" != true ]; then
		rm -f "$zip" "$json"
		return 1
	fi
	__GP_VER__=$(jq -r '.versionName // empty' "$json")
	[ -n "$__GP_VER__" ] || return 1
	pr "Google Play serves $1 $__GP_VER__"
}

get_googleplay_pkg_name() { echo "$__GP_PKG__"; }
get_googleplay_vers() { echo "$__GP_VER__"; }

dl_googleplay() {
	local version=$2 output=$3
	local zip="$_GP_DIR/$__GP_PKG__.zip" json="$_GP_DIR/$__GP_PKG__.json"
	# Patches and APKMirror can add a suffix to the version name, such as 21.49.127-SECONDARY.
	if [ "${version%%-*}" != "${__GP_VER__%%-*}" ]; then
		wpr "Google Play serves $__GP_PKG__ $__GP_VER__, not $version: using the next source"
		return 1
	fi
	if [ "$(jq -r '.isSplit // false' "$json")" = true ]; then
		cp -f "$zip" "${output}.apkm"
		merge_splits "${output}.apkm" "$output"
	else
		cp -f "$zip" "$output"
	fi
}
