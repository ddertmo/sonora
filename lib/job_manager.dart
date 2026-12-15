import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'error_mapper.dart';
import 'job_foreground_service.dart';
import 'models.dart';
import 'naming.dart';
import 'ytdlp_service.dart';

enum JobType { fetch, download, convert }

enum JobStatus { queued, running, completed, failed, canceled }

/// Engine boundary used by [JobManager]. Tests inject a fake implementation;
/// production uses [YtdlpJobExecutor].
abstract class JobExecutor {
  ValueListenable<OperationProgress> get progress;

  Future<VideoInfoModel> fetchInfo(String url);

  Future<DownloadResult> download({
    required String url,
    required String title,
    String? artist,
    required AudioFormat format,
    required int bitrateKbps,
    int durationMs,
    String? thumbnail,
  });

  Future<ConversionResult> convert({
    required PickedMediaFile picked,
    required AudioFormat format,
    required int bitrateKbps,
    String? title,
    String? artist,
  });

  Future<bool> cancelActive();
}

class YtdlpJobExecutor implements JobExecutor {
  YtdlpJobExecutor(this._ytdlp);

  final YtdlpService _ytdlp;

  @override
  ValueListenable<OperationProgress> get progress => _ytdlp.progress;

  @override
  Future<VideoInfoModel> fetchInfo(String url) => _ytdlp.getInfo(url);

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
    return _ytdlp.downloadAudio(
      url: url,
      title: title,
      artist: artist,
      format: format,
      bitrateKbps: bitrateKbps,
      durationMs: durationMs,
      thumbnail: thumbnail,
    );
  }

  @override
  Future<ConversionResult> convert({
    required PickedMediaFile picked,
    required AudioFormat format,
    required int bitrateKbps,
    String? title,
    String? artist,
  }) {
    return _ytdlp.convertPickedFile(
      picked: picked,
      format: format,
      bitrateKbps: bitrateKbps,
      title: title,
      artist: artist,
    );
  }

  @override
  Future<bool> cancelActive() => _ytdlp.cancelActive();
}

/// One queued or running engine operation. The same object is returned for
/// duplicate requests so callers can await a single completion future.
class JobHandle {
  JobHandle._({
    required this.id,
    required this.type,
    required this.url,
    required this.name,
    required this.artist,
    required this.format,
    required this.bitrate,
    required this.picked,
    required this.dedupeKey,
  });

  final String id;
  final JobType type;
  final String? url;
  final String name;
  final String artist;
  final AudioFormat format;
  final int bitrate;
  final PickedMediaFile? picked;
  final String dedupeKey;

  JobStatus status = JobStatus.queued;
  double progress = 0;
  String phaseLabel = 'Waiting…';

  /// Index into [downloadSteps] for the step checklist, or -1 when this job
  /// has no step list (fetch/convert). Updated as the engine reports phases.
  int currentStep = -1;
  bool cancelRequested = false;
  String? resolvedTitle;
  String? resolvedArtist;
  VideoInfoModel? info;
  DownloadResult? downloadResult;
  ConversionResult? conversionResult;
  SonoraException? error;
  MappedError? mappedError;
  String? taskId;

  final Completer<JobHandle> _done = Completer<JobHandle>();

  Future<JobHandle> get done => _done.future;

  bool get isActive =>
      status == JobStatus.queued || status == JobStatus.running;

  String get displayTitle {
    final resolved = resolvedTitle?.trim();
    if (resolved != null && resolved.isNotEmpty) return resolved;
    final named = name.trim();
    if (named.isNotEmpty) return named;
    final fetched = info?.title.trim();
    if (fetched != null && fetched.isNotEmpty) return fetched;
    return switch (type) {
      JobType.fetch => 'Video details',
      JobType.download => 'Audio download',
      JobType.convert => 'Audio conversion',
    };
  }

  LibraryTrack? get finishedTrack =>
      downloadResult?.track ?? conversionResult?.track;
}

class PendingJobAlert {
  PendingJobAlert({
    required this.job,
    required this.success,
    this.mappedError,
  });

  final JobHandle job;
  final bool success;
  final MappedError? mappedError;
  bool consumed = false;
}

class _PreviewEntry {
  _PreviewEntry(this.url, this.info);

  final String url;
  final VideoInfoModel info;
}

