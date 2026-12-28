# Xessex APK builds (private)

Builds YouTube, YouTube Music and Google Photos APKs with the Xessex patches
(`gnadgnaoh/morphe-patches-private`), and releases them in this private
repository for Obtainium. This file is written so any person or AI tool can maintain the repo.

## Layout

Everything of Xessex is in `xessex/`. All other files are the files of
`j-hc/revanced-magisk-module`, unchanged, so they can be synced without conflicts.

- `config.toml` – the apps, all with `version = "latest"`, see `fallback.sh`.
  `googleplay-dlurl` (package name) comes before `apkmirror_cf-dlurl`.
- `patches-file` – the name of the Xessex patches release asset (`patches-<version>.mpp`); `check.yml`
  updates it, `build.yml` downloads that file with `PATCHES_TOKEN` (the newest one if that release is
  gone). Only the name is committed, so the repository does not grow by a patches file per release.
- `cf_bypass.sh` – APKMirror through FlareSolverr, written after the build logs: one browser session,
  started (Docker) only the first time APKMirror is needed, i.e. after Google Play failed; pages are fetched with the cookies of the last challenge, and FlareSolverr
  is asked only when Cloudflare asks again; downloads are checked to be archives and retried with a
  new challenge. CloudflareBypassForScraping was dropped: every download with its cookies was blocked.
- `googleplay/` – Google Play downloads (`ggplay_dl.py` from FiorenMas, rewritten from Aurora Store),
  signed in with the own Google account (see below), device profile of the owner's phone (`googleplay/device.properties`, a Redmi exported
  by Aurora Store: Settings → Spoof → Export; replace the file to change it, then run "New Google Play
  device"), sent with only en_US and vi_VN and arm64-v8a.
  The splits are merged into one APK by APKEditor. Older versions are
  downloaded by version code (`--version-code`), as Aurora Store does. The Google signature is checked.
- `fallback.sh` – `version = "latest"`, for every app: the version Google Play serves, patched with
  `-f`. Patching stops at the first failed patch (or when no patch is applied), and the next lower
  version is patched at once: first from Google Play, by the version codes it served before
  (`googleplay/versions.txt`, kept by the release job), then from APKMirror (Cloudflare) when
  Google Play has no lower one, or at once when Google Play fails (sign-in, details or download); FlareSolverr
  is started only then. Up to 5 versions. A suffix such as `-SECONDARY` is left out of
  the APK names and notes.
- `hooks.sh` – appended to `utils.sh` at build time, to load the files above. `APK_SOURCE` (`build.yml`,
  input `source` of a manual build): `both` (default), `googleplay` or `apkmirror`.
- `sync-upstream.sh` – takes the files of j-hc (see below). `upstream-commit` is the last synced commit.

## Workflows (`.github/workflows/`, never synced)

- `check.yml` – every hour at :23 (dispatched by the Worker below), or manually. Looks for a new `.mpp` release of the patches
  repository (needs the secret `PATCHES_TOKEN`, Contents: Read on it).  Calls `build.yml` only when anything is new. Also checks when `PATCHES_TOKEN` and the Worker's
  token expire: warnings in the 14 days before, and the 09:23 UTC run fails (GitHub emails the owner)
  once a day until the token is renewed.
- `sync-upstream.yml` – daily 09:45 UTC (dispatched by the Worker below), or manually. Compares with j-hc and calls `build.yml`
  with `sync` only when j-hc changed. Separate from `check.yml`, so a broken upstream never holds
  new patches back.
- `build.yml` – a prepare job takes j-hc when asked (`sync`) and lists the apps; then one build job
  per app, at the same time on their own runners (only that app enabled), tried up to 3 times; then,
  only when every app was built, the release job commits the j-hc files and releases when an app
  version or the patches changed. A release always holds all apps; the last 3 are kept.

GitHub's own `schedule` events arrive rarely or not at all (a platform-wide problem since
November 2026, see github.com/orgs/community/discussions/212128). The real clock is a Cloudflare
Worker `gh-dispatch` (Cron Triggers `23 * * * *`, `45 9 * * *`, `5 */6 * * *`) that calls
`POST /repos/gnadgnaoh/<repo>/actions/workflows/<file>/dispatches` with `{"ref":"main"}` for
`check.yml`, `sync-upstream.yml` and the patches repository's `check.yml`. Its secret
`GITHUB_TOKEN` is a fine-grained token with Actions: Read and write on both repositories; when
it expires, make a new one and replace the secret in the Worker (the Worker sends its expiry date to
`check.yml`, input `worker_token_expires`, which warns as above). The workflows have no `schedule`
of their own: if the Worker stops (token expired, Cloudflare account), nothing runs by itself
until it is fixed; a manual run still works. Keep the Worker's cron
strings equal to the keys of `JOBS` in its code (copy: `xessex/cf-worker.js`) when changing a time.

