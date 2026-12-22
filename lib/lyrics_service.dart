import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:yaml/yaml.dart';

import 'audio_metadata_service.dart';
import 'models.dart';

/// One LRCLIB result. `syncedLyrics` is an LRC document; `plainLyrics`
/// is untimed text; `lyricsFile` is LRCLIB's newer YAML format, which can
/// carry word-level timings (`hasWordSync`).
class LyricsCandidate {
  const LyricsCandidate({
    required this.trackName,
    required this.artistName,
    this.albumName = '',
    this.durationSeconds = 0,
    this.syncedLyrics,
    this.plainLyrics,
    this.lyricsFile,
    this.hasWordSync = false,
    this.instrumental = false,
  });

  final String trackName;
  final String artistName;
  final String albumName;
  final int durationSeconds;
  final String? syncedLyrics;
  final String? plainLyrics;
  final String? lyricsFile;
  final bool hasWordSync;
  final bool instrumental;

  /// A Lyricsfile is timed by definition, so it counts as synced.
  bool get hasSynced =>
      (syncedLyrics?.trim().isNotEmpty ?? false) ||
      (lyricsFile?.trim().isNotEmpty ?? false);
  bool get hasPlain => plainLyrics?.trim().isNotEmpty ?? false;

  factory LyricsCandidate.fromJson(Map<String, dynamic> json) {
    final duration = json['duration'];
    return LyricsCandidate(
      trackName: json['trackName']?.toString() ?? '',
      artistName: json['artistName']?.toString() ?? '',
      albumName: json['albumName']?.toString() ?? '',
      durationSeconds: duration is num
          ? duration.round()
          : int.tryParse(duration?.toString() ?? '') ?? 0,
      syncedLyrics: _nonEmpty(json['syncedLyrics']),
      plainLyrics: _nonEmpty(json['plainLyrics']),
      lyricsFile: _nonEmpty(json['lyricsfile']),
      hasWordSync: json['hasWordSync'] == true,
      instrumental: json['instrumental'] == true,
    );
  }
}

class LyricsResult {
  const LyricsResult({
    required this.source,
    this.synced,
    this.plain,
    this.candidateTitle,
    this.candidateArtist,
    this.candidateAlbum,
    this.durationSeconds = 0,
    this.wordSync = false,
  });

  final String source;
  final String? synced;
  final String? plain;
  final String? candidateTitle;
  final String? candidateArtist;
  final String? candidateAlbum;
  final int durationSeconds;

  /// True when [synced] carries word-level `<mm:ss.cc>` tags (Lyricsfile).
  final bool wordSync;

  bool get isSynced => synced?.trim().isNotEmpty ?? false;
  bool get hasLyrics => isSynced || (plain?.trim().isNotEmpty ?? false);

  Map<String, dynamic> toJson() => <String, dynamic>{
        'source': source,
        'synced': synced,
        'plain': plain,
        'candidateTitle': candidateTitle,
        'candidateArtist': candidateArtist,
        'candidateAlbum': candidateAlbum,
        'durationSeconds': durationSeconds,
        'wordSync': wordSync,
        'cachedAt': DateTime.now().toIso8601String(),
      };

  factory LyricsResult.fromJson(Map<String, dynamic> json) {
    final synced = _nonEmpty(json['synced']);
    return LyricsResult(
      source: json['source']?.toString() ?? 'lrclib',
      synced: synced,
      // Heal older cache entries that stored only synced text: derive clean
      // full lyrics at read time without refetching.
      plain: stripPlainTimestamps(json['plain']?.toString()) ??
          stripPlainTimestamps(synced),
      candidateTitle: _nonEmpty(json['candidateTitle']),
      candidateArtist: _nonEmpty(json['candidateArtist']),
      candidateAlbum: _nonEmpty(json['candidateAlbum']),
      wordSync: json['wordSync'] == true,
      durationSeconds: json['durationSeconds'] is num
          ? (json['durationSeconds'] as num).round()
          : 0,
    );
  }
}

String? _nonEmpty(Object? value) {
  final text = value?.toString().trim();
  return text == null || text.isEmpty ? null : text;
}

