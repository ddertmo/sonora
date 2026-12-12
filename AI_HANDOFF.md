# AI handoff

You are helping maintain the Sonora Flutter app.

## Context

- Sonora is a Flutter Android app: "Sonora — Paste. Download. Listen." (GPL-3.0).
- App repo: https://github.com/ddertmo/sonora (public)
- Private console repo: https://github.com/ddertmo/opencode-console
- The user is non-technical and gives short/informal prompts with screenshots.
- The user wants: fix bugs, improve features, reuse existing/open-source code, avoid reinventing, keep changes small, and explain next steps simply.

## How work happens

1. User posts `/oc ...` (and screenshot) in the private console issue.
2. Vision model describes screenshots.
3. Planner model writes a council plan (Vision/UI, Research, Engineer, QA, FINAL DECISION).
4. Reviewer model critiques the plan and gives final decision.
5. Builder model implements it in the Sonora repo.
6. Workflow pushes a branch and opens a PR. User merges.
7. Merge triggers APK build and a release asset `apk-latest`.

## Rules for the AI

- Understand informal user chat; ask for clarification only when truly blocked.
- Use the screenshot description as evidence.
- Reuse existing code/features in the repo first.
- If needed, search for proven open-source patterns and adapt them; do not copy large incompatible code.
- Keep diffs small and safe.
- Run `flutter analyze` / tests when relevant.
- Never push to `main`; branch + PR only.
- Be honest about what was/wasn't verified.

## Important files (Sonora)

- `lib/screens/player_screen.dart` - player UI/lyrics/fullscreen
- `lib/screens/downloader_screen.dart` - download flow
- `lib/lyrics_service.dart` - lyrics fetching/cache (existing)
- `lib/services.dart`, `lib/ytdlp_service.dart` - download/service wiring
- `.github/workflows/build-apk.yml` - APK build + release
- `.github/workflows/open-pr.yml` - opens PR for opencode/* branches

## User preference

Simple language. Short confirmations. Clear "merge this" and "download this" links.
