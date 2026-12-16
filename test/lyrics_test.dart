import 'dart:io';

import 'package:flutter_lyric/flutter_lyric.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonora/lyrics_service.dart';
import 'package:sonora/models.dart';

LibraryTrack _track({
  String title = 'Song Title',
  String artist = 'The Artist',
  int durationMs = 180000,
}) {
  return LibraryTrack(
    id: '$title.mp3',
    filePath: '/tmp/$title.mp3',
    fileName: '$title.mp3',
    title: title,
    artist: artist,
    addedAt: DateTime.fromMillisecondsSinceEpoch(0),
    format: AudioFormat.mp3,
    sizeBytes: 1,
    durationMs: durationMs,
  );
}

LyricsCandidate _candidate({
  String title = 'Song Title',
  String artist = 'The Artist',
  String album = '',
  int durationSeconds = 180,
  String? synced,
  String? plain,
  String? lyricsFile,
  bool hasWordSync = false,
}) {
  return LyricsCandidate(
    trackName: title,
    artistName: artist,
    albumName: album,
    durationSeconds: durationSeconds,
    syncedLyrics: synced,
    plainLyrics: plain,
    lyricsFile: lyricsFile,
    hasWordSync: hasWordSync,
  );
}

const String _wordLyricsFile = '''
lines:
  - start_ms: 1000
    end_ms: 3000
    text: "Hello world"
    words:
      - start_ms: 1000
        end_ms: 2000
        text: "Hello "
      - start_ms: 2000
        end_ms: 3000
        text: "world"
  - start_ms: 3000
    end_ms: 4000
    text: "Second line"
''';

