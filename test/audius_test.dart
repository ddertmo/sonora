import 'package:flutter_test/flutter_test.dart';
import 'package:sonora/audius_service.dart';

Map<String, dynamic> _trackJson({
  String id = 'abc123XYZ',
  String title = 'Public Song',
  String artist = 'Public Artist',
  bool unlisted = false,
  bool available = true,
  bool streamable = true,
  bool streamGated = false,
  Object? streamConditions,
  Object? accessStream = true,
  bool downloadable = true,
  bool downloadGated = false,
  Object? downloadConditions,
  Object? accessDownload = true,
  String downloadUrl = 'https://download.audius.co/file.mp3',
}) {
  return <String, dynamic>{
    'id': id,
    'title': title,
    'user': <String, dynamic>{'name': artist},
    'is_unlisted': unlisted,
    'is_available': available,
    'is_streamable': streamable,
    'is_stream_gated': streamGated,
    'stream_conditions': streamConditions,
    'access': <String, dynamic>{
      'stream': accessStream,
      'download': accessDownload,
    },
    'is_downloadable': downloadable,
    'is_download_gated': downloadGated,
    'download_conditions': downloadConditions,
    'download': <String, dynamic>{'url': downloadUrl},
    'stream': <String, dynamic>{'url': 'https://stream.audius.co/$id.mp3'},
    'permalink': '/publicartist/public-song',
    'album_name': 'Public Album',
    'duration': 187,
    'artwork': <String, dynamic>{
      '150x150': 'https://example.com/150.jpg',
      '480x480': 'https://example.com/480.jpg',
      '1000x1000': 'https://example.com/1000.jpg',
    },
    'orig_filename': 'public-song.mp3',
  };
}

void main() {
  group('Audius track parsing', () {
    test('parses a public streamable and downloadable track', () {
      final track = parseAudiusTrack(_trackJson());
      expect(track, isNotNull);
      expect(track!.title, 'Public Song');
      expect(track.artist, 'Public Artist');
      expect(track.album, 'Public Album');
      expect(track.durationMs, 187000);
      expect(track.artworkUrl, 'https://example.com/480.jpg');
      expect(track.canStream, isTrue);
      expect(track.canDownload, isTrue);
    });

    test('filters unlisted and unavailable tracks', () {
      expect(parseAudiusTrack(_trackJson(unlisted: true)), isNull);
      expect(parseAudiusTrack(_trackJson(available: false)), isNull);
    });

    test('filters malformed ids and missing artist', () {
      expect(parseAudiusTrack(_trackJson(id: 'not a valid id!')), isNull);
      expect(parseAudiusTrack(_trackJson(artist: '')), isNull);
    });

    test('gated tracks are neither streamable nor downloadable', () {
      final gated = parseAudiusTrack(_trackJson(streamGated: true));
      expect(gated?.canStream, isFalse);
      final gatedDownload = parseAudiusTrack(_trackJson(downloadGated: true));
      expect(gatedDownload?.canDownload, isFalse);
      expect(audiusPublicDownloadUrl(_trackJson(downloadGated: true)), isNull);
    });

    test('download url is only returned for publicly downloadable tracks', () {
      expect(
        audiusPublicDownloadUrl(_trackJson()),
        'https://download.audius.co/file.mp3',
      );
      expect(
        audiusPublicDownloadUrl(_trackJson(accessDownload: false)),
        isNull,
      );
      expect(
        audiusPublicDownloadUrl(
          _trackJson(downloadUrl: 'http://insecure.example.com/f.mp3'),
        ),
        isNull,
      );
    });

    test('preview track carries the stream url and Audius source', () {
      final track = parseAudiusTrack(_trackJson())!;
      final preview = track.previewTrack('https://stream.audius.co/abc.mp3');
      expect(preview.id, 'audius:abc123XYZ');
      expect(preview.streamUrl, 'https://stream.audius.co/abc.mp3');
      expect(preview.sourceUrl, 'https://audius.co/publicartist/public-song');
      expect(preview.thumbnailUrl, 'https://example.com/480.jpg');
    });
  });
}
