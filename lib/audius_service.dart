import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'models.dart';

/// One Audius track, as returned by the public Audius API
/// (`GET /v1/tracks/search`). Eligibility flags mirror Audius's own
/// public-stream / public-download gates: unlisted, unavailable, gated, or
/// access-restricted tracks are never offered to the player/downloader.
class AudiusTrack {
  const AudiusTrack({
    required this.id,
    required this.title,
    required this.artist,
    required this.durationMs,
    this.album = '',
    this.artworkUrl,
    this.permalink = '',
    this.canStream = false,
    this.canDownload = false,
  });

  final String id;
  final String title;
  final String artist;
  final String album;
  final int durationMs;
  final String? artworkUrl;
  final String permalink;
  final bool canStream;
  final bool canDownload;

  String get durationLabel => formatDuration(durationMs);

  /// Transient library track used for in-app preview playback. It lives
  /// only in the player queue (never in the on-disk library) and plays
  /// from [streamUrl] instead of a file.
  LibraryTrack previewTrack(String streamUrl) {
    return LibraryTrack(
      id: 'audius:$id',
      filePath: '',
      fileName: '$artist - $title',
      title: title,
      artist: artist,
      durationMs: durationMs,
      addedAt: DateTime.fromMillisecondsSinceEpoch(0),
      format: AudioFormat.mp3,
      sizeBytes: 0,
      sourceUrl: permalink.startsWith('/')
          ? 'https://audius.co$permalink'
          : permalink,
      thumbnailUrl: artworkUrl,
      streamUrl: streamUrl,
    );
  }
}

class AudiusException implements Exception {
  const AudiusException(this.message);

  final String message;

  @override
  String toString() => message;
}

final RegExp _audiusIdPattern = RegExp(r'^[A-Za-z0-9]{1,32}$');

bool _httpsUrl(Object? value) {
  final uri = Uri.tryParse(value?.toString() ?? '');
  return uri != null &&
      uri.scheme == 'https' &&
      uri.host.isNotEmpty &&
      uri.userInfo.isEmpty;
}

/// Parses one Audius track object. Returns null for tracks that are
/// unlisted, unavailable, malformed, or missing title/artist.
AudiusTrack? parseAudiusTrack(Map<String, dynamic> json) {
  final id = json['id']?.toString() ?? '';
  final title = json['title']?.toString().trim() ?? '';
  final user = json['user'];
  final artist = user is Map ? (user['name']?.toString().trim() ?? '') : '';
  if (!_audiusIdPattern.hasMatch(id) || title.isEmpty || artist.isEmpty) {
    return null;
  }
  if (json['is_unlisted'] == true || json['is_available'] == false) {
    return null;
  }

  final access = json['access'];
  final accessStream = access is Map ? access['stream'] : null;
  final accessDownload = access is Map ? access['download'] : null;
  final canStream =
      json['is_streamable'] == true &&
      json['is_available'] != false &&
      json['is_unlisted'] != true &&
      json['is_stream_gated'] != true &&
      json['stream_conditions'] == null &&
      accessStream != false;
  final canDownload =
      json['is_downloadable'] == true &&
      accessDownload == true &&
      json['is_download_gated'] != true &&
      json['download_conditions'] == null;

  String? artworkUrl;
  final artwork = json['artwork'];
  if (artwork is Map) {
    for (final key in const <String>['480x480', '150x150', '1000x1000']) {
      final value = artwork[key]?.toString() ?? '';
      if (_httpsUrl(value)) {
        artworkUrl = value;
        break;
      }
    }
  }

  final duration = json['duration'];
  final seconds = duration is num
      ? duration.toInt()
      : int.tryParse(duration?.toString() ?? '') ?? 0;

  return AudiusTrack(
    id: id,
    title: title,
    artist: artist,
    album: json['album_name']?.toString().trim() ?? '',
    durationMs: seconds.clamp(0, 86400) * 1000,
    artworkUrl: artworkUrl,
    permalink: json['permalink']?.toString() ?? '',
    canStream: canStream,
    canDownload: canDownload,
  );
}

/// Re-checks a freshly fetched track JSON for a public download URL and
/// returns it, or null when the track is gated. Kept separate from
/// [parseAudiusTrack] so downloads always re-verify eligibility.
String? audiusPublicDownloadUrl(Map<String, dynamic> json) {
  final track = parseAudiusTrack(json);
  if (track == null || !track.canDownload) return null;
  final download = json['download'];
  final url = download is Map ? download['url']?.toString() ?? '' : '';
  return _httpsUrl(url) ? url : null;
}

/// Thin client for the public Audius API, used by the Discover screen.
/// Search results can be streamed in-app (when publicly streamable) or
/// downloaded into the Sonora library (when publicly downloadable).
class AudiusService {
  AudiusService({
    HttpClient Function()? httpClientFactory,
    Future<Directory> Function()? temporaryDirectory,
  }) : _httpClientFactory = httpClientFactory ?? HttpClient.new,
       _temporaryDirectory = temporaryDirectory ?? getTemporaryDirectory;

  static const String apiBase = 'https://api.audius.co/v1/tracks';
  static const String appName = 'Sonora';
  static const Duration networkTimeout = Duration(seconds: 15);
  static const int maxDownloadBytes = 250 * 1024 * 1024;

  final HttpClient Function() _httpClientFactory;
  final Future<Directory> Function() _temporaryDirectory;