const Map<String, String> _latinFold = <String, String>{
  'à': 'a', 'á': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'å': 'a', 'ā': 'a',
  'ă': 'a', 'ą': 'a', 'ǎ': 'a', 'ȁ': 'a', 'ȃ': 'a', 'ạ': 'a', 'ả': 'a',
  'ấ': 'a', 'ầ': 'a', 'ẩ': 'a', 'ẫ': 'a', 'ậ': 'a', 'ắ': 'a', 'ằ': 'a',
  'ẳ': 'a', 'ẵ': 'a', 'ặ': 'a', 'æ': 'ae',
  'ç': 'c', 'ć': 'c', 'ĉ': 'c', 'ċ': 'c', 'č': 'c',
  'ď': 'd', 'đ': 'd', 'ð': 'd',
  'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e', 'ē': 'e', 'ĕ': 'e', 'ė': 'e',
  'ę': 'e', 'ě': 'e', 'ȅ': 'e', 'ȇ': 'e', 'ẹ': 'e', 'ẻ': 'e', 'ẽ': 'e',
  'ế': 'e', 'ề': 'e', 'ể': 'e', 'ễ': 'e', 'ệ': 'e',
  'ĝ': 'g', 'ğ': 'g', 'ġ': 'g', 'ģ': 'g',
  'ĥ': 'h', 'ħ': 'h',
  'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i', 'ĩ': 'i', 'ī': 'i', 'ĭ': 'i',
  'į': 'i', 'ı': 'i', 'ỉ': 'i', 'ị': 'i',
  'ĵ': 'j', 'ķ': 'k',
  'ĺ': 'l', 'ļ': 'l', 'ľ': 'l', 'ŀ': 'l', 'ł': 'l',
  'ñ': 'n', 'ń': 'n', 'ņ': 'n', 'ň': 'n',
  'ò': 'o', 'ó': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o', 'ø': 'o', 'ō': 'o',
  'ŏ': 'o', 'ő': 'o', 'ǒ': 'o', 'ȍ': 'o', 'ȏ': 'o', 'ọ': 'o', 'ỏ': 'o',
  'ố': 'o', 'ồ': 'o', 'ổ': 'o', 'ỗ': 'o', 'ộ': 'o', 'ớ': 'o', 'ờ': 'o',
  'ở': 'o', 'ỡ': 'o', 'ợ': 'o', 'ơ': 'o', 'œ': 'oe',
  'ŕ': 'r', 'ŗ': 'r', 'ř': 'r',
  'ś': 's', 'ŝ': 's', 'ş': 's', 'š': 's', 'ș': 's', 'ß': 'ss',
  'ţ': 't', 'ť': 't', 'ŧ': 't', 'ț': 't', 'þ': 'th',
  'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u', 'ũ': 'u', 'ū': 'u', 'ŭ': 'u',
  'ů': 'u', 'ű': 'u', 'ų': 'u', 'ǔ': 'u', 'ȕ': 'u', 'ȗ': 'u', 'ụ': 'u',
  'ủ': 'u', 'ứ': 'u', 'ừ': 'u', 'ử': 'u', 'ữ': 'u', 'ự': 'u', 'ư': 'u',
  'ý': 'y', 'ÿ': 'y', 'ŷ': 'y',
  'ź': 'z', 'ż': 'z', 'ž': 'z',
};

String _foldLatin(String text) => text
    .split('')
    .map((char) => _latinFold[char] ?? char)
    .join();

/// Lowercases, folds accented Latin letters (so "Beyoncé" matches
/// "Beyonce"), and strips bracketed suffixes so "Song (Remastered)" and
/// "Song [Official Video]" both normalize to "song".
String normalizeLyricText(String value) {
  var text = _foldLatin(value.toLowerCase());
  text = text.replaceAll(RegExp(r'\([^)]*\)|\[[^\]]*\]'), ' ');
  text = text.replaceAll(RegExp(r'&'), ' and ');
  text = text.replaceAll(RegExp(r'[^a-z0-9]+'), ' ');
  return text.trim().replaceAll(RegExp(r'\s+'), ' ');
}

/// The title/artist pair actually sent to a lyrics provider after cleaning.
class LyricsQuery {
  const LyricsQuery({required this.title, required this.artist});

  final String title;
  final String artist;
}

/// Strips the decorations YouTube puts in video titles, for example
/// "Zak Azoury - Temptress [OFFICIAL LYRIC VIDEO]" -> "Zak Azoury - Temptress".
/// Returns the original value when nothing usable is left.
String cleanLyricsTitle(String title) {
  final raw = title.trim();
  var text = raw.replaceAll(RegExp(r'[\(\[\{][^\)\]\}]*[\)\]\}]'), ' ');
  text = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  text = text.replaceAll(RegExp(r'^[-–—\s]+|[-–—\s]+$'), '').trim();
  return text.isEmpty ? raw : text;
}

/// Strips channel suffixes such as "- Topic" (YouTube auto-generated artists)
/// and "VEVO" from an artist name.
String cleanLyricsArtist(String artist) {
  final raw = artist.trim();
  var text = raw.replaceAll(
    RegExp(r'\s*-\s*topic\s*$', caseSensitive: false),
    '',
  );
  text = text.replaceAll(RegExp(r'\s+vevo\s*$', caseSensitive: false), '');
  text = text.trim();
  return text.isEmpty ? raw : text;
}

/// Title/artist pair to search with: cleaned of YouTube noise, and split so an
/// "Artist - Song" title searches with just the song name when the leading
/// half matches the artist. Cleaning never yields an empty title.
LyricsQuery lyricsSearchQuery(String title, String artist) {
  final cleanedArtist = cleanLyricsArtist(artist);
  var searchTitle = cleanLyricsTitle(title);
  final separator = searchTitle.indexOf(' - ');
  if (separator > 0 && cleanedArtist.isNotEmpty) {
    final head = searchTitle.substring(0, separator).trim();
    if (normalizeLyricText(head) == normalizeLyricText(cleanedArtist)) {
      final tail = searchTitle.substring(separator + 3).trim();
      if (tail.isNotEmpty) searchTitle = tail;
    }
  }
  if (searchTitle.isEmpty) searchTitle = title.trim();
  return LyricsQuery(title: searchTitle, artist: cleanedArtist);
}

