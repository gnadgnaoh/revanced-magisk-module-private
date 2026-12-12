
# ---- Xessex: appended to utils.sh at build time by .github/workflows/build.yml ----
# utils.sh stays the file of j-hc, so xessex/sync-upstream.sh can take it as it is.
# APKMirror through FlareSolverr/CloudflareBypassForScraping, and Google Play before every other source.
. "${CWD:-$(pwd)}/xessex/cf_bypass.sh"
DL_SRCS+=("apkmirror_cf")
. "${CWD:-$(pwd)}/xessex/googleplay/googleplay.sh"
if [ "${GOOGLEPLAY_ONLY:-false}" = true ]; then
	# While Google Play is being fixed: no other source, so a failure shows in the build.
	DL_SRCS=("googleplay")
else
	DL_SRCS=("googleplay" "${DL_SRCS[@]}")
fi
