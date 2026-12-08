---
name: sonora-release
description: Sonora release pipeline (build -> verify -> zip -> upload -> deliver -> test) — use when a fix cycle ends in producing a new release APK or source ZIP, or before uploading/publishing any Sonora build artifact.
---

# Sonora Release Pipeline

## When to use
- After any Phase fix cycle (engine init, ffmpeg, naming, JobManager, player, lyrics, storage, etc.) that warrants a new release artifact.
- Before uploading any new APK/zip/source to public hosts.

## Step 1 — Build
- Env: JAVA_HOME=/home/node/jdk/jdk-17.0.21.1+2; ANDROID_HOME=/home/node/android-sdk; ANDROID_SDK_ROOT=$ANDROID_HOME;
  PATH="$JAVA_HOME/bin:/home/node/flutter/bin:$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/platform-tools:$PATH";
  GRADLE_USER_HOME=/home/node/sonora-cache/gradle-home PUB_CACHE=/home/node/sonora-cache/pub-cache;
  JAVA_TOOL_OPTIONS="-Djavax.net.ssl.trustStore=/home/node/sonora-cache/cacerts -Djavax.net.ssl.trustStorePassword=changeit".
- If transient build dirs wiped: `mkdir -p /var/tmp/sonora-cache/project-build /var/tmp/sonora-cache/gradle-transforms/.internal/locks`.
- Run: `cd /home/node/ytmp3 && flutter build apk --release` -> log to /home/node/sonora-cache/build_<n>.log.

## Step 2 — Verify APK
- APK=/home/node/ytmp3/build/app/outputs/flutter-apk/app-release.apk
- size bytes; sha256.
- `aapt2 dump badging` -> expect package com.sonora.app, versionCode 1, versionName 1.0.0, compileSdk 37, minSdk 24, targetSdk 36, native-code ABIs = arm64-v8a + armeabi-v7a + x86_64 (universal).
- `zipalign -c -v 4 <APK>` -> exit 0.
- 16KB ELF: curl check_elf_alignment.sh from android.googlesource, run on APK -> success.
- Copy durable: cp APK /home/node/dist-apk/sonora-rebuild-1.0.0-universal.apk and /home/node/public-share/sonora-rebuild-1.0.0-arm64.apk; sha256 match.

## Step 3 — ZIP BEFORE UPLOAD (user preference — always do this)
- `cp <APK> /tmp/opencode/<inner>.apk; cd /tmp/opencode && zip -q /tmp/opencode/<outer>.zip <inner>.apk`
- (Note: .apk is already zip-format; re-zip for delivery per user request; size may be marginally smaller after re-deflate.)

## Step 4 — Upload ZIP
- Server: from `curl -s https://api.gofile.io/servers` -> pick `store-eu-par-8`.
- `curl -s -X POST "https://store-eu-par-8.gofile.io/uploadFile" -F "file=@<zip>"` -> parse `data.downloadPage` -> verify `curl -s -o /dev/null -w "%{http_code}" -I <page>` == 200.

## Step 5 — Source ZIP
- `cd /home/node/ytmp3 && git archive --format=zip -o /home/node/public-share/sonora-source.zip HEAD`
- Verify: entries>=200, 0 symlinks, 0 apks, has lib/main.dart, pubspec.yaml, LICENSE, README.md.
- Upload tmpfiles: `curl -s -X POST "https://tmpfiles.org/api/v1/upload" -F "file=@<zip>"` -> `data.url` -> verify download reachable.

## Step 6 — Deliver to user
- Public ZIP link (Gofile downloadPage) + source link (tmpfiles url) in chat.
- Install instructions: download zip -> extract on phone (Files by Google) -> install inner apk -> allow unknown apps -> test.

## Host status (as of this skill creation — re-verify each time)
- Gofile APK (as .apk): https://gofile.io/d/f7I1ytuz (sha a69cfa4653edd7a5f000d6ed5a00be38e0b30b7db846403281ba3f23aceed0d7, 218,026,076 B) — upload via store-eu-par-8 endpoint.
- Gofile ZIP (just uploaded): https://gofile.io/d/JQHndxRa (sonora-1.0.0-universal-sonora-src.zip, 217,541,128 B, verified via Gofile API response: status ok, mimetype application/zip) — upload via store-eu-par-8 endpoint.

## Reporting template
- `Release | APK sha256/size | zip created? | upload page | HTTP 200 | source zip sha | verdict`

## Rules
- Never upload un-zipped apk (user preference) for Sonora releases.
- Always verify public links with HTTP 200 before delivering.
- Keep humans in control; ask before destructive actions.