/// Scores a candidate for [track]; returns null when it must be rejected.
///
/// A synced LRC always outranks plain text. Titles must match (exact or one
/// containing the other), and a known duration more than five seconds away is
/// rejected so live/remix versions do not win by title alone.
int? scoreLyricsCandidate(
  LyricsCandidate candidate,
  LibraryTrack track, {
  String? trackAlbum,
}) {
  if (!candidate.hasSynced && !candidate.hasPlain) return null;

  final candidateTitle = normalizeLyricText(candidate.trackName);
  final trackTitle = normalizeLyricText(track.title);
  if (candidateTitle.isEmpty || trackTitle.isEmpty) return null;

  var score = 0;
  if (candidateTitle == trackTitle) {
    score += 400;
  } else if (candidateTitle.contains(trackTitle) ||
      trackTitle.contains(candidateTitle)) {
    score += 220;
  } else {
    return null;
  }

  final candidateArtist = normalizeLyricText(candidate.artistName);
  final trackArtist = normalizeLyricText(track.artist);
  if (candidateArtist.isNotEmpty && trackArtist.isNotEmpty) {
    if (candidateArtist == trackArtist) {
      score += 150;
    } else if (candidateArtist.contains(trackArtist) ||
        trackArtist.contains(candidateArtist)) {
      score += 80;
    }
  }

  if (track.durationMs > 0 && candidate.durationSeconds > 0) {
    final trackSeconds = track.durationMs / 1000;
    final diff = (trackSeconds - candidate.durationSeconds).abs();
    if (diff > 5) return null;
    score += (60 - diff * 12).round().clamp(0, 60).toInt();
  }

  // Same album is a strong tie-breaker (NickBar uses the same rule).
  final album = trackAlbum?.trim() ?? '';
  if (album.isNotEmpty && candidate.albumName.trim().isNotEmpty) {
    if (normalizeLyricText(candidate.albumName) ==
        normalizeLyricText(album)) {
      score += 120;
    }
  }

  if (candidate.hasSynced) score += 1000;
  if (candidate.hasWordSync) score += 250;
  return score;
}

LyricsCandidate? bestLyricsCandidate(
  List<LyricsCandidate> candidates,
  LibraryTrack track, {
  String? trackAlbum,
}) {
  LyricsCandidate? best;
  var bestScore = -1;
  var bestDiff = double.infinity;
  var bestBucket = 1 << 30;
  for (final candidate in candidates) {
    final score =
        scoreLyricsCandidate(candidate, track, trackAlbum: trackAlbum);
    if (score == null) continue;
    final known = track.durationMs > 0 && candidate.durationSeconds > 0;
    final diff = known
        ? (track.durationMs / 1000 - candidate.durationSeconds).abs()
        : 0.0;
    // Duration closeness decides first: a candidate within 2s of the track
    // (bucket 0) beats any farther one (bucket 1, up to the 5s scoring
    // limit; unknown durations also land in bucket 1), so a synced file for
    // a different-length version cannot win on the synced bonus alone.
    final bucket = !known ? 1 : (diff <= 2 ? 0 : 1);
    if (bucket > bestBucket) continue;
    if (bucket == bestBucket) {
      if (score < bestScore) continue;
      if (score == bestScore && diff >= bestDiff) continue;
    }
    best = candidate;
    bestScore = score;
    bestDiff = diff;
    bestBucket = bucket;
  }
  return best;
}

bool looksLikeLrc(String value) =>
    RegExp(r'\[\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?\]').hasMatch(value);

/// The body shared by every timestamp form we strip: `mm:ss`, `m:s`,
/// `mm:ss.cc`, `mm:ss,cc` and `mm:ss:cc`. Spaces inside tags are tolerated.
const String _lrcTimeBody = r'(\d{1,3}):(\d{1,2})(?:[.:,](\d{1,3}))?';

final RegExp _bracketTime = RegExp(r'\[\s*' + _lrcTimeBody + r'\s*\]');
final RegExp _wordTime = RegExp(r'<\s*' + _lrcTimeBody + r'\s*>');
/// A leading timestamp, optionally bare, in `(mm:ss.cc)` or `mm:ss(.cc)` form.
final RegExp _leadingTime =
    RegExp(r'^\s*(?:\(\s*)?' + _lrcTimeBody + r'(?:\s*\))?');
final RegExp _leadingWordTime = RegExp(r'^\s*<\s*' + _lrcTimeBody + r'\s*>');

// Whitelist LRC metadata keys only — never eat real section labels like
// `[Chorus]` or `[Verse 2: Bono]`.
const String _metadataKey =
    r'(?:ti|ar|al|au|by|offset|re|ve|length|tool|encoding)';
