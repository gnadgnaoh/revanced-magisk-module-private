
# ---- Xessex: appended to utils.sh at build time by .github/workflows/build.yml ----
# utils.sh stays the file of j-hc, so xessex/sync-upstream.sh can take it as it is.
# APKMirror through FlareSolverr/CloudflareBypassForScraping, and Google Play before every other source.
. "${CWD:-$(pwd)}/xessex/cf_bypass.sh"
DL_SRCS+=("apkmirror_cf")
. "${CWD:-$(pwd)}/xessex/googleplay/googleplay.sh"
# APK_SOURCE (build.yml): googleplay, apkmirror or both (the default).
case "${APK_SOURCE:-both}" in
googleplay) DL_SRCS=("googleplay") ;;
apkmirror) ;;
*) DL_SRCS=("googleplay" "${DL_SRCS[@]}") ;;
esac
# version = "latest": the newest version, then lower ones when the patches fail on it.
. "${CWD:-$(pwd)}/xessex/fallback.sh"
