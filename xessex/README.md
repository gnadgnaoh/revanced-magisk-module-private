# Xessex APK builds (private)

Builds YouTube, YouTube Music and Google Photos APKs with the Xessex patches
(`gnadgnaoh/morphe-patches-private`), and releases them in this private
repository for Obtainium. This file is written so any person or AI tool can maintain the repo.

## Layout

Everything of Xessex is in `xessex/`. All other files are the files of
`j-hc/revanced-magisk-module`, unchanged, so they can be synced without conflicts.

- `config.toml` – the apps, all with `version = "latest"`, see `fallback.sh`.
  `googleplay-dlurl` (package name) comes before `apkmirror_cf-dlurl`.
- `patches-*.mpp` – exactly one Xessex patches file; `check.yml` replaces it with a new release.
- `cf_bypass.sh` – APKMirror through FlareSolverr, written after the build logs: one browser session,
  warmed up by `build.yml`; pages are fetched with the cookies of the last challenge, and FlareSolverr
  is asked only when Cloudflare asks again; downloads are checked to be archives and retried with a
  new challenge. CloudflareBypassForScraping was dropped: every download with its cookies was blocked.
- `googleplay/` – Google Play downloads (`ggplay_dl.py` from FiorenMas, rewritten from Aurora Store,
  anonymous Aurora dispenser accounts, device profile of a Pixel 9a arm64, at 560 dpi), through Cloudflare WARP
  (usque, started in `build.yml`), because the dispenser blocks the IPs of GitHub. Older versions are
  downloaded by version code (`--version-code`), as Aurora Store does. The Google signature is checked.
- `fallback.sh` – `version = "latest"`, for every app: the version Google Play serves, patched with
  `-f`. Patching stops at the first failed patch (or when no patch is applied), and the next lower
  version is patched at once: first from Google Play, by the version codes it served before
  (`googleplay/versions.txt`, kept by the release job), then from APKMirror (Cloudflare) only when
  Google Play has no lower one or fails. Up to 5 versions. A suffix such as `-SECONDARY` is left out of
  the APK names and notes.
- `hooks.sh` – appended to `utils.sh` at build time, to load the files above. `APK_SOURCE` (`build.yml`,
  input `source` of a manual build): `both` (default), `googleplay` or `apkmirror`.
- `sync-upstream.sh` – takes the files of j-hc (see below). `upstream-commit` is the last synced commit.

## Workflows (`.github/workflows/`, never synced)

- `check.yml` – every hour at :17, or manually. Looks for a new `.mpp` release of the patches
  repository (needs the secret `PATCHES_TOKEN`, Contents: Read on it).
  Calls `build.yml` only when anything is new.
- `sync-upstream.yml` – daily 04:47 UTC, or manually. Compares with j-hc and calls `build.yml`
  with `sync` only when j-hc changed. Separate from `check.yml`, so a broken upstream never holds
  new patches back.
- `build.yml` – a prepare job takes j-hc when asked (`sync`) and lists the apps; then one build job
  per app, at the same time on their own runners (only that app enabled), tried up to 3 times; then,
  only when every app was built, the release job commits the j-hc files and releases when an app
  version or the patches changed. A release always holds all apps; the last 3 are kept.

## Sync with j-hc

`xessex/sync-upstream.sh [URL] [branch]` replaces every file of upstream and deletes the files
upstream deleted, except `.github/`, `xessex/` and the keystores (a new key would change the
signature of the APKs, and Obtainium could not update the installed apps). No merge, so no conflict.
If upstream changes break the build, nothing is committed or released and GitHub emails the owner.

## Own Google account for Google Play (optional)

With the secrets `GP_EMAIL` (the address) and `GP_AAS_TOKEN` (its AAS token, `aas_et/...`),
`googleplay/ggplay_dl.py` signs in with that account instead of the anonymous Aurora accounts:
one device per build, kept in `temp/googleplay/session.json` for all downloads of the build.
If signing in fails, it uses an Aurora account. To get the AAS token, on an own computer:

1. Open https://accounts.google.com/EmbeddedSetup, sign in and accept. In the developer tools
   (Application → Cookies → accounts.google.com) copy the value of the cookie `oauth_token`.
2. Turn it into the AAS token, either:
   - on GitHub: add the secrets `GP_EMAIL` and `GP_OAUTH_TOKEN`, run the workflow
     "Get Google Play token" (`google-token.yml`) within a few minutes, and download the artifact
     `aas-token`; or
   - on an own computer: `pip install gpsoauth`, then
     `python3 -c "import gpsoauth; print(gpsoauth.exchange_token('EMAIL', 'OAUTH_TOKEN', '0123456789abcdef')['Token'])"`
3. Add the `aas_et/...` value as the secret `GP_AAS_TOKEN`. Never put it in a file or a chat.
   Then delete the artifact `aas-token` and the secret `GP_OAUTH_TOKEN`.