final RegExp _lrcMetadataTag = RegExp(
  r'\[\s*' + _metadataKey + r'\s*:[^\]]*\]',
  caseSensitive: false,
);
final RegExp _leadingLrcMetadataTag = RegExp(
  r'^\s*\[\s*' + _metadataKey + r'\s*:[^\]]*\]',
  caseSensitive: false,
);

/// Removes timing and LRC metadata markers so callers always get clean, full
/// text: bracketed tags `[mm:ss(.cc)]`, word tags `<mm:ss.cc>`, a leading bare
/// `mm:ss` prefix (also `(mm:ss.cc)`) and leading metadata keys such as
/// `[ti:…]` / `[ar:…]`. Real bracketed labels like `[Chorus]` or
/// `[Verse 2: Bono]` and mid-line times ("Meet me at 1:30") are preserved.
/// Returns null if nothing remains.
String? stripPlainTimestamps(String? raw) {
  if (raw == null) return null;
  final text = raw.replaceAll(_bracketTime, '').replaceAll(_wordTime, '');
  final lines = <String>[];
  for (final line in text.split('\n')) {
    var cleaned = line.trim();
    while (true) {
      final meta = _leadingLrcMetadataTag.firstMatch(cleaned);
      if (meta != null) {
        cleaned = cleaned.substring(meta.end).trimLeft();
        continue;
      }
      final stamp = _leadingTime.firstMatch(cleaned);
      if (stamp != null) {
        cleaned = cleaned.substring(stamp.end).trimLeft();
        continue;
      }
      break;
    }
    if (cleaned.isEmpty) continue;
    lines.add(cleaned);
  }
  final result = lines.join('\n').trim();
  return result.isEmpty ? null : result;
}

int _stampMs(RegExpMatch match) {
  final minutes = int.tryParse(match.group(1) ?? '') ?? 0;
  final seconds = int.tryParse(match.group(2) ?? '') ?? 0;
  final fraction = match.group(3);
  var ms = 0;
  if (fraction != null && fraction.isNotEmpty) {
    // `.5`, `.50` and `.500` are all half a second; `:` is a valid separator.
    ms = int.tryParse(fraction.padRight(3, '0').substring(0, 3)) ?? 0;
  }
  return minutes * 60000 + seconds * 1000 + ms;
}

/// Turns a raw LRC document into canonical enhanced LRC: `[mm:ss.cc]` line
/// stamps with any `<mm:ss.cc>` word tags preserved (canonicalized) so real
/// word timing can reach the karaoke display ([qrcFromEnhancedLrc]). This
/// normalizes `[m:s.x]`, `<m:s.x>`, bare `m:s`, `(m:s.x)`, `.`/`,`/`:` fractions
/// and repeated timestamps, keeps timestamp-only gap lines, and drops other
/// metadata and untimed lines. The `[offset:…]` tag is applied here — every
/// line and word stamp shifted by it (clamped at zero), like upstream
/// Sonora's `apply_shift` — and never re-emitted, so no parser support for
/// the tag is assumed. Returns null when no timed line remains. Stored
/// lyrics are left untouched; call this at display time only.
String? normalizeSyncedLrc(String? raw) {
  if (raw == null) return null;
  var source = raw;
  if (source.startsWith('\uFEFF')) source = source.substring(1);

  var offsetMs = 0;
  final out = <String>[];
  for (final rawLine in source.split('\n')) {
    var line = rawLine.trim();
    if (line.isEmpty) continue;

    line = line.replaceAllMapped(_lrcMetadataTag, (match) {
      final tag = match.group(0)!;
      final colon = tag.indexOf(':');
      if (tag.substring(1, colon).trim().toLowerCase() == 'offset') {
        offsetMs = int.tryParse(
              tag.substring(colon + 1, tag.length - 1).trim().replaceFirst('+', ''),
            ) ??
            offsetMs;
      }
      return '';
    });
    if (line.isEmpty) continue;

    // Every bracketed timestamp becomes its own line. Repeated
    // `[t1][t2]text` therefore keeps two timed entries, and timestamp-only
    // lines survive as gaps.
    final stamps = _bracketTime.allMatches(line).toList();
    var rest = line.replaceAll(_bracketTime, '').trimLeft();
    if (stamps.isEmpty) {
      // A line timed only by a leading word tag or a bare/parenthesized time.
      final match =
          _leadingWordTime.firstMatch(rest) ?? _leadingTime.firstMatch(rest);
      if (match != null) {
        stamps.add(match);
        rest = rest.substring(match.end).trimLeft();
      }
    }
    if (stamps.isEmpty) continue; // untimed lines live in the plain view

    // Keep word-sync tags (canonicalized, offset applied) so the display
    // converter can preserve real per-word timing instead of simulating it.
    final wordMatches = _wordTime.allMatches(rest).toList();
    for (final stamp in stamps) {
      final startMs = _stampMs(stamp) + offsetMs;
      final buffer = StringBuffer('[${_lrcStamp(startMs)}]');
      if (wordMatches.isEmpty) {
        buffer.write(rest.trim());
      } else {
        final prefix = rest.substring(0, wordMatches.first.start);
        if (prefix.trim().isNotEmpty) buffer.write(prefix);
        for (var i = 0; i < wordMatches.length; i++) {
          final match = wordMatches[i];
          final end =
              i + 1 < wordMatches.length ? wordMatches[i + 1].start : rest.length;
          final wordStart = _stampMs(match) + offsetMs;
          buffer.write('<${_lrcStamp(wordStart)}>');
          buffer.write(rest.substring(match.end, end));
        }
      }
      out.add(buffer.toString().trimRight());
    }
  }

  if (out.isEmpty) return null;
  return out.join('\n');
}

