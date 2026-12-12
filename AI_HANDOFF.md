# AI handoff — Sonora + OC Console (read this first, then continue)

You are continuing work for GitHub user **ddertmo**. The user is non-technical,
types short/informal prompts from a phone, and wants simple language, short
confirmations, and clear links. **Prefer release-page links over direct APK
download links** (user asked for this explicitly).

## Repos

| Repo | What it is | Release page |
|---|---|---|
| `ddertmo/sonora` (public) | Sonora Flutter music app (GPL-3.0): “Paste. Download. Listen.” | https://github.com/ddertmo/sonora/releases/tag/apk-latest |
| `ddertmo/oc-console-android` (public) | OC Console Flutter Android app — phone remote for OpenCode tasks | https://github.com/ddertmo/oc-console-android/releases/tag/apk-latest |
| `ddertmo/opencode-console` (private) | Bot console: workflows that turn phone comments into code tasks/PRs | — |

## How phone work happens (console bot)

- Console issue is the inbox: **#1 OpenCode Console**, **#2 Sonora chat**,
  **#3 OC Console Android chat** (GitHub issues in the private repo act as
  named chat “channels”; the app dropdown switches between them).
- **Chat**: plain owner comments, or `/oc [CHAT] ...`, handled by the
  lightweight `chat.yml` workflow (no clone/PR, fast replies, keep short).
- **Task**: `/oc ...` handled by `opencode.yml`: Vision → Planner →
  Reviewer → Builder council models (repo Variables override defaults:
  Eyes `opencode/muse-ember-1.1-free`, Planner `opencode/deepseek-v4.1-flash-free`,
  Reviewer `opencode/big-pickle`, Builder `opencode/mimo-v2.6-flash-free`).
  Builder pushes an `opencode/*` branch to the selected **Build repo**
  (app sends `Build repo: owner/name`; default Sonora via deploy key,
  other repos via `OC_TARGET_REPO_TOKEN` secret which the OC Console app
  auto-sets from the connected token). Target repo opens PRs via its
  `open-pr.yml`. Task replies must stay SHORT: PR link + changed files +
  tiny summary only (fixed after a log-dump incident).
- Privacy: prompts/screenshots/replies stay in the private console repo.
  Sonora/OC Console code and APK releases are public.

## OC Console Android app (current state)

- Token-only GitHub sign-in (prefilled token page, auto-connect). Token in
  Android secure storage, never logged.
- Bottom nav: Task / Status / Profile / Menu (+ tutorial with Next/Back).
- Task tab: **Task/Chat toggle**, quick prompts, up to 3 screenshots.
  Images optional — tasks must work with or without them.
- Status: chat-style history reloaded from GitHub comments (survives app
  close), filter All/Chat/Tasks, pull-to-refresh, **Delete/Clear only hides
  locally on the phone** (GitHub unchanged), New chat (**+**) creates a named
  channel; Menu → “Rename this chat channel” renames the current one.
- Menu: Target repository (stays `ddertmo/opencode-console`) vs **Build
  repository** (where code/PRs/builds live, e.g. `ddertmo/sonora` or
  `ddertmo/oc-console-android`) — dropdowns everywhere, no typing.
  Auto-merge toggle, build tracking (workflow/tag/APK dropdowns from build
  repo), project-type presets + installable workflow templates, and
  “Set up bot access for this repo” (also auto-run on task send).
- In-app updater: reads `version.json` (version_code = CI run number),
  downloads `OC-Console.apk` with progress + SHA-256 verify, native Kotlin
  installer now also verifies package name, newer versionCode, minSdk, and
  **same signing certificate** before opening the system installer
  (NickBar-style). Stable signing via GitHub secrets in that repo
  (`KEYSTORE_BASE64` etc.); local backup `/root/apps/oc-console-signing-backup/`.

## Sonora app (current state)

- Flutter app: Home / Download (paste YouTube/direct URL → yt-dlp + FFmpeg →
  local library) / **Discover** / Convert / Library / Settings. Player:
  just_audio, queue/shuffle/repeat, artwork, lyrics panel.
