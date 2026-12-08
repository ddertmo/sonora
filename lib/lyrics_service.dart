import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'audio_metadata_service.dart';
import 'models.dart';

/// One LRCLIB search result. `syncedLyrics` is an LRC document; `plainLyrics`
/// is untimed text.
class LyricsCandidate {
  const LyricsCandidate({
    required this.trackName,
    required this.artistName,
    this.durationSeconds = 0,
    this.syncedLyrics,
    this.plainLyrics,
  });

  final String trackName;
  final String artistName;
  final int durationSeconds;
  final String? syncedLyrics;
  final String? plainLyrics;

  bool get hasSynced => syncedLyrics?.trim().isNotEmpty ?? false;
  bool get hasPlain => plainLyrics?.trim().isNotEmpty ?? false;

  factory LyricsCandidate.fromJson(Map<String, dynamic> json) {
    final duration = json['duration'];
    return LyricsCandidate(
      trackName: json['trackName']?.toString() ?? '',
      artistName: json['artistName']?.toString() ?? '',
      durationSeconds: duration is num
          ? duration.round()
          : int.tryParse(duration?.toString() ?? '') ?? 0,
      syncedLyrics: _nonEmpty(json['syncedLyrics']),
      plainLyrics: _nonEmpty(json['plainLyrics']),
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
    this.durationSeconds = 0,
  });

  final String source;
  final String? synced;
  final String? plain;
  final String? candidateTitle;
  final String? candidateArtist;
  final int durationSeconds;

  bool get isSynced => synced?.trim().isNotEmpty ?? false;
  bool get hasLyrics => isSynced || (plain?.trim().isNotEmpty ?? false);

  Map<String, dynamic> toJson() => <String, dynamic>{
        'source': source,
        'synced': synced,
        'plain': plain,
        'candidateTitle': candidateTitle,
        'candidateArtist': candidateArtist,
        'durationSeconds': durationSeconds,
        'cachedAt': DateTime.now().toIso8601String(),
      };

  factory LyricsResult.fromJson(Map<String, dynamic> json) {
    return LyricsResult(
      source: json['source']?.toString() ?? 'lrclib',
      synced: _nonEmpty(json['synced']),
      plain: _nonEmpty(json['plain']),
      candidateTitle: _nonEmpty(json['candidateTitle']),
      candidateArtist: _nonEmpty(json['candidateArtist']),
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

/// Lowercases and strips bracketed suffixes so "Song (Remastered)" and
/// "Song [Official Video]" both normalize to "song".
String normalizeLyricText(String value) {
  var text = value.toLowerCase();
  text = text.replaceAll(RegExp(r'\([^)]*\)|\[[^\]]*\]'), ' ');
  text = text.replaceAll(RegExp(r'&'), ' and ');
  text = text.replaceAll(RegExp(r'[^a-z0-9]+'), ' ');
  return text.trim().replaceAll(RegExp(r'\s+'), ' ');
}

/// Scores a candidate for [track]; returns null when it must be rejected.
///
/// A synced LRC always outranks plain text. Titles must match (exact or one
/// containing the other), and a known duration more than five seconds away is
/// rejected so live/remix versions do not win by title alone.
int? scoreLyricsCandidate(LyricsCandidate candidate, LibraryTrack track) {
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

  if (candidate.hasSynced) score += 1000;
  return score;
}

LyricsCandidate? bestLyricsCandidate(
  List<LyricsCandidate> candidates,
  LibraryTrack track,
) {
  LyricsCandidate? best;
  var bestScore = -1;
  var bestDiff = double.infinity;
  for (final candidate in candidates) {
    final score = scoreLyricsCandidate(candidate, track);
    if (score == null || score < bestScore) continue;
    final diff = track.durationMs > 0 && candidate.durationSeconds > 0
        ? (track.durationMs / 1000 - candidate.durationSeconds).abs()
        : 0.0;
    if (score == bestScore && diff >= bestDiff) continue;
    best = candidate;
    bestScore = score;
    bestDiff = diff;
  }
  return best;
}

bool looksLikeLrc(String value) =>
    RegExp(r'\[\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?\]').hasMatch(value);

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
      if (cached.freshNegative) return null;
      if (cached.result != null) return cached.result;
    }

    final embedded = _readEmbedded(track);
    if (embedded != null) {
      await _writeCache(cacheFile, embedded);
      return embedded;
    }

    if (!allowNetwork) return null;

    final remote = await _fetchFromLrclib(track);
    await _writeCache(cacheFile, remote);
    return remote;
  }

  LyricsResult? _readEmbedded(LibraryTrack track) {
    try {
      final file = File(track.filePath);
      if (!file.existsSync()) return null;
      final lyrics = _audioMetadata.read(file, getImage: false)?.lyrics?.trim();
      if (lyrics == null || lyrics.isEmpty) return null;
      return LyricsResult(
        source: 'embedded',
        synced: looksLikeLrc(lyrics) ? lyrics : null,
        plain: looksLikeLrc(lyrics) ? null : lyrics,
      );
    } catch (_) {
      return null;
    }
  }

  Future<LyricsResult?> _fetchFromLrclib(LibraryTrack track) async {
    final client = _httpClientFactory();
    try {
      final uri = Uri.https('lrclib.net', '/api/search', <String, String>{
        'track_name': track.title,
        'artist_name': track.artist,
      });
      final request = await client.getUrl(uri).timeout(networkTimeout);
      request.headers.set(HttpHeaders.userAgentHeader, 'Sonora/1.0.0');
      final response = await request.close().timeout(networkTimeout);
      if (response.statusCode != HttpStatus.ok) return null;
      final body =
          await response.transform(utf8.decoder).join().timeout(networkTimeout);
      final decoded = jsonDecode(body);
      if (decoded is! List) return null;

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
      final best = bestLyricsCandidate(candidates, track);
      if (best == null) return null;
      return LyricsResult(
        source: 'lrclib',
        synced: best.hasSynced ? best.syncedLyrics : null,
        plain: best.hasSynced
            ? (best.hasPlain ? best.plainLyrics : null)
            : best.plainLyrics,
        candidateTitle: best.trackName,
        candidateArtist: best.artistName,
        durationSeconds: best.durationSeconds,
      );
    } catch (_) {
      return null;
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