/// Converts canonical enhanced LRC (from [normalizeSyncedLrc]) into the QRC
/// word-timed format the lyric view parses word timings from:
/// `[lineStartMs,lineDurMs]word(startMs,durMs)…`. Lines without word tags
/// become one full-line segment. Returns null when no line carries word
/// tags, so line-only lyrics stay on the plain LRC path (highlight by line,
/// never simulated per word).

/// Fallback for lyrics that have no timestamps at all: spreads plain lines
/// evenly across the known duration so the synced view can still scroll.
/// Only used when no real synced lyrics exist (real timestamps are never
/// replaced by this).
String? synthesizeSyncedLrc(String? plain, int durationSeconds) {
  final cleaned = stripPlainTimestamps(plain);
  if (cleaned == null || durationSeconds <= 0) return null;
  final lines = <String>[];
  for (final line in cleaned.split('\n')) {
    final text = line.trim();
    if (text.isNotEmpty) lines.add(text);
  }
  if (lines.isEmpty) return null;

  // Centisecond steps guarantee strictly increasing stamps after _lrcStamp
  // (which truncates to centiseconds) and keep the last line before the end.
  final stepCs = (durationSeconds * 100) ~/ lines.length;
  if (stepCs < 1) return null;

  final out = <String>[];
  for (var i = 0; i < lines.length; i++) {
    out.add('[${_lrcStamp(i * stepCs * 10)}]${lines[i]}');
  }
  return out.join('\n');
}
String? qrcFromEnhancedLrc(String? enhanced, {int? totalDurationMs}) {
  if (enhanced == null || enhanced.trim().isEmpty) return null;

  final entries = <({int startMs, String rest})>[];
  var anyWords = false;
  for (final rawLine in enhanced.split('\n')) {
    final line = rawLine.trim();
    if (line.isEmpty) continue;
    final stamp = _bracketTime.firstMatch(line);
    if (stamp == null || stamp.start != 0) continue;
    final rest = line.substring(stamp.end);
    if (_wordTime.hasMatch(rest)) anyWords = true;
    entries.add((startMs: _stampMs(stamp), rest: rest));
  }
  if (entries.isEmpty || !anyWords) return null;
  entries.sort((a, b) => a.startMs.compareTo(b.startMs));

  final out = <String>[];
  for (var i = 0; i < entries.length; i++) {
    final entry = entries[i];
    final hasNext = i + 1 < entries.length;
    int lineEnd;
    if (hasNext) {
      lineEnd = entries[i + 1].startMs;
    } else if (totalDurationMs != null && totalDurationMs > entry.startMs) {
      lineEnd = totalDurationMs;
    } else {
      lineEnd = entry.startMs + 3000;
    }
    if (lineEnd <= entry.startMs) lineEnd = entry.startMs + 1;

    // (startMs, text) segments in singing order.
    final segments = <(int, String)>[];
    final rest = entry.rest;
    final wordMatches = _wordTime.allMatches(rest).toList();
    if (wordMatches.isEmpty) {
      if (rest.trim().isNotEmpty) {
        segments.add((entry.startMs, rest.trim()));
      }
    } else {
      final prefix = rest.substring(0, wordMatches.first.start);
      if (prefix.trim().isNotEmpty) {
        segments.add((entry.startMs, prefix));
      }
      for (var w = 0; w < wordMatches.length; w++) {
        final match = wordMatches[w];
        final end =
            w + 1 < wordMatches.length ? wordMatches[w + 1].start : rest.length;
        final text = rest.substring(match.end, end);
        if (text.isEmpty) continue;
        var segStart = _stampMs(match);
        if (segStart < entry.startMs) segStart = entry.startMs;
        segments.add((segStart, text));
      }
    }
    if (segments.isEmpty) continue;

    final buffer = StringBuffer('[${entry.startMs},${lineEnd - entry.startMs}]');
    for (var s = 0; s < segments.length; s++) {
      final segStart = segments[s].$1;
      final segEnd = s + 1 < segments.length ? segments[s + 1].$1 : lineEnd;
      var dur = segEnd - segStart;
      if (dur < 0) dur = 0;
      buffer.write('${segments[s].$2}($segStart,$dur)');
    }
    out.add(buffer.toString());
  }
  return out.isEmpty ? null : out.join('\n');
}

int? _msValue(Object? value) {
  if (value is num) return value.round();
  return int.tryParse(value?.toString() ?? '');
}