- **Lyrics** (`lib/lyrics_service.dart`, includes merged PR #5): embedded
  tags → same-folder `.lrc`/`.txt` sidecar → LRCLIB. LRCLIB flow: cleaned
  query (YouTube title/artist cleanup) → exact `/api/get` (title+artist+
  album+duration) → structured `/api/search` → free-text `q` fallback.
  Scoring: title/artist match, duration tolerance, album bonus, synced >
  plain, word-sync bonus. Lyricsfile YAML (`lyricsfile`, `hasWordSync`)
  converted to enhanced LRC with `<mm:ss.cc>` word tags. Accent folding in
  normalization. Negative-cache only on definitive “not found”
  (`_LrclibLookup.reachable`, `queryVersion = 3`).
- **Discover** (`lib/audius_service.dart`, `lib/screens/discover_screen.dart`):
  Audius search; stream previews only when publicly streamable; download
  only when publicly downloadable (eligibility re-checked on a fresh track
  payload; never gated/unlisted). Downloads import into the library.
  `LibraryTrack.streamUrl` is a transient preview-only field.
- **In-app updater** (`lib/app_update_service.dart`, Settings → App):
  checks published `version.json` (CI run number as version_code), downloads
  with progress, verifies size + SHA-256, native installer verifies package/
  version/minSdk/signing certificate (`sonora/installer` channel,
  FileProvider, `REQUEST_INSTALL_PACKAGES`).
- **Stable signing**: CI secrets in `ddertmo/sonora`
  (`KEYSTORE_BASE64`, `KEYSTORE_PASSWORD`, `KEY_ALIAS=sonora`,
  `KEY_PASSWORD`); local backup `/root/apps/sonora-signing-backup/`
  (passwords only there / in GitHub secrets — never commit them).
  ⚠️ First stable-signed build requires a one-time uninstall of older
  debug-signed Sonora installs; after that updates install over.
- CI (`build-apk.yml`): JDK 17 + Flutter 3.50.2 → analyze (blocking) →
  test (blocking) → release-sign from secrets → build with
  `--build-number=<run_number>` → publish `Sonora-latest.apk` +
  `version.json` to rolling tag `apk-latest`. APK is large (~219 MB)
  because it bundles yt-dlp/Python + FFmpeg payloads (arm64 only).
  No byte-delta patching implemented.

## Research already done (don’t redo)

- **NickBar** (`nickbar-dev/NickBar`, upstream `vnicolas-stack/NickBar`):
  native Kotlin/Jetpack Compose local-files-first player (Media3 ExoPlayer),
  Audius for online discover, LRCLIB with authorized App-Id (exact `/api/get`
  first, ±2s duration, lyricsfile > synced > plain), Discord Rich Presence
  (optional native SDK), Supabase+Cloudflare ranking. **No LICENSE file —
  ideas/patterns only, do not copy its code.**
- **LRCLIB** (`tranxuanthang/lrclib`): MIT-licensed Rust server behind
  lrclib.net (Axum + SQLite + Tantivy). Sonora uses the hosted API; optional
  future step: register Sonora’s own free LRCLIB app-id (currently sends
  `User-Agent: Sonora/1.0.0`; do NOT reuse NickBar’s App-Id).

## Rules / environment

- Heavy builds run in GitHub Actions only (local container is small, no
  Flutter SDK; a standalone Dart formatter may exist at
  `/tmp/opencode/dart-sdk/bin/dart` for syntax checks).
- Reuse existing/open-source patterns first; keep licenses compatible
  (Sonora GPL-3.0). Keep diffs focused. Be honest about what was verified.
- Never commit signing keys, passwords, or tokens. Console content stays
  private; public repos get code/releases only.
- When ending a task: short result, changed files, release-page link,
  and what still needs on-phone checking.

## Pending on-phone verification (user to confirm)

1. Sonora: uninstall old build once → install stable-signed APK → test
   Settings → Check for updates flow end-to-end.
2. Sonora Discover: Audius search → preview play → download → plays from
   library; lyrics load for Audius tracks.
3. Sonora lyrics: word-by-word highlight renders in the lyrics view;
   sidecar `.lrc` next to a song file is picked up.
4. OC Console: chat channels (#1/#2/#3) rename works; Task mode against
   `oc-console-android` build repo creates PR; in-app Update installs over.

## Useful files

- Sonora: `lib/lyrics_service.dart`, `lib/audius_service.dart`,
  `lib/app_update_service.dart`, `lib/player_service.dart`,
  `lib/screens/{discover,settings,player}_screen.dart`,
  `android/app/build.gradle.kts`, `.github/workflows/build-apk.yml`
- OC Console: `lib/main.dart`, `lib/workflow_templates.dart`,
  `android/.../MainActivity.kt` (installer), `.github/workflows/build-apk.yml`
- Console bot: `.github/workflows/opencode.yml`, `.github/workflows/chat.yml`
  (in the private repo)
