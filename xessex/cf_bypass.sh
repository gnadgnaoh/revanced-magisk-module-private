#!/usr/bin/env bash
if [ -z "${cf_user_agent:-}" ]; then
	cf_user_agent=$(wget -qO- https://www.whatismybrowser.com/guides/the-latest-user-agent/firefox 2>/dev/null \
		| tr '\n' ' ' | sed 's#</tr>#\n#g' \
		| grep 'Firefox (Standard)' \
		| sed -n 's/.*<span class="code">\([^<]*Android[^<]*\)<\/span>.*/\1/p') || cf_user_agent=
	[ -z "$cf_user_agent" ] && cf_user_agent='Mozilla/5.0 (Android 16; Mobile; rv:146.0) Gecko/146.0 Firefox/146.0'
fi
user_agent="$cf_user_agent"
FS_COOKIES="${FS_COOKIES:-}"

# Pages are fetched in subshells ($(req url -)), so what they learn is kept in files:
# whether FlareSolverr failed, and the cookies and user agent of the last solved challenge.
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

green_log()  { pr "$1"; }
red_log()    { epr "$1"; }
yellow_log() { wpr "$1"; }

# One FlareSolverr session for the build: the browser stays open, so a challenge after the first is fast.
_fs_session() {
	if [ ! -s "$_CF_STATE_DIR/fs_session" ]; then
		curl -s --max-time 60 -X POST 'http://localhost:8191/v1' -H 'Content-Type: application/json' \
			-d '{"cmd":"sessions.create","session":"rvmm"}' >/dev/null 2>&1 || return 0
		printf 'rvmm' >"$_CF_STATE_DIR/fs_session"
	fi
	cat "$_CF_STATE_DIR/fs_session"
}

_fs_get() {
	local url=$1
	local max_retries=3
	local attempt session
	session=$(_fs_session)
	for attempt in $(seq 1 $max_retries); do
		local response request
		request=$(jq -nc --arg url "$url" --arg session "$session" \
			'{cmd: "request.get", url: $url, maxTimeout: 120000} + (if $session != "" then {session: $session} else {} end)')
		response=$(curl -s --max-time 150 -X POST 'http://localhost:8191/v1' \
			-H 'Content-Type: application/json' -d "$request")
		local status
		status=$(echo "$response" | jq -r '.status // empty' 2>/dev/null)
		if [[ "$status" == "ok" ]]; then
			html=$(echo "$response" | jq -r '.solution.response // empty')
			export FS_COOKIES
			FS_COOKIES=$(echo "$response" | jq -r '[.solution.cookies[] | .name + "=" + .value] | join("; ")')
			user_agent=$(echo "$response" | jq -r '.solution.userAgent // empty')
			_cf_save_session
			return 0
		fi
		local reason
		reason=$(echo "$response" | jq -r '.message // empty' 2>/dev/null)
		[ -z "$reason" ] && reason="no response"
		yellow_log "[!] FlareSolverr attempt $attempt/$max_retries failed ($reason): $url"
		# A session that is stuck is dropped; the next attempt opens a new browser.
		if [ -n "$session" ]; then
			curl -s --max-time 30 -X POST 'http://localhost:8191/v1' -H 'Content-Type: application/json' \
				-d "{\"cmd\":\"sessions.destroy\",\"session\":\"$session\"}" >/dev/null 2>&1 || :
			rm -f "$_CF_STATE_DIR/fs_session"
			session=$(_fs_session)
		fi
		sleep 5
	done
	red_log "[-] FlareSolverr failed after $max_retries attempts: $url"
	return 1
}

_cfb_get() {
	local url=$1
	local max_retries=3
	local attempt
	for attempt in $(seq 1 $max_retries); do
		local response_file
		rm -f /tmp/cfb_response_headers.txt
		response_file=$(mktemp)
		local http_code
		http_code=$(curl -s -o "$response_file" -w '%{http_code}' \
			-D /tmp/cfb_response_headers.txt \
			-G --data-urlencode "url=$url" \
			--max-time 120 \
			"http://localhost:8000/html")
		if [[ "$http_code" == "200" ]]; then
			html=$(cat "$response_file")
			if [[ -n "$html" ]]; then
				export FS_COOKIES
				FS_COOKIES=$(grep -i '^x-cf-bypasser-cookies:' /tmp/cfb_response_headers.txt 2>/dev/null | cut -d':' -f2- | xargs)
				local cfb_ua
				cfb_ua=$(grep -i '^x-cf-bypasser-user-agent:' /tmp/cfb_response_headers.txt 2>/dev/null | cut -d':' -f2- | xargs)
				[[ -n "$cfb_ua" ]] && user_agent="$cfb_ua"
				_cf_save_session
				rm -f "$response_file" /tmp/cfb_response_headers.txt
				return 0
			fi
		else
			yellow_log "[!] CFB attempt $attempt/$max_retries: HTTP $http_code: $url"
		fi
	done
	return 1
}

# The cookies of a solved challenge are valid for a while: a page is first fetched with them,
# and the challenge is solved again only when Cloudflare asks for it.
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

rm -f "$_CF_STATE_DIR/fs_failed" "$_CF_STATE_DIR/fs_session"
_cf_get() {
	_cf_direct "$@" && return 0
	if [ ! -f "$_CF_STATE_DIR/fs_failed" ]; then
		_fs_get "$@" && return 0
		yellow_log "[!] FlareSolverr failed, using CFB for the rest of the build"
		: >"$_CF_STATE_DIR/fs_failed"
	fi
	_cfb_get "$@"
}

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
			if _cf_get "$referer"; then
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