/// FIFO, one-engine-job-at-a-time queue shared by Downloader and Converter.
///
/// A download job performs its own metadata fetch first when no cached preview
/// exists, so a YouTube video id can never become a filename. Previews survive
/// navigation and app restarts (20-entry SharedPreferences cache).
class JobManager extends ChangeNotifier {
  JobManager({
    required this.executor,
    required SharedPreferences prefs,
    this.notificationBridge,
  }) : _prefs = prefs; // ignore: prefer_initializing_formals

  static const String previewStorageKey = 'sonora_previews_v1';
  static const int maxPreviews = 20;
  static const int _maxSessionJobs = 30;

  final JobExecutor executor;
  final SharedPreferences _prefs;
  final JobNotificationBridge? notificationBridge;

  final List<JobHandle> _queue = <JobHandle>[];
  final List<JobHandle> _sessionJobs = <JobHandle>[];
  final Map<String, VideoInfoModel> _previews = <String, VideoInfoModel>{};
  final List<_PreviewEntry> _previewOrder = <_PreviewEntry>[];
  final List<PendingJobAlert> _alerts = <PendingJobAlert>[];

  JobHandle? _running;
  VoidCallback? _progressListener;
  int _sequence = 0;
  bool _disposed = false;
  bool _notificationActive = false;
  String? _lastNotificationSignature;

  List<JobHandle> get activeJobs => <JobHandle>[
        ?_running,
        ..._queue,
      ];

  List<JobHandle> get sessionJobs => List<JobHandle>.unmodifiable(_sessionJobs);

  bool get isBusy => _running != null || _queue.isNotEmpty;
  bool get isRunning => _running != null;
  JobHandle? get currentJob => _running;
  int get queuedCount => _queue.length;

  bool get currentIndeterminate {
    final job = _running;
    if (job == null) return false;
    return job.type == JobType.fetch || job.progress <= 0.001;
  }

  double? get currentProgress => _running?.progress;
  String? get currentLabel => _running?.phaseLabel;

  List<PendingJobAlert> get pendingAlerts =>
      List<PendingJobAlert>.unmodifiable(_alerts);

  bool get hasPendingAlerts => _alerts.any((alert) => !alert.consumed);

  VideoInfoModel? previewFor(String url) => _previews[url];

  String suggestedNameForUrl(String url) {
    final cached = _previews[url];
    if (cached != null) return cached.title;
    return suggestDirectMediaName(url);
  }

  JobHandle? latestJobFor(String? url, JobType type) {
    if (url == null) return null;
    for (final job in <JobHandle>[...activeJobs, ..._sessionJobs]) {
      if (job.type == type && job.url == url) return job;
    }
    return null;
  }

  Future<void> loadPreviews() async {
    final raw = _prefs.getString(previewStorageKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      _previews.clear();
      _previewOrder.clear();
      for (final item in decoded) {
        if (item is! Map) continue;
        final url = item['url']?.toString() ?? '';
        final info = item['info'];
        if (url.isEmpty || info is! Map) continue;
        final video = VideoInfoModel.fromJson(Map<String, dynamic>.from(info));
        _previews[url] = video;
        _previewOrder.add(_PreviewEntry(url, video));
        if (_previewOrder.length >= maxPreviews) break;
      }
      _notify();
    } catch (_) {
      // A corrupt preview cache must never block app startup.
    }
  }

  Future<void> savePreviews() => _persistPreviews();

  JobHandle enqueueFetch(String url) {
    final key = 'fetch|$url';
    final existing = _findActive(key);
    if (existing != null) return existing;
    final job = JobHandle._(
      id: _nextId(),
      type: JobType.fetch,
      url: url,
      name: '',
      artist: '',
      format: AudioFormat.mp3,
      bitrate: 0,
      picked: null,
      dedupeKey: key,
    );
    _enqueue(job);
    return job;
  }

  JobHandle enqueueDownload({
    required String url,
    String name = '',
    String artist = '',
    required AudioFormat format,
    required int bitrate,
  }) {
    final key = 'download|$url|${format.name}|$bitrate|${name.trim()}';
    final existing = _findActive(key);
    if (existing != null) return existing;
    final job = JobHandle._(
      id: _nextId(),
      type: JobType.download,
      url: url,
      name: name.trim(),
      artist: artist.trim(),
      format: format,
      bitrate: bitrate,
      picked: null,
      dedupeKey: key,
    );
    _enqueue(job);
    return job;
  }

