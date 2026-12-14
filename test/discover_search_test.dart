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
      expect(results.single.thumbnail, isNull);
    });

    test('skips malformed entries and non-map items', () {
      final results = parseVideoSearchResults(
        '{"entries":[null, 7, "text", {"title":"no id"}, '
        '{"id":"ok","title":"Ok"}]}',
      );
      expect(results.length, 1);
      expect(results.single.title, 'Ok');
    });
  });
}