void main() {
  group('Lyrics matching', () {
    test('normalizes case, punctuation and bracketed suffixes', () {
      expect(
        normalizeLyricText('  Song Title (Remastered) [Official Video] '),
        'song title',
      );
      expect(normalizeLyricText('Rock & Roll'), 'rock and roll');
    });

    test('exact title and artist wins over a containing title', () {
      final track = _track();
      final exact = _candidate(plain: 'la la');
      final loose = _candidate(title: 'Song Title Live', plain: 'la la');
      expect(
        scoreLyricsCandidate(exact, track),
        greaterThan(scoreLyricsCandidate(loose, track)!),
      );
    });

    test('rejects a candidate whose duration is more than five seconds off',
        () {
      final track = _track(durationMs: 180000);
      final candidate = _candidate(
        durationSeconds: 186,
        synced: '[00:00.00]la',
      );
      expect(scoreLyricsCandidate(candidate, track), isNull);
    });

    test('accepts a candidate within five seconds', () {
      final track = _track(durationMs: 180000);
      final candidate = _candidate(
        durationSeconds: 185,
        synced: '[00:00.00]la',
      );
      expect(scoreLyricsCandidate(candidate, track), isNotNull);
    });

    test('prefers synced lyrics over plain text', () {
      final track = _track();
      final synced = _candidate(
        durationSeconds: 180,
        synced: '[00:00.00]la',
      );
      final plain = _candidate(durationSeconds: 180, plain: 'la');
      final best = bestLyricsCandidate(<LyricsCandidate>[plain, synced], track);
      expect(best, same(synced));
      expect(
        scoreLyricsCandidate(synced, track),
        greaterThan(scoreLyricsCandidate(plain, track)!),
      );
    });

    test('ignores candidates without any lyric text', () {
      expect(
        scoreLyricsCandidate(_candidate(), _track()),
        isNull,
      );
    });

    test('rejects unrelated titles', () {
      expect(
        scoreLyricsCandidate(
          _candidate(title: 'Completely Different', plain: 'la'),
          _track(),
        ),
        isNull,
      );
    });

    test('detects LRC timestamps', () {
      expect(looksLikeLrc('[00:12.34]line'), isTrue);
      expect(looksLikeLrc('plain lyrics only'), isFalse);
    });

    test('folds accented Latin letters when normalizing', () {
      expect(normalizeLyricText('Beyoncé — Canción'), 'beyonce cancion');
      expect(normalizeLyricText('Motörhead'), 'motorhead');
    });

    test('same album wins over a different album', () {
      final track = _track();
      final sameAlbum = _candidate(album: 'The Album', synced: '[00:00.00]la');
      final otherAlbum =
          _candidate(album: 'Other Album', synced: '[00:00.00]la');
      expect(
        scoreLyricsCandidate(sameAlbum, track, trackAlbum: 'The Album'),
        greaterThan(
          scoreLyricsCandidate(otherAlbum, track, trackAlbum: 'The Album')!,
        ),
      );
    });

    test('word-sync candidates outrank line-synced candidates', () {
      final track = _track();
      final wordSync = _candidate(
        synced: '[00:00.00]la',
        lyricsFile: _wordLyricsFile,
        hasWordSync: true,
      );
      final lineSync = _candidate(synced: '[00:00.00]la');
      expect(
        scoreLyricsCandidate(wordSync, track),
        greaterThan(scoreLyricsCandidate(lineSync, track)!),
      );
    });

    test('parses lyricsfile, word-sync and album fields from LRCLIB JSON', () {
      final candidate = LyricsCandidate.fromJson(<String, dynamic>{
        'trackName': 'Song Title',
        'artistName': 'The Artist',
        'albumName': 'The Album',
        'duration': 180,
        'lyricsfile': _wordLyricsFile,
        'hasWordSync': true,
        'instrumental': false,
      });
      expect(candidate.albumName, 'The Album');
      expect(candidate.hasWordSync, isTrue);
      expect(candidate.hasSynced, isTrue);
      expect(candidate.lyricsFile, contains('start_ms'));
    });
  });

  group('Lyricsfile conversion', () {
    test('emits word-tagged LRC when words join to the line text', () {
      final lrc = lyricsFileToLrc(_wordLyricsFile);
      expect(
        lrc,
        contains('[00:01.00]<00:01.00>Hello <00:02.00>world'),
      );
      expect(lrc, contains('[00:03.00]Second line'));
    });

    test('falls back to plain lines when word text does not match', () {
      const mismatched = '''
lines:
  - start_ms: 500
    end_ms: 1000
    text: "Different words"
    words:
      - start_ms: 500
        end_ms: 1000
        text: "Nope"
''';
      final lrc = lyricsFileToLrc(mismatched);
      expect(lrc, '[00:00.50]Different words');
    });

    test('result prefers lyricsfile and derives plain text', () {
      final result = lyricsResultFromCandidate(
        _candidate(lyricsFile: _wordLyricsFile, hasWordSync: true),
      );
      expect(result, isNotNull);
      expect(result!.wordSync, isTrue);
      expect(result.synced, contains('<00:01.00>Hello'));
      expect(result.plain, contains('Hello world'));
    });

    test('returns null for malformed lyricsfile text', () {
      expect(lyricsFileToLrc('not: [valid'), isNull);
      expect(lyricsFileToLrc(''), isNull);
    });
  });

  group('Sidecar lyrics', () {
    test('reads a .lrc file sitting next to the audio file', () async {
      final audioDir = await Directory.systemTemp.createTemp('sonora-audio-');
      final docsDir = await Directory.systemTemp.createTemp('sonora-docs-');
      addTearDown(() async {
        await audioDir.delete(recursive: true);
        await docsDir.delete(recursive: true);
      });
      final audio = File('${audioDir.path}/Song Title.mp3')
        ..writeAsStringSync('');
      File('${audioDir.path}/Song Title.lrc')
          .writeAsStringSync('[00:01.00]sidecar line');
      final track = LibraryTrack(
        id: 'Song Title.mp3',
        filePath: audio.path,
        fileName: 'Song Title.mp3',
        title: 'Song Title',
        artist: 'The Artist',
        addedAt: DateTime.fromMillisecondsSinceEpoch(0),
        format: AudioFormat.mp3,
        sizeBytes: 1,
      );
      final service = LyricsService(
        documentsDirectory: () async => docsDir,
      );
      final result =
          await service.fetchLyrics(track, allowNetwork: false);
      expect(result?.source, 'sidecar');
      expect(result?.synced, contains('sidecar line'));
      expect(result?.plain, 'sidecar line');
    });
  });

  group('Lyrics search query', () {
    test('cleans a decorated YouTube title for the search', () {
      final query = lyricsSearchQuery(
        'Zak Azoury - Temptress [OFFICIAL LYRIC VIDEO]',
        'Zak Azoury',
      );
      expect(query.title, 'Temptress');
      expect(query.artist, 'Zak Azoury');
    });

    test('strips channel suffixes from the artist', () {
      expect(cleanLyricsArtist('Zak Azoury - Topic'), 'Zak Azoury');
      expect(cleanLyricsArtist('Some Artist VEVO'), 'Some Artist');
    });

    test('leaves plain titles and artists unchanged', () {
      final query = lyricsSearchQuery('Song Title', 'The Artist');
      expect(query.title, 'Song Title');
      expect(query.artist, 'The Artist');
    });

    test('keeps the full title when the leading half is not the artist', () {
      final query = lyricsSearchQuery('Some Song - Live at Wembley', 'The Artist');
      expect(query.title, 'Some Song - Live at Wembley');
      expect(query.artist, 'The Artist');
    });

    test('never returns an empty title when the input has text', () {
      expect(lyricsSearchQuery('[OFFICIAL VIDEO]', 'Artist').title, isNotEmpty);
      expect(lyricsSearchQuery('Song - ', 'Artist').title, isNotEmpty);
      expect(lyricsSearchQuery('Temptress', '').title, 'Temptress');
    });

    test('cleaned names score a candidate higher than the raw title', () {
      final track = _track(
        title: 'Zak Azoury - Temptress [OFFICIAL LYRIC VIDEO]',
        artist: 'Zak Azoury',
        durationMs: 193000,
      );
      final query = lyricsSearchQuery(track.title, track.artist);
      final cleaned = track.copyWith(title: query.title, artist: query.artist);
      final candidate = _candidate(
        title: 'Temptress',
        artist: 'Zak Azoury',
        durationSeconds: 193,
        synced: '[00:09.26]la',
      );
      expect(
        scoreLyricsCandidate(candidate, cleaned),
        greaterThan(scoreLyricsCandidate(candidate, track)!),
      );
    });
  });

  group('Plain lyrics timestamp stripping', () {
    test('removes bracketed and word-sync tags from plain text', () {
      expect(
        stripPlainTimestamps('[00:12.34]Hello [01:30]world'),
        'Hello world',
      );
      expect(
        stripPlainTimestamps('<00:12.34>Hello <00:13.00>world'),
        'Hello world',
      );
    });

    test('strips a leading bare timestamp but keeps mid-line times', () {
      expect(stripPlainTimestamps('00:12 Hello there'), 'Hello there');
      expect(
        stripPlainTimestamps('Meet me at 1:30 tonight'),
        'Meet me at 1:30 tonight',
      );
    });

    test('drops timestamp-only and empty lines', () {
      expect(stripPlainTimestamps('[00:01]\n00:02\n'), isNull);
      expect(
        stripPlainTimestamps('[00:01]\nHello\n[00:02]\nWorld'),
        'Hello\nWorld',
      );
    });

    test('leaves clean plain text untouched and null as null', () {
      expect(stripPlainTimestamps('plain lyrics'), 'plain lyrics');
      expect(stripPlainTimestamps(null), isNull);
      expect(looksLikeLrc('[00:12.34]line'), isTrue);
    });

    test('cleans plain lyrics from a candidate and a cached result', () {
      final result = lyricsResultFromCandidate(
        _candidate(plain: '[00:01]Hello\n[00:02]World'),
      );
      expect(result?.plain, 'Hello\nWorld');
      final cached = LyricsResult.fromJson(<String, dynamic>{
        'source': 'lrclib',
        'plain': '[00:01]Hello\n00:02 World',
      });
      expect(cached.plain, 'Hello\nWorld');
    });

    test('derives clean full text from a synced-only candidate', () {
      const synced = '[00:01.00]Hello\n[00:02.00]World';
      final result = lyricsResultFromCandidate(_candidate(synced: synced));
      expect(result, isNotNull);
      expect(result!.plain, 'Hello\nWorld');
      expect(result.synced, synced);
    });

    test('strips LRC metadata keys but keeps real bracketed labels', () {
      expect(
        stripPlainTimestamps(
          '[ti:Song]\n[ar:Artist]\n[offset:+250]\n[00:01.00]Hello',
        ),
        'Hello',
      );
      expect(stripPlainTimestamps('[00:01.00][ar:X][ti:Y]Hello'), 'Hello');
      expect(
        stripPlainTimestamps('[Chorus]\n[Verse 2: Bono]\n[00:01]Hello'),
        '[Chorus]\n[Verse 2: Bono]\nHello',
      );
      expect(
        stripPlainTimestamps('Meet me at 1:30 tonight'),
        'Meet me at 1:30 tonight',
      );
    });

    test('derives plain text from cached synced and word-sync entries', () {
      final cached = LyricsResult.fromJson(<String, dynamic>{
        'source': 'lrclib',
        'synced': '[00:01.00]Hello\n[00:02.00]World',
      });
      expect(cached.plain, 'Hello\nWorld');
      final wordSync = LyricsResult.fromJson(<String, dynamic>{
        'source': 'lrclib',
        'synced': '[00:01.00]<00:01.00>Hello <00:02.00>world',
      });
      expect(wordSync.plain, 'Hello world');
    });
  });

  group('Synced lyrics normalization', () {
    test('passes canonical LRC through unchanged', () {
      const lrc = '[00:01.00]Hello\n[00:02.50]World';
      expect(normalizeSyncedLrc(lrc), lrc);
    });

    test('strips word-sync tags so only words are left on each line', () {
      final lrc = normalizeSyncedLrc(
        '[00:01.00]<00:01.00>Hello <00:02.00>world\n'
        '[00:03.00]<00:03.00>Next <00:04.00>line',
      );
      expect(lrc, '[00:01.00]Hello world\n[00:03.00]Next line');
      expect(lrc, isNot(contains('<')));

      // The normalized text is what the lyric view actually parses/displays.
      final document = LyricDocument.parse(lrc!);
      expect(document.lines.map((line) => line.text), ['Hello world', 'Next line']);
      expect(
        document.lines.map((line) => line.start.inMilliseconds),
        [1000, 3000],
      );
    });

    test('canonicalizes 1-digit times, bare times and comma/colon fractions', () {
      expect(normalizeSyncedLrc('[0:5.4]Hello'), '[00:05.40]Hello');
      expect(normalizeSyncedLrc('00:05.40 Hello'), '[00:05.40]Hello');
      expect(normalizeSyncedLrc('(00:05.40)Hello'), '[00:05.40]Hello');
      expect(normalizeSyncedLrc('[00:05,40]Hello'), '[00:05.40]Hello');
      expect(normalizeSyncedLrc('[ 00:05.40 ]Hello'), '[00:05.40]Hello');
      // 0.5 s expressed three ways must produce the same timestamp.
      expect(normalizeSyncedLrc('[00:05.5]Hi'), '[00:05.50]Hi');
      expect(normalizeSyncedLrc('[00:05.500]Hi'), '[00:05.50]Hi');
      expect(normalizeSyncedLrc('[00:05:50]Hi'), '[00:05.50]Hi');
    });

    test('keeps offset and timed lines but drops other LRC metadata', () {
      expect(
        normalizeSyncedLrc(
          '[ti:Song]\n[ar:Artist]\n[offset:+250]\n'
          '[ti:Song][00:01.00]Hello\n[00:02.00]World',
        ),
        '[offset:250]\n[00:01.00]Hello\n[00:02.00]World',
      );
      expect(
        normalizeSyncedLrc('[offset:-120]\n[00:01.00]Hi'),
        '[offset:-120]\n[00:01.00]Hi',
      );
    });

    test('keeps timestamp-only gap lines and repeated timestamps', () {
      expect(
        normalizeSyncedLrc('[00:10.00]\n[00:11.00]Hello'),
        '[00:10.00]\n[00:11.00]Hello',
      );
      expect(
        normalizeSyncedLrc('[00:01.00][00:02.00]Hello'),
        '[00:01.00]Hello\n[00:02.00]Hello',
      );
    });

    test('returns null for untimed, empty or metadata-only input', () {
      expect(normalizeSyncedLrc(null), isNull);
      expect(normalizeSyncedLrc(''), isNull);
      expect(normalizeSyncedLrc('just plain words'), isNull);
      expect(normalizeSyncedLrc('[ti:Song]\n[ar:Artist]'), isNull);
      expect(normalizeSyncedLrc('\uFEFF[00:01.00]Hello'), '[00:01.00]Hello');
    });

    test('plain stripping handles paren/comma forms without eating labels', () {
      expect(stripPlainTimestamps('(00:01.00)Hello'), 'Hello');
      expect(stripPlainTimestamps('[00:01,50]Hello'), 'Hello');
      expect(
        stripPlainTimestamps('Meet me at 1:30 tonight'),
        'Meet me at 1:30 tonight',
      );
      expect(
        stripPlainTimestamps('[Chorus]\n[00:01]Hello'),
        '[Chorus]\nHello',
      );
    });
  });

  group('Synthesized synced lyrics', () {
    String textOf(String line) => line.replaceFirst(RegExp(r'^\[[^\]]+\]'), '');

    int stampMs(String line) {
      final match = RegExp(r'^\[(\d+):(\d+)\.(\d+)\]').firstMatch(line)!;
      return int.parse(match.group(1)!) * 60000 +
          int.parse(match.group(2)!) * 1000 +
          int.parse(match.group(3)!) * 10;
    }

    test('keeps every line with increasing stamps inside the duration', () {
      final lrc = synthesizeSyncedLrc('One\nTwo\nThree\nFour', 200)!;
      final lines = lrc.split('\n');
      expect(lines.length, 4);
      expect(lines.map(textOf), ['One', 'Two', 'Three', 'Four']);

      final stamps = lines.map(stampMs).toList();
      expect(stamps.first, lessThan(5000));
      for (var i = 1; i < stamps.length; i++) {
        expect(stamps[i], greaterThan(stamps[i - 1]));
      }
      expect(stamps.last, lessThan(200000));

      // The generated text is real, parseable LRC for the synced controller.
      expect(LyricDocument.parse(lrc).lines.length, 4);
    });

    test('a single line lands at the start', () {
      expect(synthesizeSyncedLrc('Only line', 180), '[00:00.00]Only line');
    });

    test('null for empty input or unknown duration', () {
      expect(synthesizeSyncedLrc(null, 180), isNull);
      expect(synthesizeSyncedLrc('', 180), isNull);
      expect(synthesizeSyncedLrc('   \n\n ', 180), isNull);
      expect(synthesizeSyncedLrc('One\nTwo', 0), isNull);
      expect(synthesizeSyncedLrc('One\nTwo', -5), isNull);
    });

    test('strips dirty timestamps before spacing lines', () {
      final lrc = synthesizeSyncedLrc(
        '[00:01.00]One\n[00:05.00]Two\n[00:09.00]Three',
        60,
      )!;
      final lines = lrc.split('\n');
      expect(lines.length, 3);
      expect(lines.map(textOf), ['One', 'Two', 'Three']);
      expect(stampMs(lines.last), lessThan(60000));
    });

    test('null when lines cannot be spaced within the duration', () {
      final plain = List.generate(500, (i) => 'Line $i').join('\n');
      expect(synthesizeSyncedLrc(plain, 2), isNull);
    });
  });
}