  JobHandle enqueueConvert({
    required PickedMediaFile picked,
    String name = '',
    String artist = '',
    required AudioFormat format,
    required int bitrate,
  }) {
    final key =
        'convert|${picked.path}|${format.name}|$bitrate|${name.trim()}';
    final existing = _findActive(key);
    if (existing != null) return existing;
    final job = JobHandle._(
      id: _nextId(),
      type: JobType.convert,
      url: picked.path,
      name: name.trim(),
      artist: artist.trim(),
      format: format,
      bitrate: bitrate,
      picked: picked,
      dedupeKey: key,
    );
    _enqueue(job);
    return job;
  }

  JobHandle retryJob(JobHandle job) {
    switch (job.type) {
      case JobType.fetch:
        return enqueueFetch(job.url!);
      case JobType.download:
        return enqueueDownload(
          url: job.url!,
          name: job.resolvedTitle ?? job.name,
          artist: job.resolvedArtist ?? job.artist,
          format: job.format,
          bitrate: job.bitrate,
        );
      case JobType.convert:
        return enqueueConvert(
          picked: job.picked!,
          name: job.resolvedTitle ?? job.name,
          artist: job.resolvedArtist ?? job.artist,
          format: job.format,
          bitrate: job.bitrate,
        );
    }
  }

  Future<void> cancel(String jobId) async {
    final running = _running;
    if (running?.id == jobId) {
      running!.cancelRequested = true;
      running.phaseLabel = 'Canceling…';
      _notify();
      await executor.cancelActive();
      return;
    }
    final index = _queue.indexWhere((job) => job.id == jobId);
    if (index < 0) return;
    final job = _queue.removeAt(index);
    job
      ..status = JobStatus.canceled
      ..phaseLabel = 'Canceled';
    _rememberFinished(job);
    if (!job._done.isCompleted) job._done.complete(job);
    _notify();
  }

  /// Returns and consumes the alert for [jobId], or null when another listener
  /// (for example the global shell) already presented it.
  PendingJobAlert? takeAlert(String jobId) {
    for (final alert in _alerts) {
      if (alert.job.id == jobId && !alert.consumed) {
        alert.consumed = true;
        return alert;
      }
    }
    return null;
  }

  PendingJobAlert? takeNextAlert() {
    for (final alert in _alerts) {
      if (!alert.consumed) {
        alert.consumed = true;
        return alert;
      }
    }
    return null;
  }

  PendingJobAlert? peekNextAlert() {
    for (final alert in _alerts) {
      if (!alert.consumed) return alert;
    }
    return null;
  }

  void _enqueue(JobHandle job) {
    _queue.add(job);
    _notify();
    _pump();
  }

  JobHandle? _findActive(String key) {
    if (_running?.dedupeKey == key) return _running;
    for (final job in _queue) {
      if (job.dedupeKey == key) return job;
    }
    return null;
  }

  void _pump() {
    if (_disposed || _running != null || _queue.isEmpty) return;
    final job = _queue.removeAt(0);
    _running = job;
    job
      ..status = JobStatus.running
      ..phaseLabel = job.type == JobType.fetch
          ? 'Fetching video info…'
          : 'Preparing download…'
      ..currentStep = job.type == JobType.download ? 0 : -1;
    _notify();
    unawaited(_execute(job));
  }

  Future<void> _execute(JobHandle job) async {
    _attachProgress();
    try {
      switch (job.type) {
        case JobType.fetch:
          await _runFetch(job);
        case JobType.download:
          await _runDownload(job);
        case JobType.convert:
          await _runConvert(job);
      }
    } on SonoraException catch (error) {
      job.error = error;
      job.mappedError = mapError(
        code: error.code,
        message: error.message,
        details: error.details,
        context: 'job.${job.type.name}',
      );
    } catch (error) {
      final mapped = mapError(
        code: 'JOB_ERROR',
        message: error.toString(),
        context: 'job.${job.type.name}',
      );
      job.error = SonoraException(
        'JOB_ERROR',
        mapped.message,
        details: mapped.diagnostics,
      );
      job.mappedError = mapped;
    } finally {
      _detachProgress();
      if (_running == job) _running = null;

      final canceled = job.cancelRequested ||
          (job.error?.canceled ?? false) ||
          job.error?.code == 'CANCELED';
      if (canceled) {
        job
          ..status = JobStatus.canceled
          ..phaseLabel = 'Canceled';
      } else if (job.error != null) {
        job.status = JobStatus.failed;
        job.phaseLabel = job.mappedError?.title ?? 'Failed';
      } else {
        job
          ..status = JobStatus.completed
          ..phaseLabel = 'Done'
          ..progress = 1;
      }

      _rememberFinished(job);
      if (!job._done.isCompleted) job._done.complete(job);
      if (job.type != JobType.fetch) {
        if (job.status == JobStatus.completed) {
          _alerts.add(PendingJobAlert(job: job, success: true));
        } else if (job.status == JobStatus.failed) {
          _alerts.add(
            PendingJobAlert(
              job: job,
              success: false,
              mappedError: job.mappedError,
            ),
          );
        }
      }
      _notify();
      _pump();
    }
  }

