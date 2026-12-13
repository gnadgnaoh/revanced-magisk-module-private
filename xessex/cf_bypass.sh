#!/usr/bin/env bash
# APKMirror through Cloudflare with FlareSolverr, written after the logs of the builds:
# - The cookies of a challenge FlareSolverr solved download the APKs (with its user agent), so they
#   are also used for the pages; FlareSolverr is asked only when Cloudflare asks again.
# - FlareSolverr is started here the first time a page needs it (only after Google Play failed),
#   and keeps one browser (session "rvmm"); the first challenge of a new browser can take more than
#   60 seconds, so a challenge waits up to 90 seconds and is tried 3 times.
# - CloudflareBypassForScraping is not used: it fetched pages, but every download with its cookies
#   was blocked.
user_agent='Mozilla/5.0 (Android 16; Mobile; rv:146.0) Gecko/146.0 Firefox/146.0'
FS_COOKIES=""
_FS_URL='http://localhost:8191/v1'
_FS_SESSION=rvmm

# Pages are fetched in subshells ($(req url -)), so the cookies and user agent are kept in files.
_CF_STATE_DIR="${TEMP_DIR:-temp}/cf-state"
mkdir -p "$_CF_STATE_DIR"
_cf_save_session() {
	printf '%s' "$FS_COOKIES" >"$_CF_STATE_DIR/cookies"
	printf '%s' "$user_agent" >"$_CF_STATE_DIR/user_agent"
}
_cf_load_session() {
	[ -f "$_CF_STATE_DIR/cookies" ] && FS_COOKIES=$(cat "$_CF_STATE_DIR/cookies")
	if [ -s "$_CF_STATE_DIR/user_agent" ]; then user_agent=$(cat "$_CF_STATE_DIR/user_agent"); fi
}

_fs_cmd() { curl -s --max-time 150 -X POST "$_FS_URL" -H 'Content-Type: application/json' -d "$1"; }

# Starts FlareSolverr (Docker) when it is not running yet.
_fs_start() {
	local i
	curl -s --max-time 5 "${_FS_URL%/v1}/" >/dev/null 2>&1 && return 0
	if ! docker ps -aq -f name=^flaresolverr$ | grep -q .; then
		pr "Starting FlareSolverr for APKMirror"
		for i in 1 2 3; do docker pull -q ghcr.io/flaresolverr/flaresolverr:latest >/dev/null && break; sleep 10; done
		docker run -d --name flaresolverr -p 8191:8191 ghcr.io/flaresolverr/flaresolverr:latest >/dev/null || return 1
	fi
	for i in $(seq 1 45); do
		if curl -s --max-time 5 "${_FS_URL%/v1}/" >/dev/null 2>&1; then
			_fs_cmd "{\"cmd\":\"sessions.create\",\"session\":\"$_FS_SESSION\"}" >/dev/null || :
			return 0
		fi
		sleep 2
	done
	epr "FlareSolverr did not start"
	return 1
}

# Solves the page with FlareSolverr: html, FS_COOKIES and user_agent.
_fs_get() {
	local url=$1 attempt response status
	_fs_start || return 1
	for attempt in 1 2 3; do
		response=$(_fs_cmd "$(jq -nc --arg url "$url" --arg s "$_FS_SESSION" \
			'{cmd: "request.get", url: $url, session: $s, maxTimeout: 90000}')")
		status=$(jq -r '.status // empty' <<<"$response" 2>/dev/null)
		if [ "$status" = ok ]; then
			html=$(jq -r '.solution.response // empty' <<<"$response")
			FS_COOKIES=$(jq -r '[.solution.cookies[] | .name + "=" + .value] | join("; ")' <<<"$response")
			user_agent=$(jq -r '.solution.userAgent // empty' <<<"$response")
			_cf_save_session
			return 0
		fi
		wpr "FlareSolverr attempt $attempt/3 failed ($(jq -r '.message // "no answer"' <<<"$response" 2>/dev/null)): $url"
		# A new browser for the next attempt.
		_fs_cmd "{\"cmd\":\"sessions.destroy\",\"session\":\"$_FS_SESSION\"}" >/dev/null || :
		_fs_cmd "{\"cmd\":\"sessions.create\",\"session\":\"$_FS_SESSION\"}" >/dev/null || :
		sleep 5
	done
	epr "FlareSolverr failed 3 times: $url"
	return 1
}