String _lrcStamp(int milliseconds) {
  final clamped = milliseconds < 0 ? 0 : milliseconds;
  final minutes = (clamped ~/ 60000).toString().padLeft(2, '0');
  final seconds = ((clamped % 60000) ~/ 1000).toString().padLeft(2, '0');
  final centis = ((clamped % 1000) ~/ 10).toString().padLeft(2, '0');
  return '$minutes:$seconds.$centis';
}

/// Converts an LRCLIB Lyricsfile (YAML) into enhanced LRC text, keeping
/// word-level timings as `<mm:ss.cc>` tags when the per-word text joins
/// back to the line text (otherwise the line is emitted plain, like
/// NickBar). Returns null when the document has no usable lines.
String? lyricsFileToLrc(String raw) {
  try {
    final document = loadYaml(raw);
    if (document is! Map) return null;
    final lines = document['lines'];
    if (lines is! List) return null;
    final buffer = StringBuffer();
    for (final item in lines) {
      if (item is! Map) continue;
      final startMs = _msValue(item['start_ms']);
      final text = item['text']?.toString() ?? '';
      if (startMs == null || text.trim().isEmpty) continue;
      final words = item['words'];
      var wroteWords = false;
      if (words is List && words.isNotEmpty) {
        final parts = <(int, String)>[];
        for (final word in words) {
          if (word is! Map) continue;
          final wordStart = _msValue(word['start_ms']);
          final wordText = word['text']?.toString() ?? '';
          if (wordStart == null || wordText.isEmpty) continue;
          parts.add((wordStart, wordText));
        }
        final joined = parts.map((part) => part.$2).join();
        if (parts.isNotEmpty && joined.trim() == text.trim()) {
          buffer.write('[${_lrcStamp(startMs)}]');
          for (final part in parts) {
            buffer.write('<${_lrcStamp(part.$1)}>${part.$2}');
          }
          wroteWords = true;
        }
      }
      if (!wroteWords) {
        buffer.write('[${_lrcStamp(startMs)}]$text');
      }
      buffer.writeln();
    }
    final result = buffer.toString().trim();
    return result.isEmpty ? null : result;
  } catch (_) {
    return null;
  }
}

/// Builds the user-facing [LyricsResult] for a candidate, preferring a
/// Lyricsfile conversion over legacy synced LRC, then plain text.
LyricsResult? lyricsResultFromCandidate(LyricsCandidate candidate) {
  final fromFile = candidate.lyricsFile != null
      ? lyricsFileToLrc(candidate.lyricsFile!)
      : null;
  final synced = fromFile ?? candidate.syncedLyrics;
  // Always guarantee clean, full text — synced-only sources (embedded LRC,
  // .lrc sidecars, LRCLIB synced rows) carry no plainLyrics of their own.
  final plain = stripPlainTimestamps(candidate.plainLyrics) ??
      stripPlainTimestamps(synced);
  if ((synced?.trim().isEmpty ?? true) && (plain?.isEmpty ?? true)) {
    return null;
  }
  return LyricsResult(
    source: 'lrclib',
    synced: synced,
    plain: plain,
    candidateTitle: candidate.trackName.isEmpty ? null : candidate.trackName,
    candidateArtist:
        candidate.artistName.isEmpty ? null : candidate.artistName,
    candidateAlbum: candidate.albumName.isEmpty ? null : candidate.albumName,
    durationSeconds: candidate.durationSeconds,
    wordSync: candidate.hasWordSync || (fromFile?.contains('<') ?? false),
  );
}

/// Lyrics lookup with embedded-tag priority, an on-disk cache and LRCLIB
/// fallback. All failures degrade to null so playback never blocks.
class LyricsService {
  LyricsService({
    AudioMetadataService? audioMetadata,
    Future<Directory> Function()? documentsDirectory,
    HttpClient Function()? httpClientFactory,
  })  : _audioMetadata = audioMetadata ?? AudioMetadataService(),
        _documentsDirectory =
            documentsDirectory ?? getApplicationDocumentsDirectory,
        _httpClientFactory = httpClientFactory ?? HttpClient.new;

  static const String cacheFolder = 'lyrics_cache';
  static const Duration networkTimeout = Duration(seconds: 8);
  static const Duration negativeCacheLifetime = Duration(days: 7);

  /// Bumped when the search strategy changes so stale "not found" entries
  /// written by an older strategy are ignored while cached lyrics are kept.
  static const int queryVersion = 4;

  final AudioMetadataService _audioMetadata;
  final Future<Directory> Function() _documentsDirectory;
  final HttpClient Function() _httpClientFactory;