  Future<void> _runFetch(JobHandle job) async {
    job
      ..currentStep = 1
      ..phaseLabel = 'Fetching video info…';
    _notify();
    final info = await executor.fetchInfo(job.url!);
    job
      ..info = info
      ..resolvedTitle = info.title
      ..resolvedArtist = _artistFor(info);
    if (!job.cancelRequested) _storePreview(job.url!, info);
  }

  /// Prefers the inferred real artist over the raw uploader/channel, while
  /// falling back to the uploader when nothing better can be determined.
  String _artistFor(VideoInfoModel info) {
    final artist = info.displayArtist.trim();
    if (artist.isEmpty || artist == 'Unknown artist') return info.uploader;
    return artist;
  }

  Future<void> _runDownload(JobHandle job) async {
    final url = job.url!;
    var info = job.info ?? _previews[url];

    if (info == null) {
      job
        ..phaseLabel = 'Fetching video info…'
        ..currentStep = 1;
      _notify();
      try {
        info = await executor.fetchInfo(url);
        job.info = info;
        _storePreview(url, info);
      } on SonoraException {
        // Direct-media links may still be downloadable when metadata lookup
        // fails. YouTube/unknown pages require a real title; URL segments never
        // become filenames for them.
        final fallback = suggestDirectMediaName(url);
        if (job.name.trim().isEmpty && fallback.isEmpty) rethrow;
        info = VideoInfoModel(
          title: job.name.trim().isEmpty ? fallback : job.name.trim(),
          uploader: job.artist.trim(),
          webpageUrl: url,
        );
        job.info = info;
      }
    }

    if (job.cancelRequested) return;

    final title = job.name.trim().isNotEmpty ? job.name.trim() : info.title;
    final artist = job.artist.trim().isNotEmpty
        ? job.artist.trim()
        : _artistFor(info);
    job
      ..resolvedTitle = title
      ..resolvedArtist = artist
      ..currentStep = 2
      ..phaseLabel = 'Preparing download…';
    _notify();

    final result = await executor.download(
      url: url,
      title: title,
      artist: artist,
      format: job.format,
      bitrateKbps: job.bitrate,
      durationMs: info.durationSeconds * 1000,
      thumbnail: info.thumbnail,
    );
    job
      ..downloadResult = result
      ..taskId = result.taskId;
  }

  Future<void> _runConvert(JobHandle job) async {
    final picked = job.picked!;
    final title = job.name.trim().isNotEmpty
        ? job.name.trim()
        : cleanSuggestedName(picked.name);
    final artist = job.artist.trim();
    job
      ..resolvedTitle = title
      ..resolvedArtist = artist
      ..phaseLabel = 'Converting to ${job.format.label}…';
    _notify();

    final result = await executor.convert(
      picked: picked,
      format: job.format,
      bitrateKbps: job.bitrate,
      title: title.isEmpty ? null : title,
      artist: artist.isEmpty ? null : artist,
    );
    job
      ..conversionResult = result
      ..taskId = result.taskId;
  }

  void _attachProgress() {
    _progressListener = () {
      final job = _running;
      if (job == null || job.type == JobType.fetch) return;
      final snapshot = executor.progress.value;
      final step = downloadStepIndex(snapshot.phase);
      job.progress = snapshot.fraction.clamp(0.0, 1.0).toDouble();
      if (step >= 0) job.currentStep = step;
      job.phaseLabel = friendlyPhaseLabel(snapshot, job.format);
      _notify();
    };
    executor.progress.addListener(_progressListener!);
  }

  void _detachProgress() {
    final listener = _progressListener;
    if (listener != null) executor.progress.removeListener(listener);
    _progressListener = null;
  }

  void _rememberFinished(JobHandle job) {
    _sessionJobs.insert(0, job);
    if (_sessionJobs.length > _maxSessionJobs) {
      _sessionJobs.removeRange(_maxSessionJobs, _sessionJobs.length);
    }
  }