# Fetches the page with the cookies of the last challenge; fails when Cloudflare asks again.
_cf_direct() {
	local url=$1 file code
	_cf_load_session
	[ -n "$FS_COOKIES" ] || return 1
	file=$(mktemp)
	code=$(curl -sL --compressed --max-time 60 -o "$file" -w '%{http_code}' \
		-H "User-Agent: $user_agent" -H "Cookie: $FS_COOKIES" \
		-H 'Accept: text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8' \
		-H 'Accept-Language: en-US,en;q=0.9' "$url") || code=000
	if [ "$code" = 200 ] && ! grep -qiE '<title>(Just a moment|Attention Required)' "$file"; then
		html=$(cat "$file")
		rm -f "$file"
		[ -n "$html" ]
		return
	fi
	rm -f "$file"
	return 1
}

_cf_get() { _cf_direct "$1" || _fs_get "$1"; }

_cf_is_archive() {
	# APK and APKM files are ZIP archives; Cloudflare answers with an HTML page instead.
	[ -s "$1" ] && [ "$(head -c 2 "$1")" = "PK" ]
}

cf_req() {
	local url=$1 op=$2
	if [ "$op" = "-" ]; then
		local html=""
		_cf_get "$url" || return 1
		# The page a download link was taken from is the referer of the download.
		printf '%s' "$url" >"$_CF_STATE_DIR/last_page"
		printf '%s' "$html"
		return 0
	fi
	if [ -f "$op" ]; then return 0; fi
	local referer="" dlp attempt
	[ -f "$_CF_STATE_DIR/last_page" ] && referer=$(cat "$_CF_STATE_DIR/last_page")
	dlp="$(dirname "$op")/tmp.$(basename "$op")"
	for attempt in 1 2 3; do
		_cf_load_session
		local args=(--header="User-Agent: $user_agent" --header="Accept: */*")
		[ -n "$FS_COOKIES" ] && args+=(--header "Cookie: $FS_COOKIES")
		[ -n "$referer" ] && args+=(--referer="$referer")
		rm -f "$dlp"
		if wget -nv -O "$dlp" "${args[@]}" --timeout=120 "$url" && _cf_is_archive "$dlp"; then
			mv -f "$dlp" "$op"
			return 0
		fi
		rm -f "$dlp"
		[ "$attempt" = 3 ] && break
		wpr "Download attempt $attempt/3 failed or was blocked by Cloudflare, solving the page again: $url"
		# A new challenge gives new cookies, and the page a new download link.
		if [ -n "$referer" ]; then
			local html="" fresh
			if _fs_get "$referer"; then
				fresh=$($HTMLQ --base https://www.apkmirror.com --attribute href "span > a[rel = nofollow]" <<<"$html" | head -1)
				[ -n "$fresh" ] && url=$fresh
			fi
		fi
		sleep 5
	done
	epr "cf_req download failed: $url"
	return 1
}

_cf_with_req() {
	local _orig_req
	_orig_req="$(declare -f req)"
	req() { cf_req "$@"; }
	"$@"
	local rc=$?
	unset -f req
	[ -n "$_orig_req" ] && eval "$_orig_req"
	return $rc
}

get_apkmirror_cf_resp()     { _cf_with_req get_apkmirror_resp "$@"; }
get_apkmirror_cf_pkg_name() { get_apkmirror_pkg_name "$@"; }   # thuần parse, không request
get_apkmirror_cf_vers()     { _cf_with_req get_apkmirror_vers "$@"; }
dl_apkmirror_cf()           { _cf_with_req dl_apkmirror "$@"; }
