import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sonora/job_manager.dart';
import 'package:sonora/models.dart';

LibraryTrack _track(String title) {
  return LibraryTrack(
    id: '$title.mp3',
    filePath: '/tmp/$title.mp3',
    fileName: '$title.mp3',
    title: title,
    artist: 'Artist',
    addedAt: DateTime.fromMillisecondsSinceEpoch(0),
    format: AudioFormat.mp3,
    sizeBytes: 1,
  );
}

VideoInfoModel _info(String title) => VideoInfoModel(
      title: title,
      uploader: 'Uploader',
      webpageUrl: 'https://example.com/$title',
      durationSeconds: 12,
    );

/// Executor whose fetch calls are resolved manually by the test.
class ControlledExecutor implements JobExecutor {
  final ValueNotifier<OperationProgress> _progress = ValueNotifier(
    const OperationProgress(phase: ProgressPhase.idle, fraction: 0),
  );

  final Map<String, Completer<VideoInfoModel>> fetches =
      <String, Completer<VideoInfoModel>>{};

  @override
  ValueListenable<OperationProgress> get progress => _progress;

  @override
  Future<VideoInfoModel> fetchInfo(String url) {
    final completer = Completer<VideoInfoModel>();
    fetches[url] = completer;
    return completer.future;
  }

  @override
  Future<DownloadResult> download({
    required String url,
    required String title,
    String? artist,
    required AudioFormat format,
    required int bitrateKbps,
    int durationMs = 0,
    String? thumbnail,
  }) {
    throw UnimplementedError('Downloads are not used in these tests.');
  }

  @override
  Future<ConversionResult> convert({
    required PickedMediaFile picked,
    required AudioFormat format,
    required int bitrateKbps,
    String? title,
    String? artist,
  }) {
    throw UnimplementedError('Conversions are not used in these tests.');
  }

  @override
  Future<bool> cancelActive() async => true;
}

/// Executor that completes immediately and records the last download title.
class ImmediateExecutor implements JobExecutor {
  final ValueNotifier<OperationProgress> _progress = ValueNotifier(
    const OperationProgress(phase: ProgressPhase.idle, fraction: 0),
  );

  String? lastDownloadTitle;
  String? lastArtist;
  int cancelCalls = 0;

  @override
  ValueListenable<OperationProgress> get progress => _progress;

  @override
  Future<VideoInfoModel> fetchInfo(String url) async => _info('Real Title');

  @override
  Future<DownloadResult> download({
    required String url,
    required String title,
    String? artist,
    required AudioFormat format,
    required int bitrateKbps,
    int durationMs = 0,
    String? thumbnail,
  }) async {
    lastDownloadTitle = title;
    lastArtist = artist;
    return DownloadResult(track: _track(title), taskId: 'download-task');
  }

  @override
  Future<ConversionResult> convert({
    required PickedMediaFile picked,
    required AudioFormat format,
    required int bitrateKbps,
    String? title,
    String? artist,
  }) async {
    return ConversionResult(
      track: _track(title ?? 'Converted'),
      taskId: 'convert-task',
    );
  }