  Future<LyricsResult?> fetchLyrics(
    LibraryTrack track, {
    bool forceRefresh = false,
    bool allowNetwork = true,
  }) async {
    if (kIsWeb) return null;
    File? cacheFile;
    try {
      final docs = await _documentsDirectory();
      final dir = Directory('${docs.path}/$cacheFolder');
      if (!dir.existsSync()) await dir.create(recursive: true);
      cacheFile = File('${dir.path}/${_cacheFileName(track)}');
    } catch (_) {
      cacheFile = null;
    }

    if (!forceRefresh && cacheFile != null) {
      final cached = _readCache(cacheFile);
      if (cached.result != null) return cached.result;
      if (cached.freshNegative) {
        // A cached "not found" must never hide lyrics embedded in the file
        // or sitting next to it as a sidecar.
        final embeddedNegative = _embeddedResult(_readTags(track));
        if (embeddedNegative != null) {
          await _writeCache(cacheFile, embeddedNegative);
          return embeddedNegative;
        }
        final sidecarNegative = _readSidecar(track);
        if (sidecarNegative != null) {
          await _writeCache(cacheFile, sidecarNegative);
          return sidecarNegative;
        }
        return null;
      }
    }

    final tags = _readTags(track);
    final embedded = _embeddedResult(tags);
    if (embedded != null) {
      await _writeCache(cacheFile, embedded);
      return embedded;
    }

    final sidecar = _readSidecar(track);
    if (sidecar != null) {
      await _writeCache(cacheFile, sidecar);
      return sidecar;
    }

    if (!allowNetwork) return null;

    final lookup = await _fetchFromLrclib(track, album: tags?.album);
    // Only a definitive "not found" is cached: a timeout or network error must
    // not poison the cache for a week and hide the lyrics later.
    if (lookup.reachable) await _writeCache(cacheFile, lookup.result);
    return lookup.result;
  }

  AudioTagInfo? _readTags(LibraryTrack track) {
    try {
      final file = File(track.filePath);
      if (!file.existsSync()) return null;
      return _audioMetadata.read(file, getImage: false);
    } catch (_) {
      return null;
    }
  }

  LyricsResult? _embeddedResult(AudioTagInfo? tags) {
    final lyrics = tags?.lyrics?.trim();
    if (lyrics == null || lyrics.isEmpty) return null;
    return LyricsResult(
      source: 'embedded',
      synced: looksLikeLrc(lyrics) ? lyrics : null,
      plain: stripPlainTimestamps(lyrics),
    );
  }

