# Sonora — agent instructions

Flutter Android music app (“Paste. Download. Listen.”, GPL-3.0).
The user is non-technical and tasks arrive informally (often with
screenshots) via the private OC Console. Keep changes small, reuse
existing code/patterns first, and keep replies short (PR link +
changed files + ≤5-line summary; release **page** links, not direct
APK links).

## Commands (CI runs these; heavy builds belong in GitHub Actions)

- `flutter pub get`
- `flutter analyze` (blocking in CI — keep it clean)
- `flutter test` (blocking in CI)
- `flutter build apk --release --build-number=<CI run number>`

Toolchain: Flutter 3.50.2 stable, JDK 17, Android SDK 37.

## Build / release rules (do not reinvent)

- **Stable signing from GitHub secrets**: `KEYSTORE_BASE64`,
  `KEYSTORE_PASSWORD`, `KEY_ALIAS`, `KEY_PASSWORD` are decoded in CI to a
  runner-temp PKCS12 referenced by `android/keystore.properties`
  (gitignored). `android/app/build.gradle.kts` uses the `release` signing
  config only when that file exists (debug fallback locally).
  Never commit keystores/passwords; local backup lives outside the repo.
- **In-app updater contract**: CI passes `--build-number=${run_number}`
  (becomes version_code) and publishes `version.json`
  `{version_name, version_code, apk, abi, sha256, size}` plus
  `Sonora-latest.apk` to the rolling `apk-latest` release.
  `lib/app_update_service.dart` checks it, downloads with progress,
  verifies size + SHA-256; the native `sonora/installer` channel
  re-verifies package name, newer versionCode, minSdk, and signing
  certificate before opening the system installer.
- APK is arm64-v8a only (`abiFilters`) and large (~219 MB) because it
  bundles yt-dlp/Python + FFmpeg payloads. Don't try to slim it by
  removing playback/download engines.

## Code map

- `lib/lyrics_service.dart` — embedded tags → same-folder `.lrc`/`.txt`
  sidecar → LRCLIB (exact `/api/get` with album+duration, then scored
  `/api/search`, then free-text). Lyricsfile YAML → enhanced LRC word
  tags. Only cache “not found” when LRCLIB definitively answered
  (`_LrclibLookup.reachable`); bump `queryVersion` when strategy changes.
- `lib/audius_service.dart` — Audius search/stream/download. Stream only
  publicly streamable; download only publicly downloadable; re-check on a
  fresh payload. `LibraryTrack.streamUrl` is transient preview-only.
- `lib/screens/` — home, downloader, discover, converter, library,
  player (+ lyrics), settings (app update + yt-dlp engine update).
- `lib/player_service.dart` — file tracks and `streamUrl` previews.
- `lib/ytdlp_service.dart`, `lib/job_manager.dart` — download jobs.
- Tests in `test/` (`lyrics_test.dart`, `audius_test.dart`,
  `app_update_test.dart`, …) — extend them with pure-logic tests.

## Notes

- Tasks come from the private console bot; never push to `main`
  yourself in bot runs — branch `opencode/*` + PR, user merges.
- Lyrics/music research references: NickBar (ideas only, no license —
  do not copy its code) and LRCLIB (MIT server; hosted API).