  @override
  Future<bool> cancelActive() async {
    cancelCalls++;
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    prefs = await SharedPreferences.getInstance();
  });

  group('JobManager queue', () {
    test('dedupes identical queued requests', () {
      final manager = JobManager(
        executor: ControlledExecutor(),
        prefs: prefs,
      );
      addTearDown(manager.dispose);

      final first = manager.enqueueFetch('https://example.com/a');
      final second = manager.enqueueFetch('https://example.com/a');

      expect(identical(first, second), isTrue);
      expect(manager.queuedCount, 0);
    });

    test('runs one job at a time in FIFO order', () async {
      final executor = ControlledExecutor();
      final manager = JobManager(executor: executor, prefs: prefs);
      addTearDown(manager.dispose);

      final first = manager.enqueueFetch('https://example.com/a');
      final second = manager.enqueueFetch('https://example.com/b');

      expect(first.status, JobStatus.running);
      expect(second.status, JobStatus.queued);
      expect(manager.queuedCount, 1);
      expect(manager.currentJob?.id, first.id);

      executor.fetches['https://example.com/a']!.complete(_info('A'));
      await first.done;

      expect(first.status, JobStatus.completed);
      expect(second.status, JobStatus.running);

      executor.fetches['https://example.com/b']!.complete(_info('B'));
      await second.done;

      expect(second.status, JobStatus.completed);
      expect(manager.isBusy, isFalse);
    });

    test('canceling a queued job completes it and leaves the active one',
        () async {
      final executor = ControlledExecutor();
      final manager = JobManager(executor: executor, prefs: prefs);
      addTearDown(manager.dispose);

      final active = manager.enqueueFetch('https://example.com/a');
      final queued = manager.enqueueFetch('https://example.com/b');

      await manager.cancel(queued.id);

      expect(queued.status, JobStatus.canceled);
      expect(manager.queuedCount, 0);
      expect(active.status, JobStatus.running);

      final finished = await queued.done;
      expect(finished.id, queued.id);

      executor.fetches['https://example.com/a']!.complete(_info('A'));
      await active.done;
    });

    test('persists and reloads the preview cache', () async {
      final firstManager = JobManager(
        executor: ControlledExecutor(),
        prefs: prefs,
      );
      addTearDown(firstManager.dispose);
      const url = 'https://example.com/cached';
      final job = firstManager.enqueueFetch(url);
      (firstManager.executor as ControlledExecutor)
          .fetches[url]!
          .complete(_info('Cached Title'));
      await job.done;
      await firstManager.savePreviews();

      final secondManager = JobManager(
        executor: ControlledExecutor(),
        prefs: prefs,
      );
      addTearDown(secondManager.dispose);
      await secondManager.loadPreviews();

      expect(secondManager.previewFor(url)?.title, 'Cached Title');
    });
  });

  group('JobManager downloads', () {
    test('fetches a real title before downloading a YouTube link', () async {
      final executor = ImmediateExecutor();
      final manager = JobManager(executor: executor, prefs: prefs);
      addTearDown(manager.dispose);

      final job = manager.enqueueDownload(
        url: 'https://youtu.be/dQw4w9WgXcQ',
        format: AudioFormat.mp3,
        bitrate: 320,
      );
      await job.done;

      expect(job.status, JobStatus.completed);
      expect(executor.lastDownloadTitle, 'Real Title');
      expect(executor.lastDownloadTitle, isNot('dQw4w9WgXcQ'));
      expect(job.finishedTrack?.title, 'Real Title');
      expect(job.taskId, 'download-task');
    });

    test('a user-typed name wins over the fetched title', () async {
      final executor = ImmediateExecutor();
      final manager = JobManager(executor: executor, prefs: prefs);
      addTearDown(manager.dispose);

      final job = manager.enqueueDownload(
        url: 'https://youtu.be/dQw4w9WgXcQ',
        name: 'My Song',
        artist: 'My Artist',
        format: AudioFormat.mp3,
        bitrate: 320,
      );
      await job.done;

      expect(executor.lastDownloadTitle, 'My Song');
      expect(executor.lastArtist, 'My Artist');
    });

    test('alerts can be claimed exactly once', () async {
      final manager = JobManager(
        executor: ImmediateExecutor(),
        prefs: prefs,
      );
      addTearDown(manager.dispose);

      final job = manager.enqueueDownload(
        url: 'https://example.com/song.mp3',
        name: 'Song',
        format: AudioFormat.mp3,
        bitrate: 320,
      );
      await job.done;

      expect(manager.hasPendingAlerts, isTrue);
      final alert = manager.takeAlert(job.id);
      expect(alert, isNotNull);
      expect(alert!.success, isTrue);
      expect(manager.takeAlert(job.id), isNull);
      expect(manager.hasPendingAlerts, isFalse);
    });
  });

  group('Friendly phase labels', () {
    test('describes downloading and converting phases', () {
      expect(
        friendlyPhaseLabel(
          const OperationProgress(
            phase: ProgressPhase.downloading,
            fraction: 0.4,
            line: '[download] Destination: song.webm',
          ),
          AudioFormat.mp3,
        ),
        'Downloading audio…',
      );
      expect(
        friendlyPhaseLabel(
          const OperationProgress(
            phase: ProgressPhase.downloading,
            fraction: 0.8,
            line: '[Merger] Merging formats',
          ),
          AudioFormat.mp3,
        ),
        'Finishing touches…',
      );
      expect(
        friendlyPhaseLabel(
          const OperationProgress(
            phase: ProgressPhase.converting,
            fraction: 0.5,
          ),
          AudioFormat.mp3,
        ),
        'Converting to MP3…',
      );
    });

    test('every phase has a readable label', () {
      for (final phase in ProgressPhase.values) {
        expect(
          friendlyPhaseLabel(
            OperationProgress(phase: phase, fraction: 0),
            AudioFormat.mp3,
          ),
          isNotEmpty,
        );
      }
    });
  });

  group('Download step mapping', () {
    test('phases map to ordered, monotonic step indexes', () {
      expect(downloadSteps.length, 6);
      expect(downloadStepIndex(ProgressPhase.idle), -1);
      expect(downloadStepIndex(ProgressPhase.searching), 0);
      expect(downloadStepIndex(ProgressPhase.fetching), 1);
      expect(downloadStepIndex(ProgressPhase.downloading), 2);
      expect(downloadStepIndex(ProgressPhase.converting), 3);
      expect(downloadStepIndex(ProgressPhase.finishing), 4);
      expect(downloadStepIndex(ProgressPhase.saving), 5);
      expect(downloadStepIndex(ProgressPhase.done), downloadSteps.length);
    });
  });
}