  Future<List<AudiusTrack>> search(
    String query, {
    int offset = 0,
    int limit = 30,
  }) async {
    final uri = Uri.parse('$apiBase/search').replace(
      queryParameters: <String, String>{
        'query': query,
        'limit': '$limit',
        'offset': '$offset',
        'app_name': appName,
      },
    );
    final decoded = await _getJson(uri);
    final data = decoded is Map ? decoded['data'] : null;
    if (data is! List) return const <AudiusTrack>[];
    final tracks = <AudiusTrack>[];
    final seen = <String>{};
    for (final item in data) {
      if (item is! Map) continue;
      final track = parseAudiusTrack(Map<String, dynamic>.from(item));
      if (track == null || !seen.add(track.id)) continue;
      tracks.add(track);
    }
    return tracks;
  }

  /// Resolves a playable stream URL for a publicly streamable track,
  /// re-checking eligibility against a fresh track payload.
  Future<String> resolveStreamUrl(AudiusTrack track) async {
    final json = await _trackJson(track.id);
    final fresh = parseAudiusTrack(json);
    if (fresh == null || !fresh.canStream) {
      throw const AudiusException('This track cannot be streamed.');
    }
    final stream = json['stream'];
    final url = stream is Map ? stream['url']?.toString() ?? '' : '';
    if (_httpsUrl(url)) return url;
    return '$apiBase/${track.id}/stream?app_name=$appName';
  }

  /// Downloads a publicly downloadable track to a temp file. The caller
  /// imports the returned file into the library (which copies it to the
  /// library folder and creates the [LibraryTrack]).
  Future<File> download(
    AudiusTrack track, {
    void Function(double? progress)? onProgress,
  }) async {
    final json = await _trackJson(track.id);
    final url = audiusPublicDownloadUrl(json);
    if (url == null) {
      throw const AudiusException('This track cannot be downloaded.');
    }
    final client = _httpClientFactory();
    IOSink? sink;
    File? output;
    try {
      final request = await client
          .getUrl(Uri.parse(url))
          .timeout(networkTimeout);
      request.headers.set(HttpHeaders.userAgentHeader, 'Sonora/1.0.0');
      final response = await request.close().timeout(networkTimeout);
      if (response.statusCode != HttpStatus.ok) {
        throw AudiusException('Download failed (${response.statusCode}).');
      }
      final declared = response.contentLength;
      if (declared > maxDownloadBytes) {
        throw const AudiusException('This track is too large to download.');
      }
      final dir = await _temporaryDirectory();
      final extension = _downloadExtension(json, response);
      output = File('${dir.path}/audius-${track.id}.$extension');
      sink = output.openWrite();
      var received = 0;
      await for (final chunk in response.timeout(networkTimeout)) {
        received += chunk.length;
        if (received > maxDownloadBytes) {
          throw const AudiusException('This track is too large to download.');
        }
        sink.add(chunk);
        if (declared > 0) {
          final fraction = received / declared;
          onProgress?.call(fraction > 1 ? 1.0 : fraction);
        } else {
          onProgress?.call(null);
        }
      }
      await sink.flush();
      await sink.close();
      sink = null;
      if (received == 0 || (declared > 0 && received != declared)) {
        throw const AudiusException('Download was incomplete.');
      }
      return output;
    } catch (_) {
      await sink?.close();
      try {
        await output?.delete();
      } catch (_) {
        // Best-effort cleanup.
      }
      rethrow;
    } finally {
      client.close(force: true);
    }
  }

  String _downloadExtension(
    Map<String, dynamic> json,
    HttpClientResponse response,
  ) {
    final original = json['orig_filename']?.toString() ?? '';
    final dot = original.lastIndexOf('.');
    final ext = dot >= 0 ? original.substring(dot + 1).toLowerCase() : '';
    const allowed = <String>{
      'mp3',
      'm4a',
      'wav',
      'flac',
      'aac',
      'opus',
      'ogg',
      'oga',
    };
    if (allowed.contains(ext)) return ext == 'oga' ? 'ogg' : ext;
    final mime = response.headers.contentType?.mimeType ?? '';
    return switch (mime) {
      'audio/flac' => 'flac',
      'audio/wav' => 'wav',
      'audio/aac' => 'aac',
      'audio/mp4' => 'm4a',
      'audio/ogg' => 'ogg',
      _ => 'mp3',
    };
  }

  Future<Map<String, dynamic>> _trackJson(String id) async {
    if (!_audiusIdPattern.hasMatch(id)) {
      throw const AudiusException('Invalid track.');
    }
    final uri = Uri.parse('$apiBase/$id')
        .replace(queryParameters: const <String, String>{'app_name': appName});
    final decoded = await _getJson(uri);
    final data = decoded is Map ? decoded['data'] : null;
    if (data is! Map) {
      throw const AudiusException('Could not load this track from Audius.');
    }
    final json = Map<String, dynamic>.from(data);
    if (json['id']?.toString() != id) {
      throw const AudiusException('Unexpected track from Audius.');
    }
    return json;
  }

  Future<Object?> _getJson(Uri uri) async {
    final client = _httpClientFactory();
    try {
      final request = await client.getUrl(uri).timeout(networkTimeout);
      request.headers.set(HttpHeaders.userAgentHeader, 'Sonora/1.0.0');
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close().timeout(networkTimeout);
      if (response.statusCode != HttpStatus.ok) {
        throw AudiusException(
          'Audius request failed (${response.statusCode}).',
        );
      }
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(networkTimeout);
      return jsonDecode(body);
    } on AudiusException {
      rethrow;
    } catch (error) {
      throw AudiusException('Could not reach Audius: $error');
    } finally {
      client.close(force: true);
    }
  }
}
