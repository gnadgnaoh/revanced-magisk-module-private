# Xessex APK builds (private)

Builds YouTube, YouTube Music and Google Photos APKs with the Xessex patches
(`gnadgnaoh/morphe-patches-private`) and De-Vanced, and releases them in this private
repository for Obtainium. This file is written so any person or AI tool can maintain the repo.

## Layout

Everything of Xessex is in `xessex/`. All other files are the files of
`j-hc/revanced-magisk-module`, unchanged, so they can be synced without conflicts.

- `config.toml` – the apps. YouTube and Music: `version = "latest"`, see `fallback.sh`. Google Photos
  (De-Vanced patches): `version = "experimental"`, the newest version the patches support.
  `googleplay-dlurl` (package name) comes before `apkmirror_cf-dlurl`.
- `patches-*.mpp` – exactly one Xessex patches file; `check.yml` replaces it with a new release.
- `cf_bypass.sh` – APKMirror through FlareSolverr, then CloudflareBypassForScraping. Downloads send
  the page as referer, are checked to be archives, and are retried with a new challenge.
- `googleplay/` – Google Play downloads (`ggplay_dl.py` from FiorenMas, rewritten from Aurora Store,
  anonymous Aurora dispenser accounts, device profile of a Pixel 9a arm64), through Cloudflare WARP
  (usque, started in `build.yml`), because the dispenser blocks the IPs of GitHub. Used when Google
  Play serves the version that is built; otherwise APKMirror is used. The Google signature is checked.
- `fallback.sh` – `version = "latest"`: the version Google Play serves (or the newest of APKMirror
  when Google Play fails), patched with `-f`; when the patches fail on it, the next lower version from
  APKMirror, up to 5 versions. Patching fails when a patch fails or no patch is applied.
- `hooks.sh` – appended to `utils.sh` at build time, to load the files above. `APK_SOURCE` (`build.yml`,
  input `source` of a manual build): `both` (default), `googleplay` or `apkmirror`.
- `sync-upstream.sh` – takes the files of j-hc (see below). `upstream-commit` is the last synced commit.

## Workflows (`.github/workflows/`, never synced)

- `check.yml` – daily 03:17 UTC, or manually. Looks for a new `.mpp` release of the patches
  repository (needs the secret `PATCHES_TOKEN`, Contents: Read on it) and a new De-Vanced release.
  Calls `build.yml` only when anything is new.
- `sync-upstream.yml` – daily 04:47 UTC, or manually. Compares with j-hc and calls `build.yml`
  with `sync` only when j-hc changed. Separate from `check.yml`, so a broken upstream never holds
  new patches back.
- `build.yml` – one runner: it is set up once (j-hc when asked with `sync`, WARP, FlareSolverr,
  CloudflareBypassForScraping), then the apps are built at the same time, each by its own `build.sh`
  in its own copy of the repository (only that app enabled), tried up to 3 times, without building
  the others again. Only when every app was built: the j-hc files are committed, and a release is made
  when an app version or the patches changed. A release always holds all apps; the last 3 are kept.

## Sync with j-hc

`xessex/sync-upstream.sh [URL] [branch]` replaces every file of upstream and deletes the files
upstream deleted, except `.github/`, `xessex/` and the keystores (a new key would change the
signature of the APKs, and Obtainium could not update the installed apps). No merge, so no conflict.
If upstream changes break the build, nothing is committed or released and GitHub emails the owner.
