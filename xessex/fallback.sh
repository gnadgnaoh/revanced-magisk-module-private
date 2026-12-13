#!/usr/bin/env bash
# Version fallback, joined to utils.sh with xessex/hooks.sh (utils.sh stays the file of j-hc).
#
# An app with version = "latest" is built from the version Google Play serves. When the patches fail
# on it, the next lower versions are taken from Google Play too, by the version codes it served before
# (xessex/googleplay/versions.txt), then from APKMirror when there is no lower one left:
# up to XS_MAX_VERSIONS versions in all (5). APKMirror is asked only then, so a build where Google Play
# works does not need Cloudflare. When Google Play does not work, the versions all come from APKMirror.
# The patches are applied with -f (force), so a version the patches do not list is still patched.
# Other version modes (auto, experimental, a version) build as j-hc does.
#
# Patching stops at once when a patch fails (SEVERE) or when no patch is applied; the APK is then
# not kept and the next lower version is patched. A suffix of the version, such as -SECONDARY of YouTube on APKMirror, is left out of the
# names of the APKs and of the release notes: only the version number is kept.

eval "_jhc_$(declare -f patch_apk)"
eval "_jhc_$(declare -f build_rv)"

# Stops a process and all the processes it started (the patcher runs in a subshell).
_xs_kill_tree() {
	local child
	for child in $(pgrep -P "$1"); do _xs_kill_tree "$child"; done
	kill "$1" 2>/dev/null || :
}

patch_apk() {
	local out pid tailpid rc
	out=$(mktemp -p "$TEMP_DIR")
	_jhc_patch_apk "$@" >"$out" 2>&1 &
	pid=$!
	tail -n +1 -f --pid="$pid" "$out" &
	tailpid=$!
	# Stopped at the first failed patch: the next lower version is tried at once.
	while kill -0 "$pid" 2>/dev/null; do
		if grep -qE '^SEVERE|^ERROR: Failed|Applying 0 patches' "$out"; then
			_xs_kill_tree "$pid"
			break
		fi
		sleep 1
	done
	wait "$pid"
	rc=$?
	wait "$tailpid" 2>/dev/null || :
	if grep -qE '^SEVERE|^ERROR: Failed|Applying 0 patches' "$out"; then
		epr "Patching stopped: $(grep -m1 -E '^SEVERE|^ERROR: Failed|Applying 0 patches' "$out")"
		rm -f "$2"
		rc=1
	fi
	rm -f "$out"
	return "$rc"
}
# Versions of APKMirror, newest first, one per version number; below $2 when it is given.
_xs_apkmirror_versions() {
	local -n _a=$1
	local below=${2:-} v
	[ -n "${_a[apkmirror_cf_dlurl]-}" ] && isoneof apkmirror_cf "${DL_SRCS[@]}" || return 0
	get_apkmirror_cf_resp "${_a[apkmirror_cf_dlurl]%/}" || return 0
	get_apkmirror_cf_vers | awk NF | sort -s -t- -k1,1Vr | awk -F- '!seen[$1]++' | while read -r v; do
		if [ -n "$below" ]; then
			[ "${v%%-*}" = "${below%%-*}" ] && continue
			[ "$(printf '%s\n' "${v%%-*}" "${below%%-*}" | sort -V | tail -1)" = "${below%%-*}" ] || continue
		fi
		echo "$v"
	done
}

# Tries one version (args of build_rv); true when an APK of the app was built.
_xs_try() {
	local v=$1 before after f
	args[version]=$v
	before=$(find "$BUILD_DIR" -maxdepth 1 -name "${_xs_app}-${_xs_brand}-*" 2>/dev/null | wc -l)
	_jhc_build_rv "$(declare -p args)"
	after=$(find "$BUILD_DIR" -maxdepth 1 -name "${_xs_app}-${_xs_brand}-*" 2>/dev/null | wc -l)
	if [ "$after" -gt "$before" ]; then
		# Only the version number: youtube-...-v21.49.127-SECONDARY-arm64-v8a.apk -> ...-v21.49.127-arm64-v8a.apk
		for f in "$BUILD_DIR/${_xs_app}-${_xs_brand}-"*; do
			[[ $f =~ ^(.*-v[0-9][0-9.]*)-[A-Z][A-Z0-9]*(-.*)$ ]] && mv -f "$f" "${BASH_REMATCH[1]}${BASH_REMATCH[2]}"
		done
		[ -f build.md ] && sed -i -E "s/^(${_xs_table}: [0-9][0-9.]*)-[A-Z][A-Z0-9]*  \$/\1  /" build.md
		return 0
	fi
	# The build log names the version that was built only.
	[ -f build.md ] && sed -i "/^${_xs_table}: ${v//./\\.}  \$/d" build.md
	return 1
}

build_rv() {
	eval "declare -A args=${1#*=}"
	if [ "${args[version]}" != latest ]; then
		_jhc_build_rv "$1"
		return
	fi
	_xs_table=${args[table]}
	_xs_app=${args[app_name],,}
	_xs_app=${_xs_app// /-}
	_xs_brand=${args[rv_brand],,}
	_xs_brand=${_xs_brand// /-}
	local max=${XS_MAX_VERSIONS:-5} tried=() gp="" v

	local pkg=${args[googleplay_dlurl]-} code name lowest
	if [ -n "$pkg" ] && isoneof googleplay "${DL_SRCS[@]}" && get_googleplay_resp "$pkg"; then
		gp=$__GP_VER__
		pr "Building '${_xs_table}' from ${gp}, the version Google Play serves"
		tried+=("$gp")
		_xs_try "$gp" && return 0
		wpr "'${_xs_table}' was not built from ${gp}, trying lower versions"
		# Older versions from Google Play, by the version codes it served before (versions.txt).
		while read -r code name; do
			[ -n "$code" ] || continue
			[ ${#tried[@]} -ge "$max" ] && break
			if ! googleplay_use_version "$pkg" "$code" "$name"; then
				# Google Play failed: APKMirror at once, from this version down.
				wpr "Google Play failed for ${name}, using APKMirror"
				break
			fi
			tried+=("$name")
			_xs_try "$name" && return 0
			wpr "'${_xs_table}' was not built from ${name}, trying the next lower version"
		done < <(googleplay_older_versions "$pkg" "$gp")
	fi

	# Then APKMirror (Google Play failed or has no lower version), below the lowest version tried.
	lowest=""
	[ ${#tried[@]} -gt 0 ] && lowest=${tried[${#tried[@]}-1]}
	for v in $(_xs_apkmirror_versions args "$lowest"); do
		[ ${#tried[@]} -ge "$max" ] && break
		pr "Building '${_xs_table}' from ${v} (APKMirror)"
		tried+=("$v")
		_xs_try "$v" && return 0
		wpr "'${_xs_table}' was not built from ${v}, trying the next lower version"
	done
	epr "'${_xs_table}' was not built from any of: ${tried[*]:-no version found}"
	return 0
}
