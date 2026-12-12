# SONORA

**Paste. Download. Listen.**

SONORA is a Flutter Android app for downloading and converting audio/video with a clean, mobile-first workflow.

## Features

- **Home** — quick entry point, with Fetch disabled while another job runs.
- **Downloader** — paste a link, confirm the song name/artist, and download media using `yt-dlp` (via the `sonora/ytdlp` channel integration).
- **Discover** — search public [Audius](https://audius.co) tracks, stream a preview in the player, or download publicly downloadable tracks into the library.
- **Converter** — convert local media with FFmpegKit, prefilled with a clean or embedded title/artist.
- **Library** — browse, play, share, rename (file + tags), inspect file info, and delete saved items.
- **Player** — full-screen artwork, seek, shuffle/repeat, Up next queue, and synced or plain lyrics (embedded tags, a same-folder `.lrc`/`.txt` sidecar, then LRCLIB — exact `/api/get` match first, scored search fallback, with word-sync Lyricsfile support).
- **Jobs** — a single FIFO queue shared by Downloader and Converter, shown in a global progress bar and an Android foreground notification.
- **Settings** — app preferences and configuration.
- **Storage** — choose where the extra public copy goes: Phone Music (`Music/Sonora`, default), Downloads (`Download/Sonora`), the Sonora library only, or any folder you pick with the system folder picker.

## Storage destinations

The canonical copy always stays in the app-private Sonora library, so playback
and library management never depend on external storage. A second, optional
public copy is routed by the saved destination:

| Destination | Where the copy goes | Notes |
| --- | --- | --- |
| Phone Music folder (default) | `Music/Sonora` via MediaStore | Visible in the Files app and other music apps |
| Downloads folder | `Download/Sonora` via MediaStore | Visible in the Files app |
| Sonora library only | No public copy | Not visible in Files |
| Custom folder | User-picked SAF tree URI | Persisted read/write grant; falls back to Phone Music with a warning if the provider refuses the write |

On Android 9 and older, the Downloads destination writes to the public
`Download/Sonora` directory when it is writable; otherwise the app warns and the
canonical library copy still succeeds. Renaming a track also renames an existing
public copy through `ContentResolver` for MediaStore and custom-folder URIs.

## Build

### Requirements

- Flutter `3.50.2` (Dart `3.14.2`)
- JDK `17`
- Android SDK `36/37` (`compileSdk 37`)

### Commands

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

## Architecture / Dependencies & Licenses

- [`youtubedl-android`](https://github.com/yausername/youtubedl-android) — GPL-3.0 (yt-dlp integration)
- [`ffmpeg_kit_flutter_new_audio`](https://pub.dev/packages/ffmpeg_kit_flutter_new_audio) — LGPL-3.0 (FFmpegKit)
- [`file_picker`](https://pub.dev/packages/file_picker) — MIT (SAF directory picker)
- [`android_file_picker`](https://pub.dev/packages/android_file_picker) — MIT (persisted read/write SAF options for the Android folder picker)
- [`audio_metadata_reader`](https://pub.dev/packages/audio_metadata_reader) — MIT (embedded tag read/write)
- [`flutter_lyric`](https://pub.dev/packages/flutter_lyric) — MIT (synced lyric rendering; manual `setPosition` integration)
- [`just_audio`](https://pub.dev/packages/just_audio) — Apache-2.0 / MIT
- [LRCLIB](https://lrclib.net) — community lyrics API used for the online fallback (lyrics remain the property of their contributors)
- [`share_plus`](https://pub.dev/packages/share_plus) — BSD
- [`path_provider`](https://pub.dev/packages/path_provider) — BSD
- [`shared_preferences`](https://pub.dev/packages/shared_preferences) — BSD
- [`permission_handler`](https://pub.dev/packages/permission_handler) — MIT
- [`yaml`](https://pub.dev/packages/yaml) — BSD (parsing LRCLIB Lyricsfiles)

> Dependency licenses are as reported by their upstream projects; verify when updating dependencies.

## License

This project is licensed under the **GNU General Public License v3.0 (GPL-3.0)**. See [LICENSE](LICENSE).

This distribution includes/depends on GPL-3.0 components (notably `youtubedl-android`), so the app is distributed under GPL-3.0 terms.
