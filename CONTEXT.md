# Context

## Preview flow

- A next-post preview appears at **:01 after each hourly auto-post** (for example,
  a 14:00 post gets its preview at 13:01), giving the owner the full hour to edit
  before the next post.
- The floating alert says `Next post at HH:MM Manila - tap to change.` and has a
  **Dismiss** option. The floating alert and the Schedule card show the same info.
- Before the hour, the owner can **Change**, **Regenerate**, or **Keep** the
  preview on the Schedule card. For owner-scheduled drafts, Regenerate asks
  `This will replace your scheduled draft with a new random gallery. Proceed?`
  with **Keep** / **Regenerate** / **Cancel**.
- During the final 2 minutes before the hour, the card shows
  `Posting at HH:MM Manila`.
- If untouched, the preview **posts automatically at the hour** — posting at the
  hour never waits for the preview, its alert, or a Dismiss tap.
- A lightweight 6-hour background check looks for a new preview while the app is
  closed and, if floating-message permission is granted, shows the floating
  message on the next app open. It uses only the locally stored draft id and
  intended time (no tokens, no network calls).

Note: this repository is Sonora (music app) and has no Saucerer posting server or
gallery API. The preview logic, UI, markers and timeout guard are implemented
locally with callbacks (`NextPostPreviewController.onChange` /
`onRegenerate` / `onAutoPost`) ready for a host app to connect.
