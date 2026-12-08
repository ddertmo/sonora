import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sonora/error_mapper.dart';
import 'package:sonora/format_args.dart';
import 'package:sonora/history_store.dart';
import 'package:sonora/models.dart';
import 'package:sonora/url_validator.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('URL validator', () {
    test('accepts youtube watch URLs', () {
      final result = validateMediaUrl(
        'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
      );
      expect(result.isValid, isTrue);
      expect(result.kind, UrlKind.youtubeVideo);
    });

    test('accepts YouTube Shorts', () {
      final result = validateMediaUrl(
        'https://youtube.com/shorts/abc123XYZ',
      );
      expect(result.isValid, isTrue);
      expect(result.kind, UrlKind.youtubeShorts);
    });

    test('accepts youtu.be short links', () {
      final result = validateMediaUrl('https://youtu.be/dQw4w9WgXcQ');
      expect(result.isValid, isTrue);
      expect(result.kind, UrlKind.youtuBe);
    });

    test('accepts direct mp3 links', () {
      final result = validateMediaUrl('https://cdn.example.com/audio/track.mp3');
      expect(result.isValid, isTrue);
      expect(result.kind, UrlKind.directMedia);
    });

    test('accepts direct m4a links with query strings', () {
      final result = validateMediaUrl(
        'https://cdn.example.com/audio/track.m4a?token=abc',
      );
      expect(result.isValid, isTrue);
      expect(result.kind, UrlKind.directMedia);
    });

    test('rejects empty input', () {
      final result = validateMediaUrl('   ');
      expect(result.isValid, isFalse);
      expect(result.error, isNotNull);
    });

    test('rejects links without a scheme', () {
      final result = validateMediaUrl('youtube.com/watch?v=abc');
      expect(result.isValid, isFalse);
      expect(result.error, contains('http'));
    });

    test('rejects garbage', () {
      final result = validateMediaUrl('this is not a link');
      expect(result.isValid, isFalse);
    });

    test('rejects unsupported schemes', () {
      final result = validateMediaUrl('ftp://example.com/file.mp3');
      expect(result.isValid, isFalse);
    });
  });

  group('FFmpeg argument builder', () {
    List<String> argsFor(AudioFormat format, int bitrate) {
      return buildFfmpegArgs(
        inputPath: '/tmp/input file.mp4',
        outputPath: '/tmp/output.${format.extension}',
        format: format,
        bitrateKbps: bitrate,
        title: 'A title',
        artist: 'An artist',
      );
    }

    test('mp3 320 uses libmp3lame and the requested bitrate', () {
      final args = argsFor(AudioFormat.mp3, 320);
      expect(args, containsAll(<String>['libmp3lame', '-b:a', '320k', '-vn']));
      expect(args.join(' '), contains('title=A title'));
    });

    test('wav uses pcm_s16le without a bitrate flag', () {
      final args = argsFor(AudioFormat.wav, 320);
      expect(args, contains('pcm_s16le'));
      expect(args.contains('-b:a'), isFalse);
    });

    test('flac uses the flac codec without a bitrate flag', () {
      final args = argsFor(AudioFormat.flac, 320);
      expect(args, contains('flac'));
      expect(args.contains('-b:a'), isFalse);
    });

    test('opus uses libopus', () {
      final args = argsFor(AudioFormat.opus, 192);
      expect(args, containsAll(<String>['libopus', '-b:a', '192k']));
    });

    test('m4a uses aac with faststart', () {
      final args = argsFor(AudioFormat.m4a, 256);
      expect(args, containsAll(<String>['aac', '-b:a', '256k']));
      expect(args, contains('+faststart'));
    });

    test('aac uses adts output', () {
      final args = argsFor(AudioFormat.aac, 128);
      expect(args, containsAll(<String>['aac', 'adts', '128k']));
    });
  });

  group('Error mapper', () {
    test('maps YTDLP_ERROR unsupported URL to friendly copy', () {
      final mapped = mapError(
        code: 'YTDLP_ERROR',
        message: 'ERROR: Unsupported URL: https://example.com/private',
      );
      expect(mapped.title, 'Link not supported');
      expect(mapped.message.toLowerCase(), contains('does not recognize'));
      expect(mapped.canceled, isFalse);
    });

    test('maps FFmpeg code 1 with no-stream stderr to no audio', () {
      final mapped = mapError(
        code: '1',
        stderrTail: 'Output file #0 does not contain any stream',
      );
      expect(mapped.title, 'No audio track');
      expect(mapped.message, contains('no audio track'));
    });

    test('maps generic FFmpeg failure to conversion failed', () {
      final mapped = mapError(
        code: '1',
        stderrTail: 'Invalid data found when processing input',
      );
      expect(mapped.title, 'Conversion failed');
    });

    test('sanitizes URLs in diagnostics to host only', () {
      final mapped = mapError(
        code: 'YTDLP_ERROR',
        message: 'failed https://example.com/secret/path?token=123',
      );
      expect(mapped.diagnostics, contains('https://example.com'));
      expect(mapped.diagnostics, isNot(contains('secret')));
      expect(mapped.diagnostics, isNot(contains('token')));
    });

    test('maps cancellation honestly', () {
      final mapped = mapError(code: 'CANCELED');
      expect(mapped.canceled, isTrue);
      expect(mapped.title, 'Canceled');
    });

    test('YTDLP_INIT hides raw platform details and gives restart guidance', () {
      final mapped = mapPlatformException(
        PlatformException(
          code: 'YTDLP_INIT',
          message: 'ExceptionInInitializerError: null, null',
          details: 'java.lang.ExceptionInInitializerError\nnull, null',
        ),
      );
      final visible = '${mapped.title} ${mapped.message}';
      expect(mapped.title.toLowerCase(), contains('download engine'));
      expect(mapped.message.toLowerCase(), contains('restart'));
      expect(mapped.message, contains('Settings → Diagnostics'));
      expect(visible, isNot(contains('ExceptionInInitializerError')));
      expect(visible, isNot(contains('null, null')));
      expect(visible, isNot(contains('(code 1)')));
    });

    test('YTDLP_ERROR hides raw platform details', () {
      final mapped = mapPlatformException(
        PlatformException(
          code: 'YTDLP_ERROR',
          message: 'ExceptionInInitializerError: null, null',
          details: 'java.lang.ExceptionInInitializerError\nnull, null',
        ),
      );
      final visible = '${mapped.title} ${mapped.message}';
      expect(visible, isNot(contains('ExceptionInInitializerError')));
      expect(visible, isNot(contains('null, null')));
      expect(visible, isNot(contains('(code 1)')));
    });

    test('ffmpeg code 1 maps stderr to a plain no-audio reason', () {
      final mapped = mapError(
        code: '1',
        stderrTail:
            'Output file #0 does not contain any stream\nConversion failed!',
      );
      expect(mapped.title, 'No audio track');
      expect(mapped.message, isNot(contains('(code 1)')));
      expect(mapped.message, isNot(contains('null, null')));
      expect(mapped.message, isNot(contains('ExceptionInInitializerError')));
    });

    test('ffmpeg code 1 maps unknown codec to unsupported file', () {
      final mapped = mapError(
        code: 'FFMPEG_ERROR',
        stderrTail: 'Unknown encoder libnope\nConversion failed!',
      );
      expect(mapped.title, 'Unsupported file');
      expect(mapped.message, isNot(contains('(code 1)')));
    });
  });

  group('History dedupe and retry', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('adding the same active task twice keeps one entry', () async {
      final prefs = await SharedPreferences.getInstance();
      final store = HistoryStore(prefs);
      await store.load();

      final first = store.addTask(
        action: TaskAction.download,
        source: 'https://youtu.be/abc',
        title: 'Track',
        format: AudioFormat.mp3,
        bitrate: 320,
      );
      final second = store.addTask(
        action: TaskAction.download,
        source: 'https://youtu.be/abc',
        title: 'Track',
        format: AudioFormat.mp3,
        bitrate: 320,
      );

      expect(second.id, first.id);
      expect(store.tasks.length, 1);
    });

    test('completed task allows a new attempt linked to the old one', () async {
      final prefs = await SharedPreferences.getInstance();
      final store = HistoryStore(prefs);
      await store.load();

      final first = store.addTask(
        action: TaskAction.download,
        source: 'https://youtu.be/abc',
        title: 'Track',
        format: AudioFormat.mp3,
        bitrate: 320,
      );
      store.completeTask(
        first.id,
        outputPath: '/tmp/track.mp3',
        sizeBytes: 1234,
        durationMs: 2000,
      );

      final second = store.addTask(
        action: TaskAction.download,
        source: 'https://youtu.be/abc',
        title: 'Track',
        format: AudioFormat.mp3,
        bitrate: 320,
      );

      expect(second.id, isNot(first.id));
      expect(store.tasks.length, 2);
      expect(second.attempt, 2);
      expect(second.parentId, first.id);
    });

    test('different target format is not deduped', () async {
      final prefs = await SharedPreferences.getInstance();
      final store = HistoryStore(prefs);
      await store.load();

      final mp3 = store.addTask(
        action: TaskAction.download,
        source: 'https://youtu.be/abc',
        title: 'Track',
        format: AudioFormat.mp3,
        bitrate: 320,
      );
      final flac = store.addTask(
        action: TaskAction.download,
        source: 'https://youtu.be/abc',
        title: 'Track',
        format: AudioFormat.flac,
        bitrate: 320,
      );

      expect(mp3.id, isNot(flac.id));
      expect(store.tasks.length, 2);
    });

    test('immediate repeat after failure reuses the same task row', () async {
      final prefs = await SharedPreferences.getInstance();
      final store = HistoryStore(prefs);
      await store.load();

      final first = store.addTask(
        action: TaskAction.convert,
        source: '/tmp/input.mp4',
        title: 'Track',
        format: AudioFormat.mp3,
        bitrate: 320,
      );
      store.failTask(
        first.id,
        code: 'FFMPEG_ERROR',
        message: 'Conversion failed.',
      );

      final second = store.addTask(
        action: TaskAction.convert,
        source: '/tmp/input.mp4',
        title: 'Track',
        format: AudioFormat.mp3,
        bitrate: 320,
      );

      expect(second.id, first.id);
      expect(second.status, TaskStatus.queued);
      expect(second.attempt, 1);
      expect(store.tasks.length, 1);
    });

    test('explicit retry appends a linked new attempt', () async {
      final prefs = await SharedPreferences.getInstance();
      final store = HistoryStore(prefs);
      await store.load();

      final first = store.addTask(
        action: TaskAction.convert,
        source: '/tmp/input.mp4',
        title: 'Track',
        format: AudioFormat.mp3,
        bitrate: 320,
      );
      store.failTask(
        first.id,
        code: 'FFMPEG_ERROR',
        message: 'Conversion failed.',
      );

      final retried = store.retryTask(store.tasks.first);

      expect(retried.id, isNot(first.id));
      expect(retried.attempt, 2);
      expect(retried.parentId, first.id);
      expect(store.tasks.length, 2);
    });
  });
}
