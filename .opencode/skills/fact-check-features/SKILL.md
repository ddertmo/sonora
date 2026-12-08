---
name: fact-check-features
description: Fact-check every feature using open-source code/projects before claiming implementation — use when planning, implementing, reviewing, or reporting app features to verify claims with real OSS evidence and local test/build proof.
---

# Fact-Check Features With Open Source

## Core rule
- No feature is "implemented/done" on opinion. Every claim needs (1) an open-source reference implementation or library verified in its repo/package registry AND (2) local evidence (analyze/test/build/device/screenshot).
- Never fake success. Never mark untested as PASS. State unknowns explicitly.

## Gate 0 — Context first
- Read user screenshots with vision: describe content, then code-audit `file:line` root cause BEFORE proposing fixes.
- User report/screenshot comes before assumptions. [Example: hash/ID filenames traced to URL-segment fallback + disabled-while-fetching state bug.]

## Gate 1 — Research open source BEFORE coding
- Search pub.dev/GitHub/official docs for existing maintained solutions.
- For EACH candidate record: exact package/repo URL, version, license (check LICENSE file, including native/codec deps), last maintenance/publish date, Android/platform support, API surface (read docs or package source in pub cache — never guess signatures), APK/native size impact, known fatal bugs (search issues: e.g. R8 static-init ExceptionInInitializerError, extractNativeLibs, 16KB page size).
- Reject archived/dead projects (e.g. original arthenica ffmpeg-kit archived 2025 -> use maintained fork), 404 packages, and single-person day-old releases for core features unless spiked.
- Compare >=2 options when they exist; pick by evidence and state why.
- Use libraries/APIs — do not copy whole third-party app code unless its license explicitly allows and is recorded.

## Gate 2 — Spike/decisive test
- Smallest proof before full integration: pub get resolves, imports compile, tiny analyze/test/build or API call returns expected identity/result.
- Prefer decisive tests over status text (e.g. git push result > `gh auth status` claims; repo `permissions.push` > `/user` 403 which is NORMAL for repo-scoped PATs; ZIP listing > upload claims).
- If a decisive test fails, record exact error and switch methods (decision tree) instead of looping.

## Gate 3 — Implement small + integrate
- Reuse existing architecture/services; smallest change that fixes root cause; preserve existing UI unless UI is the bug.
- Add dependency ONLY with license recorded (README/THIRD-PARTY) and size checked in built artifact (badging/ABI listing — `--target-platform` flags do not remove plugin ABIs).
- Do not reinvent engines that maintained OSS already provides.

## Gate 4 — Verify like a skeptic
- `flutter analyze` clean, unit/widget tests for new logic (naming, queue, rename, modal actions), build artifact exists with sha256/size, alignment/zipalign for APKs.
- HTTP 200 + content-length match for every public link.
- Screenshots re-read with vision (public embeddable URLs in chat, never local paths only).
- Report PASS/FAIL/BLOCKED per criterion with evidence (exit codes, counts, hashes) — a compile alone is never "works".

## Gate 5 — Device/user reality
- On-device behavior (filenames in Files app, background kills, scoped storage) can only be PASS after real-device test or user screenshot confirmation.
- Label everything else UNVERIFIED with the exact test needed.

## VM/environment pitfalls (check, don't assume)
- Egress proxy may substitute auth identities (HTTPS push denied to bot despite valid PAT) or reset SSH (`kex_exchange_identification`) — test decisively, fall back to clean-source-ZIP + user-device upload.
- `/tmp` and `/var/tmp` may wipe on restart (durable caches on home; expect re-downloads). Small home disk (check `df`, symlink regenerable build/transforms to big overlay but NEVER commit symlinks — check `git ls-files -s` mode 120000).
- MITM CA may be required in JDK truststore.

## Reporting template
- `Feature | OSS evidence (pkg+version+license+URL) | Local evidence (analyze/test/build/device, exact numbers) | Verdict PASS/FAIL/BLOCKED/UNVERIFIED | Remaining risk + next decisive test`
- Keep reports compact; never print secrets/tokens/private keys.
