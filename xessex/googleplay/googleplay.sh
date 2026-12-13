#!/usr/bin/env bash
# Google Play download source, with xessex/googleplay/ggplay_dl.py (from FiorenMas, rewritten from
# Aurora Store, device profile of a Pixel 9a arm64). It signs in with the own Google account of the
# secrets GP_EMAIL and GP_AAS_TOKEN; without them Google Play is skipped.
# In the config: googleplay-dlurl = "<package name>". It comes before the other sources.
#
# Google Play names only the version it serves now, but delivers older ones by their version code,
# as Aurora Store does. The versions it served are kept in xessex/googleplay/versions.txt
# ("<package> <version code> <version name>"): each build adds the version it got (seen.txt in the
# temp folder, joined to versions.txt by the release job), and xessex/fallback.sh takes the older
# ones from there when the patches fail on the newest.
# The original Google signature of the downloaded base APK is checked like any other download.

_GP_DIR="${TEMP_DIR:-temp}/googleplay"
_GP_VERSIONS="${CWD:-$(pwd)}/xessex/googleplay/versions.txt"

# Downloads the package, or one version code of it, to $_GP_DIR/<package>.zip and .json.
_gp_fetch() {
	local pkg=$1 code=${2:-} zip="$_GP_DIR/$1.zip" json="$_GP_DIR/$1.json" log="$_GP_DIR/$1.log" out attempt
	local args=("$pkg" "$zip")
	if [ -z "${GP_EMAIL:-}" ] || [ -z "${GP_AAS_TOKEN:-}" ]; then
		wpr "No Google account (secrets GP_EMAIL and GP_AAS_TOKEN): Google Play skipped"
		return 1
	fi
	[ -n "$code" ] && args+=(--version-code "$code")
	mkdir -p "$_GP_DIR"
	# Google Play failed before in this build: the next source at once, without trying it again.
	if [ -f "$_GP_DIR/failed" ]; then
		wpr "Google Play failed before in this build: skipped"
		return 1
	fi
	rm -f "$zip" "$json"
	for attempt in 1 2 3; do
		# With GP_EMAIL and GP_AAS_TOKEN (secrets), all downloads of the build share one session.
		# At most 5 minutes in all (ggplay_dl.py stops a download that sends nothing for 30 s).
		if out=$(GP_SESSION_CACHE="$_GP_DIR/session.json" timeout -k 5 300 \
			"${GP_PYTHON:-python3}" "${CWD:-$(pwd)}/xessex/googleplay/ggplay_dl.py" "${args[@]}" 2>"$log"); then
			grep '^{' <<<"$out" | tail -1 >"$json"
			if [ "$(jq -r '.success // false' "$json")" = true ]; then
				# The parts Google Play delivered for the device profile.
				grep -E 'own Google account|session of this build|versionCode=|Split APK|Downloaded (base|split|config)|Downloading split' "$log" | sed 's/^/  /' >&2 || :
				return 0
			fi
		fi
		wpr "Google Play attempt $attempt/3 failed for $pkg${code:+ ($code)}:"
		tail -5 "$log" >&2
		# The session of the build may have expired: the next attempt signs in again.
		rm -f "$zip" "$json" "$_GP_DIR/session.json"
		sleep 2
	done
	wpr "Google Play failed 3 times: APKMirror from now on in this build"
	touch "$_GP_DIR/failed"
	return 1
}

get_googleplay_resp() {
	__GP_PKG__=$1
	local json="$_GP_DIR/$1.json"
	if [ ! -s "$json" ] || [ ! -s "$_GP_DIR/$1.zip" ]; then
		pr "Downloading '$1' from Google Play"
		_gp_fetch "$1" || return 1
		# The version served now, for versions.txt.
		jq -r '"\(.package) \(.versionCode) \(.versionName)"' "$json" >>"$_GP_DIR/seen.txt"
	fi
	__GP_VER__=$(jq -r '.versionName // empty' "$json")
	[ -n "$__GP_VER__" ] || return 1
	pr "Google Play has $1 $__GP_VER__"
	# A new version reaches devices step by step, and every build is a new device: Google Play can serve
	# a lower version than it served before. The highest version code it served is taken instead, so a
	# release never goes back. Versions of a beta (a name with -BETA) are left out.
	local served best
	served=$(jq -r '.versionCode // 0' "$json")
	best=$(googleplay_newest_version "$1")
	if [ -n "$best" ] && [ "${best%% *}" -gt "$served" ]; then
		pr "Google Play served $1 ${best#* } (${best%% *}) before, taking it"
		googleplay_use_version "$1" "${best%% *}" "${best#* }" || wpr "Google Play failed for ${best#* }, keeping $__GP_VER__"
	fi
}

# The highest version code Google Play served for the package, without betas: "<code> <name>".
googleplay_newest_version() {
	{
		[ -f "$_GP_VERSIONS" ] && cat "$_GP_VERSIONS"
		[ -f "$_GP_DIR/seen.txt" ] && cat "$_GP_DIR/seen.txt"
	} | awk -v p="$1" '$1 == p && NF >= 3 { n = $3; sub(/-.*/, "", n); if ($3 ~ /-BETA$/) beta[n] = 1; v[$2] = $3 }
		END { for (c in v) { n = v[c]; sub(/-.*/, "", n); if (!(n in beta)) print c, v[c] } }' | sort -k1,1nr | head -1
}

# Older versions Google Play served, newest first: "<version code> <version name>", below $2.
googleplay_older_versions() {
	local pkg=$1 below=$2
	{
		[ -f "$_GP_VERSIONS" ] && cat "$_GP_VERSIONS"
		[ -f "$_GP_DIR/seen.txt" ] && cat "$_GP_DIR/seen.txt"
	} | awk -v p="$pkg" '$1 == p && NF >= 3 { print $2, $3 }' | sort -u | sort -k2,2Vr | awk '!seen[$2]++' |
		while read -r code name; do
			[ "$name" = "$below" ] && continue
			[ "$(printf '%s\n' "$name" "$below" | sort -V | tail -1)" = "$below" ] && echo "$code $name"
		done
}

# Makes an older version the one get_googleplay_resp and dl_googleplay give.
googleplay_use_version() {
	local pkg=$1 code=$2 name=$3 json="$_GP_DIR/$1.json"
	pr "Downloading '$pkg' $name ($code) from Google Play"
	_gp_fetch "$pkg" "$code" || return 1
	jq --arg n "$name" '.versionName = $n' "$json" >"$json.tmp" && mv -f "$json.tmp" "$json"
	__GP_PKG__=$pkg
	__GP_VER__=$name
}

get_googleplay_pkg_name() { echo "$__GP_PKG__"; }
get_googleplay_vers() { echo "$__GP_VER__"; }

dl_googleplay() {
	local version=$2 output=$3
	local zip="$_GP_DIR/$__GP_PKG__.zip" json="$_GP_DIR/$__GP_PKG__.json"
	# APKMirror and the patches can add a suffix to the version name, such as 21.49.127-SECONDARY.
	if [ "${version%%-*}" != "${__GP_VER__%%-*}" ]; then
		wpr "Google Play has $__GP_PKG__ $__GP_VER__, not $version: using the next source"
		return 1
	fi
	if [ "$(jq -r '.isSplit // false' "$json")" = true ]; then
		cp -f "$zip" "${output}.apkm"
		merge_splits "${output}.apkm" "$output"
	else
		cp -f "$zip" "$output"
	fi
}