  /// Same-folder lyrics file (`<song>.lrc` / `<song>.txt` next to the audio),
  /// the convention NickBar and most desktop players use.
  LyricsResult? _readSidecar(LibraryTrack track) {
    try {
      final file = File(track.filePath);
      final name = file.uri.pathSegments.isEmpty
          ? ''
          : file.uri.pathSegments.last;
      final dot = name.lastIndexOf('.');
      final base = dot > 0 ? name.substring(0, dot) : name;
      if (base.isEmpty) return null;
      for (final extension in const <String>['lrc', 'txt']) {
        final candidate = File('${file.parent.path}/$base.$extension');
        if (!candidate.existsSync()) continue;
        final text = candidate.readAsStringSync().trim();
        if (text.isEmpty) continue;
        return LyricsResult(
          source: 'sidecar',
          synced: looksLikeLrc(text) ? text : null,
          plain: stripPlainTimestamps(text),
        );
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Tries LRCLIB in order: exact `/api/get` (cleaned title/artist + album
  /// + duration, like NickBar), then the structured search, then the
  /// free-text endpoint once when the structured search reached the server
  /// but nothing matched. [reachable] says whether a null result is a
  /// definitive "not found" (safe to cache) or a failed lookup.
  Future<_LrclibLookup> _fetchFromLrclib(
    LibraryTrack track, {
    String? album,
  }) async {
    final query = lyricsSearchQuery(track.title, track.artist);
    if (query.title.isEmpty) {
      return const _LrclibLookup(null, reachable: false);
    }
    // Score against the cleaned names too, so a good match is not rejected
    // just because the video title carried "[OFFICIAL LYRIC VIDEO]".
    final scoringTrack = track.copyWith(
      title: query.title,
      artist: query.artist.isEmpty ? track.artist : query.artist,
    );

    final exact = await _fetchExact(scoringTrack, album: album);
    if (exact.result != null) return exact;

    final primaryParams = <String, String>{'track_name': query.title};
    if (query.artist.isNotEmpty) primaryParams['artist_name'] = query.artist;
    final primary =
        await _searchLrclib(scoringTrack, primaryParams, album: album);
    if (!primary.reachable || primary.result != null) return primary;

    // The structured search reached LRCLIB but no candidate matched; try the
    // free-text endpoint once before giving up.
    final freeText = '${query.title} ${query.artist}'.trim();
    if (freeText.isEmpty) return primary;
    final fallback = await _searchLrclib(
      scoringTrack,
      <String, String>{'q': freeText},
      album: album,
    );
    return fallback.reachable ? fallback : primary;
  }

  Future<_LrclibLookup> _fetchExact(
    LibraryTrack scoringTrack, {
    String? album,
  }) async {
    final artist = normalizeLyricText(scoringTrack.artist);
    if (scoringTrack.title.trim().isEmpty ||
        artist.isEmpty ||
        artist == 'unknown artist') {
      return const _LrclibLookup(null, reachable: false);
    }
    final params = <String, String>{
      'track_name': scoringTrack.title,
      'artist_name': scoringTrack.artist,
      if (album != null && album.trim().isNotEmpty)
        'album_name': album.trim(),
      if (scoringTrack.durationMs > 0)
        'duration': (scoringTrack.durationMs / 1000).round().toString(),
    };
    final (decoded, reachable) =
        await _getJson(Uri.https('lrclib.net', '/api/get', params));
    if (!reachable) return const _LrclibLookup(null, reachable: false);
    if (decoded is! Map) {
      return const _LrclibLookup(null, reachable: true);
    }
    final candidate =
        LyricsCandidate.fromJson(Map<String, dynamic>.from(decoded));
    if (scoreLyricsCandidate(
          candidate,
          scoringTrack,
          trackAlbum: album,
        ) ==
        null) {
      return const _LrclibLookup(null, reachable: true);
    }
    return _LrclibLookup(
      lyricsResultFromCandidate(candidate),
      reachable: true,
    );
  }

  Future<_LrclibLookup> _searchLrclib(
    LibraryTrack scoringTrack,
    Map<String, String> params, {
    String? album,
  }) async {
    final (decoded, reachable) =
        await _getJson(Uri.https('lrclib.net', '/api/search', params));
    if (!reachable) return const _LrclibLookup(null, reachable: false);
    if (decoded is! List) {
      return const _LrclibLookup(null, reachable: false);
    }

    final candidates = <LyricsCandidate>[];
    for (final item in decoded) {
      if (item is Map) {
        try {
          candidates.add(
            LyricsCandidate.fromJson(Map<String, dynamic>.from(item)),
          );
        } catch (_) {
          // Ignore malformed entries.
        }
      }
    }
    final best =
        bestLyricsCandidate(candidates, scoringTrack, trackAlbum: album);
    if (best == null) return const _LrclibLookup(null, reachable: true);
    return _LrclibLookup(
      lyricsResultFromCandidate(best),
      reachable: true,
    );
  }

  /// GETs JSON from LRCLIB. The bool says whether a null result is a
  /// definitive answer (200 with a body, or 404) rather than a failed
  /// lookup, matching [_LrclibLookup.reachable].
  Future<(Object?, bool)> _getJson(Uri uri) async {
    final client = _httpClientFactory();
    try {
      final request = await client.getUrl(uri).timeout(networkTimeout);
      request.headers.set(HttpHeaders.userAgentHeader, 'Sonora/1.0.0');
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close().timeout(networkTimeout);
      if (response.statusCode == HttpStatus.notFound) return (null, true);
      if (response.statusCode != HttpStatus.ok) return (null, false);
      final body =
          await response.transform(utf8.decoder).join().timeout(networkTimeout);
      return (jsonDecode(body), true);
    } catch (_) {
      return (null, false);
    } finally {
      client.close(force: true);
    }
  }

  /// A fresh negative cache suppresses the network; an expired one allows a
  /// retry without deleting the file.
  _CacheRead _readCache(File file) {
    try {
      if (!file.existsSync()) return const _CacheRead();
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is! Map) return const _CacheRead();
      if (decoded['notFound'] == true) {
        final version =
            int.tryParse(decoded['queryVersion']?.toString() ?? '');
        if (version != queryVersion) return const _CacheRead();
        final cachedAt =
            DateTime.tryParse(decoded['cachedAt']?.toString() ?? '');
        final fresh = cachedAt != null &&
            DateTime.now().difference(cachedAt) <= negativeCacheLifetime;
        return _CacheRead(freshNegative: fresh);
      }
      final result = LyricsResult.fromJson(Map<String, dynamic>.from(decoded));
      return _CacheRead(result: result.hasLyrics ? result : null);
    } catch (_) {
      return const _CacheRead();
    }
  }

  Future<void> _writeCache(File? file, LyricsResult? result) async {
    if (file == null) return;
    try {
      final payload = result?.toJson() ??
          <String, dynamic>{
            'notFound': true,
            'queryVersion': queryVersion,
            'cachedAt': DateTime.now().toIso8601String(),
          };
      await file.writeAsString(jsonEncode(payload), flush: true);
    } catch (_) {
      // Caching is best-effort.
    }
  }

  String _cacheFileName(LibraryTrack track) {
    final safe = sanitizeFileName(track.id, fallback: 'track')
        .replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    return '${safe}_${_fnv1a(track.id)}.json';
  }
}

int _fnv1a(String value) {
  var hash = 0x811c9dc5;
  for (final code in value.codeUnits) {
    hash ^= code;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return hash;
}

class _CacheRead {
  const _CacheRead({this.result, this.freshNegative = false});

  final LyricsResult? result;
  final bool freshNegative;
}

class _LrclibLookup {
  const _LrclibLookup(this.result, {required this.reachable});

  /// Lyrics found, or null when the provider had no usable match.
  final LyricsResult? result;

  /// True when LRCLIB answered with a well-formed response, so a null
  /// [result] means "definitively not found" instead of "lookup failed".
  final bool reachable;
}