  void _storePreview(String url, VideoInfoModel info) {
    _previews[url] = info;
    _previewOrder.removeWhere((entry) => entry.url == url);
    _previewOrder.insert(0, _PreviewEntry(url, info));
    while (_previewOrder.length > maxPreviews) {
      final removed = _previewOrder.removeLast();
      if (!_previewOrder.any((entry) => entry.url == removed.url)) {
        _previews.remove(removed.url);
      }
    }
    unawaited(_persistPreviews());
    _notify();
  }

  Future<void> _persistPreviews() async {
    if (_disposed) return;
    try {
      final payload = _previewOrder
          .map(
            (entry) => <String, dynamic>{
              'url': entry.url,
              'info': entry.info.toJson(),
            },
          )
          .toList(growable: false);
      await _prefs.setString(previewStorageKey, jsonEncode(payload));
    } catch (_) {
      // Preview persistence is a convenience, never a hard requirement.
    }
  }

  String _nextId() {
    _sequence++;
    return 'job_${DateTime.now().microsecondsSinceEpoch}_$_sequence';
  }

  void _notify() {
    if (_disposed) return;
    _syncForegroundNotification();
    notifyListeners();
  }

  /// Mirrors the queue in the ongoing Android notification. Repeated identical
  /// states are dropped so the native channel only sees phase or percent
  /// changes.
  void _syncForegroundNotification() {
    final bridge = notificationBridge;
    if (bridge == null) return;

    if (!isBusy) {
      if (!_notificationActive) return;
      _notificationActive = false;
      _lastNotificationSignature = null;
      unawaited(() async {
        try {
          await bridge.stop();
        } catch (_) {
          // Diagnostics only.
        }
      }());
      return;
    }

    final job = _running;
    final title = job?.displayTitle ?? 'Sonora job';
    final label = job?.phaseLabel ?? 'Waiting…';
    final queued = _queue.length;
    final text = queued > 0 ? '$label · $queued queued' : label;
    final percent = job == null ||
            job.type == JobType.fetch ||
            job.progress <= 0.001
        ? -1
        : (job.progress.clamp(0.0, 1.0) * 100).round();

    final signature = '$title|$text|$percent';
    final alreadyActive = _notificationActive;
    if (alreadyActive && signature == _lastNotificationSignature) return;
    _notificationActive = true;
    _lastNotificationSignature = signature;

    unawaited(() async {
      try {
        if (alreadyActive) {
          await bridge.update(
            title: title,
            text: text,
            progressPercent: percent,
          );
        } else {
          await bridge.start(
            title: title,
            text: text,
            progressPercent: percent,
          );
        }
      } catch (_) {
        // Diagnostics only.
      }
    }());
  }

  @override
  void dispose() {
    _disposed = true;
    _detachProgress();
    if (_notificationActive) {
      _notificationActive = false;
      unawaited(() async {
        try {
          await notificationBridge?.stop();
        } catch (_) {
          // Diagnostics only.
        }
      }());
    }
    for (final job in _queue) {
      job
        ..status = JobStatus.canceled
        ..phaseLabel = 'Canceled';
      if (!job._done.isCompleted) job._done.complete(job);
    }
    _queue.clear();
    super.dispose();
  }
}

String friendlyPhaseLabel(OperationProgress progress, AudioFormat format) {
  final line = (progress.line ?? '').toLowerCase();
  switch (progress.phase) {
    case ProgressPhase.idle:
      return 'Waiting…';
    case ProgressPhase.searching:
      return 'Searching YouTube…';
    case ProgressPhase.fetching:
      return 'Fetching video info…';
    case ProgressPhase.converting:
      return 'Converting to ${format.label}…';
    case ProgressPhase.finishing:
      return 'Adding cover & tags…';
    case ProgressPhase.saving:
      return 'Saving to your music…';
    case ProgressPhase.done:
      return 'Finishing touches…';
    case ProgressPhase.downloading:
      if (line.contains('merging') ||
          line.contains('metadata') ||
          line.contains('embed')) {
        return 'Finishing touches…';
      }
      if (line.contains('solving js challenges') ||
          line.contains('extracting') ||
          line.contains('js challenge')) {
        return 'Preparing download…';
      }
      if (line.contains('downloading') || line.contains('destination')) {
        return 'Downloading audio…';
      }
      return 'Preparing download…';
  }
}
