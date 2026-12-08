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
  int durationSeconds = 180,
  String? synced,
  String? plain,
}) {
  return LyricsCandidate(
    trackName: title,
    artistName: artist,
    durationSeconds: durationSeconds,
    syncedLyrics: synced,
    plainLyrics: plain,
  );
}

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
  });
}
