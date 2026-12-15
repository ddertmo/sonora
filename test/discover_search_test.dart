import 'package:flutter_test/flutter_test.dart';
import 'package:sonora/models.dart';
import 'package:sonora/ytdlp_service.dart';

void main() {
  group('ytSearchInput', () {
    test('builds a ytsearch input with a default limit', () {
      expect(ytSearchInput('cats'), 'ytsearch12:cats');
    });

    test('collapses whitespace and keeps unicode text', () {
      expect(
        ytSearchInput('  feline   friends  '),
        'ytsearch12:feline friends',
      );
      expect(ytSearchInput('café  ☕'), 'ytsearch12:café ☕');
    });

    test('clamps the limit to 1..25', () {
      expect(ytSearchInput('x', limit: 0), 'ytsearch1:x');
      expect(ytSearchInput('x', limit: 99), 'ytsearch25:x');
    });

    test('rejects a blank query without a native call', () {
      expect(() => ytSearchInput('   '), throwsA(isA<SonoraException>()));
    });
  });

  group('parseVideoSearchResults', () {
    test('returns an empty list for null, blank or malformed JSON', () {
      expect(parseVideoSearchResults(null), isEmpty);
      expect(parseVideoSearchResults(''), isEmpty);
      expect(parseVideoSearchResults('not json'), isEmpty);
      expect(parseVideoSearchResults('{}'), isEmpty);
      expect(parseVideoSearchResults('{"entries":"nope"}'), isEmpty);
    });

    test('parses entries with absolute urls and varied field names', () {
      const raw = '''
      {"entries":[
        {"id":"abc","title":"First","channel":"Chan A","duration":125,
         "webpage_url":"https://www.youtube.com/watch?v=abc",
         "thumbnail":"https://img/abc.jpg"},
        {"id":"def","fulltitle":"Second","uploader":"Chan B",
         "duration":"201","url":"https://www.youtube.com/watch?v=def"}
      ]}
      ''';
      final results = parseVideoSearchResults(raw);
      expect(results.length, 2);
      expect(results.first.title, 'First');
      expect(results.first.uploader, 'Chan A');
      expect(results.first.webpageUrl, 'https://www.youtube.com/watch?v=abc');
      expect(results.first.durationSeconds, 125);
      expect(results.first.thumbnail, 'https://img/abc.jpg');
      expect(results[1].title, 'Second');
      expect(results[1].webpageUrl, 'https://www.youtube.com/watch?v=def');
      expect(results[1].durationSeconds, 201);
    });

    test('falls back to a watch url for id-only entries', () {
      final results = parseVideoSearchResults('{"entries":[{"id":"xyz"}]}');
      expect(results.single.webpageUrl, 'https://www.youtube.com/watch?v=xyz');
      expect(results.single.title, 'Untitled');
      expect(results.single.uploader, 'Unknown channel');
      expect(results.single.durationSeconds, 0);
      expect(
        results.single.thumbnail,
        'https://i.ytimg.com/vi/xyz/hqdefault.jpg',
      );
    });

    test('skips malformed entries and non-map items', () {
      final results = parseVideoSearchResults(
        '{"entries":[null, 7, "text", {"title":"no id"}, '
        '{"id":"ok","title":"Ok"}]}',
      );
      expect(results.length, 1);
      expect(results.single.title, 'Ok');
    });

    test('uses thumbnails[] when no direct thumbnail is present', () {
      const raw = '''
      {"entries":[{"id":"abc","title":"Video",
        "thumbnails":[{"url":"http://i.ytimg.com/small.jpg"},
                      {"url":"https://i.ytimg.com/large.jpg"}],
        "channel":"Chan"}]}
      ''';
      final result = parseVideoSearchResults(raw).single;
      expect(result.thumbnail, 'https://i.ytimg.com/large.jpg');
      expect(result.webpageUrl, 'https://www.youtube.com/watch?v=abc');
    });

    test('normalizes a bare video id url and upgrades http thumbnails', () {
      final result = parseVideoSearchResults(
        '{"entries":[{"id":"dQw4w9WgXcQ","url":"dQw4w9WgXcQ",'
        '"thumbnail":"http://img/x.jpg"}]}',
      ).single;
      expect(result.webpageUrl, 'https://www.youtube.com/watch?v=dQw4w9WgXcQ');
      expect(result.thumbnail, 'https://img/x.jpg');
    });

    test('reads explicit artist/creator metadata ahead of the channel', () {
      const raw = '''
      {"entries":[{"id":"a","title":"Some Song","channel":"Cover Channel",
        "artist":"Real Artist","duration":10}]}
      ''';
      final result = parseVideoSearchResults(raw).single;
      expect(result.artist, 'Real Artist');
      expect(result.displayArtist, 'Real Artist');
    });
  });

  group('displayArtist inference', () {
    test('splits a clean "Artist - Title" prefix and strips video noise', () {
      final video = VideoInfoModel(
        title: 'Adele - Hello (Official Video)',
        uploader: 'Adele - Topic',
        webpageUrl: 'https://www.youtube.com/watch?v=x',
      );
      expect(video.displayArtist, 'Adele');
    });

    test('does not report the cover uploader as the original artist', () {
      final video = VideoInfoModel(
        title: 'Adele - Hello (Cover by Some Cover Guy)',
        uploader: 'Some Cover Guy',
        webpageUrl: 'https://www.youtube.com/watch?v=x',
      );
      expect(video.displayArtist, 'Adele');
      expect(video.displayArtist, isNot('Some Cover Guy'));
    });

    test('cleans Topic and VEVO uploader suffixes on fallback', () {
      expect(
        inferVideoArtist(title: 'Unparseable Title', uploader: 'Adele - Topic'),
        'Adele',
      );
      expect(
        inferVideoArtist(title: 'Unparseable Title', uploader: 'Beyoncé VEVO'),
        'Beyoncé',
      );
    });

    test('does not split hyphenated words without surrounding spaces', () {
      final video = VideoInfoModel(
        title: 'Hip-Hop Mix',
        uploader: 'DJ Example',
        webpageUrl: 'https://www.youtube.com/watch?v=x',
      );
      expect(video.displayArtist, 'DJ Example');
    });
  });

  group('YouTube thumbnail helpers', () {
    test('synthesizes a cover for ids and common YouTube url shapes', () {
      expect(
        youtubeThumbnailUrl('dQw4w9WgXcQ'),
        'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg',
      );
      expect(
        youtubeThumbnailUrl('https://youtu.be/dQw4w9WgXcQ'),
        'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg',
      );
      expect(
        youtubeThumbnailUrl('https://www.youtube.com/shorts/dQw4w9WgXcQ'),
        'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg',
      );
      expect(youtubeThumbnailUrl('not a video'), isNull);
    });
  });
}
