#!/usr/bin/env bash
# Version fallback, joined to utils.sh with xessex/hooks.sh (utils.sh stays the file of j-hc).
#
# An app with version = "latest" is built from the newest version, and when the patches fail on it,
# from the next lower version, and so on: up to XS_MAX_VERSIONS versions (5).
# The newest version is the one Google Play serves when Google Play works, so the app follows the
# Play Store; the lower versions come from APKMirror. The patches are applied with -f (force),
# so a version the patches do not list is still patched.
# Other version modes (auto, experimental, a version) build as j-hc does.
#
# Patching counts as failed when a patch fails (SEVERE) or when no patch is applied, which happens
# when the patches do not take the version of the APK; the APK is then not kept.

eval "_jhc_$(declare -f patch_apk)"
eval "_jhc_$(declare -f build_rv)"

patch_apk() {
	local out rc
	out=$(mktemp -p "$TEMP_DIR")
	_jhc_patch_apk "$@" 2>&1 | tee "$out"
	rc=${PIPESTATUS[0]}
	if [ "$rc" = 0 ] && grep -qE '^SEVERE|Applying 0 patches' "$out"; then
		epr "Patching failed: $(grep -m1 -E '^SEVERE|Applying 0 patches' "$out")"
		rm -f "$2"
		rc=1
	fi
	rm -f "$out"
	return "$rc"
}

# Versions to try, newest first, one per version number (21.49.127 and 21.49.127-SECONDARY are one).
_xs_versions() {
	local -n _a=$1
	local vers=() v gp=""
	if [ -n "${_a[googleplay_dlurl]-}" ] && isoneof googleplay "${DL_SRCS[@]}" &&
		get_googleplay_resp "${_a[googleplay_dlurl]}"; then
		gp=$__GP_VER__
		vers+=("$gp")
	fi
	if [ -n "${_a[apkmirror_cf_dlurl]-}" ] && isoneof apkmirror_cf "${DL_SRCS[@]}" &&
		get_apkmirror_cf_resp "${_a[apkmirror_cf_dlurl]%/}"; then
		while read -r v; do [ -n "$v" ] && vers+=("$v"); done < <(get_apkmirror_cf_vers)
	fi
	printf '%s\n' "${vers[@]}" | sort -s -t- -k1,1Vr | awk -F- 'NF && !seen[$1]++' | while read -r v; do
		# Nothing newer than Google Play.
		if [ -n "$gp" ] && [ "$(printf '%s\n' "${v%%-*}" "${gp%%-*}" | sort -V | tail -1)" != "${gp%%-*}" ]; then
			continue
		fi
		echo "$v"
	done | head -n "${XS_MAX_VERSIONS:-5}"
}

build_rv() {
	eval "declare -A args=${1#*=}"
	if [ "${args[version]}" != latest ]; then
		_jhc_build_rv "$1"
		return
	fi
	local table=${args[table]} app=${args[app_name],,} brand=${args[rv_brand],,}
	app=${app// /-}
	brand=${brand// /-}
	local list v before after
	list=$(_xs_versions args)
	if [ -z "$list" ]; then
		epr "No version of '${table}' found, not building it"
		return 0
	fi
	pr "Versions of '${table}' to try, newest first: $(paste -sd' ' <<<"$list")"
	for v in $list; do
		args[version]=$v
		before=$(find "$BUILD_DIR" -maxdepth 1 -name "${app}-${brand}-*" 2>/dev/null | wc -l)
		_jhc_build_rv "$(declare -p args)"
		after=$(find "$BUILD_DIR" -maxdepth 1 -name "${app}-${brand}-*" 2>/dev/null | wc -l)
		if [ "$after" -gt "$before" ]; then
			return 0
		fi
		# The build log names the version that was built only.
		[ -f build.md ] && sed -i "/^${table}: ${v//./\\.}  \$/d" build.md
		wpr "'${table}' was not built from ${v}, trying the next lower version"
	done
	epr "'${table}' was not built from any of: $(paste -sd' ' <<<"$list")"
	return 0
}
