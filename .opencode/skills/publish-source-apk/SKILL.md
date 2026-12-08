---
name: publish-source-apk
description: Publish source code and APK/app builds to GitHub and public download links from constrained VMs — use when user asks to push/upload/publish code or an APK, make a downloadable/public link, or put screenshots online.
---

# Publish Source & APK (universal)

## When to use / Inputs
- Detect repo path (`git rev-parse --show-toplevel`), GitHub owner/username (never hardcode; `gh api user -q .login` or from remote), repo name, APK path, and release tag.
- Confirm owner/repo before acting on unfamiliar VMs. Worked example (this user): owner `ddertmo`, repo `sonora`, tag `v1.0.0`.

## Safety (hard rules)
- NEVER print/log/commit tokens or private keys (public keys are safe). Revoke PATs after use. Prefer single-repo, least-privilege tokens.
- Verify tracked files before publish: no `.apk` >100MB, no `local.properties`, no secrets/keys, no symlinks (`git ls-files -s | grep ^120000` must be empty). A tracked `build` symlink once leaked into a `git archive` zip and caused "Dangerous link path was ignored" on extraction — keep `.gitignore` containing `build` (no trailing slash) in addition to `/build/`.
- Release assets are NOT git commits (GitHub blob limit 100MB; release asset limit 2GB). Do not commit APKs.

## Method decision tree (try in order, verify each with a decisive test)
1. **Existing gh auth:** `gh auth status` (note username only). A pre-existing bot/integration token may look logged-in but fail `/user` with 403 "Resource not accessible by integration" — do not trust status alone.
2. **HTTPS push / PAT:** verify via REPO endpoint permissions (`GET repos/{owner}/{repo}` -> `permissions.push`), NOT `/user` (fine-grained repo-scoped PATs commonly 403 on `/user`; that alone is NOT failure). Decisive test = actual push result line (`denied to <bot>` = wrong identity/proxy substitution). Device flow: user approves at `github.com/login/device` — approval screen MUST show the personal owner username; wrong-account approval yields bot login. PAT must be generated in a browser session logged into the repo-owner account. If push says denied to bot despite correct-account token, suspect egress proxy auth substitution — move to step 3/4.
3. **SSH deploy key:** generate ed25519 keypair (private stays on VM, `chmod 600`), user pastes PUBLIC key at repo Settings > Deploy keys (write access), test `ssh -T` (`ssh.github.com:443` then `github.com:22`). `Connection reset in kex_exchange_identification` on both = SSH blocked by proxy; stop, go to step 4.
4. **Clean source ZIP + public hosts (VM-proof fallback):** `git archive --format=zip -o <name>.zip HEAD` (tracked only). Verify: required source files present, 0 symlinks (python zipfile: `external_attr>>16 & 0o170000 == 0o120000` count 0), 0 apk. Upload Gofile (`api.gofile.io/servers` -> best -> POST `/uploadFile` -> `downloadPage`, verify HTTP 200) + tmpfiles backup. User can later upload extracted files via GitHub web ("Add file > Upload files") or GitHub Desktop on their own device (own internet, no proxy).
5. **User-device upload:** GitHub web/Desktop from user's computer using the downloaded ZIP; release asset via Releases page.

## GitHub publish procedure
- Create repo if missing (public). Prefer empty repo + `git push`; if API-created with an initial branch, align before push.
- Push source commit, tag `vX.Y.Z`, create release: `gh release create <tag> <apk> --repo <owner>/<repo> --title ... --notes ...`.
- Verify: `gh release view` asset size == local bytes; `curl -sIL` asset URL final 200 + `content-length` match; sha256 match.

## APK checks before publish
- `aapt2 dump badging` (package/version/min/target/native-code — list ALL ABIs actually in `lib/`; `--target-platform` alone does not remove plugin ABIs). `zipalign -c -v 4`. 16KB `check_elf_alignment.sh` when available.
- Report exact bytes/sha256/badging; do not claim "arm64-only" unless native-code lists only arm64-v8a.

## Public file hosting (re-test each time; hosts fail)
- Gofile `downloadPage` works for APK/ZIP (verify HTTP 200). tmpfiles page + `/dl/` forms. Pixhost direct `img*.pixhost.to` URLs for PNG SCREENSHOTS only (upload via `api.pixhost.to/images`, extract direct URL, verify `image/png` + exact length; embed as markdown image in chat). catbox/0x0.st failed in probed env (Invalid uploader / connection reset) — retry only as last resort.
- Always verify with HTTP status (and content-length/type where relevant).

## Screenshot rule
- Every screenshot/image delivered to the user must ALSO be a public viewable URL embedded in chat (markdown image), never only a local path.

## VM pitfalls checklist
- `/tmp` and `/var/tmp` may be wiped on restarts (keep caches/logs durable on home disk; expect re-downloads). Small home disks — symlink `build/` + gradle transforms to large overlay during builds but NEVER commit symlinks.
- HTTPS may go through MITM proxy (custom CA in `/etc/mitm/` may be needed in JDK truststore for Gradle). More RAM does not fix disk-full — check `df` before builds.

## User preferences (worked example)
- Always-allow in-scope actions (still never secrets/destructive/project deletion). APK build success = priority 1, permission polish = priority 2.
- GitHub default for this user = `ddertmo` (repo `sonora`) — detect/confirm, do not assume on other VMs.