## Sync with j-hc

`xessex/sync-upstream.sh [URL] [branch]` replaces every file of upstream and deletes the files
upstream deleted, except `.github/`, `xessex/` and the keystores (a new key would change the
signature of the APKs, and Obtainium could not update the installed apps). No merge, so no conflict.
If upstream changes break the build, nothing is committed or released and GitHub emails the owner.

## Own Google account for Google Play

With the secrets `GP_EMAIL` (the address) and `GP_AAS_TOKEN` (its AAS token, `aas_et/...`),
`googleplay/ggplay_dl.py` signs in with that account (without them Google Play is skipped):
on one fixed device, `googleplay/device.json`
(as Aurora Store uses one phone), so Google Play serves every build and check the same version and the
account does not get a new device per run. The workflow "New Google Play device" (`google-device.yml`)
registers it; run it again when a build log says "The fixed device failed" (that run then uses a new
device of its own). The session is kept in `temp/googleplay/session.json` for all downloads of the build.
The version Google Play serves to that device is built, as a phone would get it (a version code
served to another device can be refused with AppNotSupported).
If signing in fails, APKMirror is used. `check.yml` also asks Google Play every hour for new app
versions with it. To get the AAS token:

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

## Secrets (Settings → Secrets and variables → Actions)

| Secret | Used by | What |
|---|---|---|
| `PATCHES_TOKEN` | `check.yml`, `build.yml` | GitHub token, Contents: Read on `morphe-patches-private` (patches and `.mpp`). Renew before it expires. |
| `GP_EMAIL` | `build.yml`, `check.yml`, `google-token.yml` | Address of the Google account. |
| `GP_AAS_TOKEN` | `build.yml`, `check.yml` | `aas_et/...` of that account (see above). |
| `GP_OAUTH_TOKEN` | `google-token.yml` only | Temporary; delete it after getting the AAS token. |

## Apps and releases

| Section of `config.toml` | Package after patching | Release asset |
|---|---|---|
| `YouTube-Xessex` | `app.morphe.android.youtube` | `youtube-xessex-morphe-v<ver>-arm64-v8a.apk` |
| `Music-Xessex` | `app.morphe.android.apps.youtube.music` | `music-xessex-morphe-v<ver>-arm64-v8a.apk` |
| `GooglePhotos` | `app.morphe.android.apps.photos` | `googlephotos-morphe-v<ver>-arm64-v8a.apk` |

All three need Morphe MicroG 8.0 or newer (`MorpheApp/MicroG-RE`, package `app.morphe.android.gms`);
MicroG 7 (`app.revanced.android.gms`) does not work with patches from 2026-12-28 on.
Music also needs PotHelper (`MorpheApp/PotHelper`) for PoToken; YouTube gets it from MicroG 8. Google Play delivers
the language splits `config.en` and `config.vi`, so the apps have English and Vietnamese.
Google Photos uses only `GmsCore support` and `Spoof features` (no settings screen).

Phones update with Obtainium: source GitHub, a token with Contents: Read on this repository
(set in Obtainium settings), and one app per asset with the filter `^youtube-xessex-.*\.apk$`,
`^music-xessex-.*\.apk$` or `^googlephotos-.*\.apk$`.

## When something breaks

Nothing needs manual work while these hold; check these first:

- Google Play skipped ("No Google account" / "Signing in to Google Play failed" in the build log):
  the AAS token is revoked (password changed, account security check). Get a new one (above).
  Builds still work from APKMirror meanwhile.
- `check.yml` fails at the patches step: `PATCHES_TOKEN` expired.
- A patch fails on a new app version: `fallback.sh` builds the next lower version, so the release
  keeps working; fix the patch in the patches repository and the next check takes it.
- Photos logs out after a force close again: the login patch of the patches repository
  (`googlephotos/misc/login`) relies on obfuscated method names; check them on the new version.
- Crashes about missing resources or native libraries: the split merge (`merge_splits`, the split
  entries in `ggplay_dl.py` must end in `.apk`).
- "The job was not started because recent account payments have failed or your spending limit needs to be
  increased" on every run: the free Actions minutes of the month are used up (24 December 2026). Builds
  start again by themselves when the month of the account restarts, or after raising the spending limit
  (GitHub Settings → Billing). The hourly check alone costs about 720 minutes a month; every 3 hours
  (`23 */3 * * *`, in the Worker's cron triggers and in `JOBS`; it must keep the 09:23 run) costs about 240.
