import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

import 'converter_service.dart';
import 'diagnostics_store.dart';
import 'error_mapper.dart';
import 'history_store.dart';
import 'library_store.dart';
import 'models.dart';
import 'settings_store.dart';

class YtdlpService {
  YtdlpService({
    required this.converter,
    required this.library,
    required this.history,
    required this.diagnostics,
    required this.settings,
  }) {
    if (!kIsWeb) {
      _eventSubscription = _events.receiveBroadcastStream().listen(
        _handleEvent,
        onError: (Object error) {
          diagnostics.add(
            channel: 'sonora/ytdlp/events',
            method: 'stream',
            code: 'EVENT_STREAM',
            message: error.toString(),
          );
        },
      );
    }
  }

  static const MethodChannel _channel = MethodChannel('sonora/ytdlp');
  static const MethodChannel _mediaStore = MethodChannel('sonora/mediastore');
  static const EventChannel _events = EventChannel('sonora/ytdlp/events');

  final ConverterService converter;
  final LibraryStore library;
  final HistoryStore history;
  final DiagnosticsStore diagnostics;
  final SettingsStore settings;

  final ValueNotifier<OperationProgress> progress =
      ValueNotifier<OperationProgress>(
    const OperationProgress(phase: ProgressPhase.idle, fraction: 0),
  );

  final Map<String, Future<DownloadResult>> _activeDownloads =
      <String, Future<DownloadResult>>{};
  final Map<String, Future<ConversionResult>> _activeConversions =
      <String, Future<ConversionResult>>{};

  StreamSubscription<dynamic>? _eventSubscription;
  Future<EngineInfo>? _initFuture;
  bool _initialized = false;
  String _engineVersion = 'Unavailable';
  String? _currentProcessId;
  String? _currentTaskId;
  ProgressPhase _phase = ProgressPhase.idle;
  int _lastReportedPercent = -1;

  bool get isInitialized => _initialized;
  String get engineVersion => _engineVersion;

  Future<EngineInfo> initEngine({
    Duration timeout = const Duration(minutes: 3),
  }) {
    if (kIsWeb) {
      return Future<EngineInfo>.error(
        const SonoraException(
          'ENGINE_UNAVAILABLE',
          'The download engine is only available in the Android app.',
        ),
      );
    }
    if (_initialized) {
      return Future<EngineInfo>.value(
        EngineInfo(ready: true, version: _engineVersion),
      );
    }
    final existing = _initFuture;
    if (existing != null) return existing;

    final future = _invokeInit(timeout);
    _initFuture = future;
    return future.whenComplete(() {
      if (!_initialized) _initFuture = null;
    });
  }

  Future<EngineInfo> _invokeInit(Duration timeout) async {
    try {
      final result = await _channel
          .invokeMapMethod<String, dynamic>('initEngine')
          .timeout(timeout);
      final version = result?['version']?.toString() ?? 'Unavailable';
      final info = EngineInfo(
        ready: result?['ready'] == true,
        version: version,
        python: result?['python']?.toString(),
      );
      _initialized = info.ready;
      _engineVersion = info.version;
      return info;
    } on TimeoutException {
      throw const SonoraException(
        'YTDLP_INIT',
        'Engine initialization timed out. Try again or update the engine in Settings.',
      );
    } on PlatformException catch (error) {
      _recordError('initEngine', error.code, error.message, error.details);
      final mapped = mapError(
        code: error.code,
        message: error.message,
        details: error.details?.toString(),
        context: 'ytdlp.initEngine',
      );
      throw SonoraException(
        error.code,
        mapped.message,
        details: mapped.diagnostics,
      );
    } on MissingPluginException catch (error) {
      throw SonoraException(
        'ENGINE_UNAVAILABLE',
        'The native engine is not available in this build.',
        details: error.toString(),
      );
    } catch (error) {
      throw SonoraException(
        'YTDLP_INIT',
        'The download engine could not start.',
        details: error.toString(),
      );
    }
  }

  /// Independent of init/update and never throws.
  Future<String> getVersion() async {
    if (kIsWeb) return 'Unavailable';
    try {
      final version = await _channel
          .invokeMethod<String>('getVersion')
          .timeout(const Duration(seconds: 12));
      if (version == null || version.trim().isEmpty) return 'Unavailable';
      return version;
    } catch (_) {
      return 'Unavailable';
    }
  }

  Future<String> updateEngine() async {
    if (kIsWeb) {
      throw const SonoraException(
        'ENGINE_UNAVAILABLE',
        'Engine updates need the Android app.',
      );
    }
    await initEngine();
    try {
      final result = await _channel
          .invokeMapMethod<String, dynamic>('updateEngine')
          .timeout(const Duration(minutes: 5));
      final version = result?['version']?.toString() ?? _engineVersion;
      _engineVersion = version;
      return version;
    } on TimeoutException {
      throw const SonoraException(
        'YTDLP_UPDATE',
        'The engine update timed out. Check your connection and try again.',
      );
    } on PlatformException catch (error) {
      _recordError('updateEngine', error.code, error.message, error.details);
      final mapped = mapError(
        code: error.code,
        message: error.message,
        details: error.details?.toString(),
        context: 'ytdlp.updateEngine',
      );
      throw SonoraException(
        error.code,
        mapped.message,
        details: mapped.diagnostics,
      );
    } catch (error) {
      throw SonoraException(
        'YTDLP_UPDATE',
        'The engine could not be updated.',
        details: error.toString(),
      );
    }
  }

  Future<VideoInfoModel> getInfo(String url) async {
    if (kIsWeb) {
      throw const SonoraException(
        'ENGINE_UNAVAILABLE',
        'Video previews need the Android app.',
      );
    }
    await initEngine();
    try {
      final result = await _channel
          .invokeMapMethod<String, dynamic>('getInfo', <String, dynamic>{
        'url': url,
      }).timeout(const Duration(seconds: 120));
      if (result == null) {
        throw const SonoraException(
          'YTDLP_ERROR',
          'The engine returned no video information.',
        );
      }
      return VideoInfoModel.fromMap(result, fallbackUrl: url);
    } on PlatformException catch (error) {
      _recordError('getInfo', error.code, error.message, error.details);
      final mapped = mapError(
        code: error.code,
        message: error.message,
        details: error.details?.toString(),
        context: 'ytdlp.getInfo',
      );
      throw SonoraException(
        error.code,
        mapped.message,
        details: mapped.diagnostics,
      );
    } on TimeoutException {
      throw const SonoraException(
        'YTDLP_ERROR',
        'Fetching video information timed out. Check your connection.',
      );
    }
  }

  /// Resolves a direct best-audio stream URL for [url] (yt-dlp `-g`) so the
  /// preview can play while fetch/download jobs run in the background.
  /// Stream URLs expire, so callers should treat the result as short-lived.
  Future<String> getAudioStreamUrl(String url) async {
    if (kIsWeb) {
      throw const SonoraException(
        'ENGINE_UNAVAILABLE',
        'Streaming previews need the Android app.',
      );
    }
    await initEngine();
    try {
      final result = await _channel
          .invokeMapMethod<String, dynamic>('getStreamUrl', <String, dynamic>{
        'url': url,
      }).timeout(const Duration(seconds: 90));
      final streamUrl = result?['streamUrl']?.toString() ?? '';
      if (streamUrl.isEmpty) {
        throw const SonoraException(
          'YTDLP_ERROR',
          'The engine returned no audio stream.',
        );
      }
      return streamUrl;
    } on SonoraException {
      rethrow;
    } on PlatformException catch (error) {
      _recordError('getStreamUrl', error.code, error.message, error.details);
      final mapped = mapError(
        code: error.code,
        message: error.message,
        details: error.details?.toString(),
        context: 'ytdlp.getStreamUrl',
      );
      throw SonoraException(
        error.code,
        mapped.message,
        details: mapped.diagnostics,
      );
    } on TimeoutException {
      throw const SonoraException(
        'YTDLP_ERROR',
        'Getting the audio stream timed out. Check your connection.',
      );
    }
  }

  /// Runs a YouTube-style search through the app's yt-dlp engine and
  /// returns the parsed results. Uses `execute` + `--dump-single-json` on the
  /// native side (never `getInfo`, which is for a single video).
  Future<List<VideoInfoModel>> searchVideos(
    String query, {
    int limit = 12,
  }) async {
    if (kIsWeb) {
      throw const SonoraException(
        'ENGINE_UNAVAILABLE',
        'Video search needs the Android app.',
      );
    }
    final input = ytSearchInput(query, limit: limit);
    await initEngine();
    try {
      final raw = await _channel
          .invokeMethod<String>('searchVideos', <String, dynamic>{
        'input': input,
      }).timeout(const Duration(seconds: 120));
      return parseVideoSearchResults(raw);
    } on PlatformException catch (error) {
      _recordError('searchVideos', error.code, error.message, error.details);
      final mapped = mapError(
        code: error.code,
        message: error.message,
        details: error.details?.toString(),
        context: 'ytdlp.searchVideos',
      );
      throw SonoraException(
        error.code,
        mapped.message,
        details: mapped.diagnostics,
      );
    } on TimeoutException {
      throw const SonoraException(
        'YTDLP_ERROR',
        'Search timed out. Check your connection and try again.',
      );
    }
  }

  Future<DownloadResult> downloadAudio({
    required String url,
    required String title,
    required AudioFormat format,
    required int bitrateKbps,
    String? artist,
    int durationMs = 0,
    String? thumbnail,
  }) {
    if (kIsWeb) {
      return Future<DownloadResult>.error(
        const SonoraException(
          'ENGINE_UNAVAILABLE',
          'Downloads need the Android app.',
        ),
      );
    }

    final key = '$url|${format.name}|$bitrateKbps';
    final existing = _activeDownloads[key];
    if (existing != null) return existing;

    final future = _doDownload(
      url: url,
      title: title,
      format: format,
      bitrateKbps: bitrateKbps,
      artist: artist,
      durationMs: durationMs,
      thumbnail: thumbnail,
    );
    _activeDownloads[key] = future;
    return future.whenComplete(() {
      _activeDownloads.remove(key);
    });
  }

  Future<DownloadResult> _doDownload({
    required String url,
    required String title,
    required AudioFormat format,
    required int bitrateKbps,
    String? artist,
    required int durationMs,
    String? thumbnail,
  }) async {
    await initEngine();

    final task = history.addTask(
      action: TaskAction.download,
      source: url,
      title: title,
      format: format,
      bitrate: bitrateKbps,
      artist: artist,
      thumbnail: thumbnail,
      durationMs: durationMs,
    );
    final taskId = task.id;

    Directory? operationDir;
    final warnings = <String>[];
    String? publicUri;
    _currentTaskId = taskId;
    _lastReportedPercent = -1;

    try {
      final temp = await getTemporaryDirectory();
      operationDir = Directory(
        '${temp.path}/sonora_dl_${DateTime.now().microsecondsSinceEpoch}',
      );
      await operationDir.create(recursive: true);

      final processId =
          'sonora_${DateTime.now().microsecondsSinceEpoch}_${taskId.hashCode}';
      _currentProcessId = processId;
      _setProgress(ProgressPhase.downloading, 0, taskId);

      final result = await _channel
          .invokeMapMethod<String, dynamic>('download', <String, dynamic>{
        'url': url,
        'outDirPath': operationDir.path,
        'fileNameBase': sanitizeFileName(title, fallback: 'sonora_audio'),
        'processId': processId,
      }).timeout(const Duration(minutes: 30));

      final downloadedPath = result?['filePath']?.toString();
      if (downloadedPath == null || downloadedPath.isEmpty) {
        throw const SonoraException(
          'YTDLP_ERROR',
          'The engine finished without reporting an output file.',
        );
      }

      _setProgress(ProgressPhase.downloading, 0.5, taskId);
      _setProgress(ProgressPhase.converting, 0.5, taskId);
      final converted = await converter.convertToFile(
        inputPath: downloadedPath,
        format: format,
        bitrateKbps: bitrateKbps,
        title: title,
        artist: artist,
        outputDir: operationDir.path,
        onProgress: (fraction) {
          _setProgress(
            ProgressPhase.converting,
            0.5 + (fraction * 0.35),
            taskId,
          );
        },
      );

      // Adding cover art / finishing touches before the final save step.
      _setProgress(ProgressPhase.finishing, 0.86, taskId);
      var track = await library.importFile(
        File(converted.path),
        title: title,
        artist: artist,
        durationMs: converted.durationMs > 0 ? converted.durationMs : durationMs,
        sourceUrl: url,
        preferredName: '${sanitizeFileName(title)}.${format.extension}',
      );

      track = await _applyPublicCopy(track, title, artist ?? '', warnings);
      publicUri = track.contentUri;

      // Download and save the YouTube thumbnail as cover art for the library.
      if (thumbnail != null && thumbnail.isNotEmpty) {
        final thumbPath = await _downloadThumbnail(
          thumbnail,
          sanitizeFileName(title, fallback: 'sonora_audio'),
        );
        if (thumbPath != null) {
          track = track.copyWith(artworkPath: thumbPath, thumbnailUrl: thumbnail);
          await library.updateTrack(
            track,
            artworkPath: thumbPath,
            thumbnailUrl: thumbnail,
          );
        }
      }

      _setProgress(ProgressPhase.saving, 0.96, taskId);
      history.completeTask(
        taskId,
        outputPath: track.filePath,
        sizeBytes: track.sizeBytes,
        durationMs: track.durationMs,
        title: track.title,
        artist: track.artist,
        contentUri: publicUri,
      );
      _setProgress(ProgressPhase.done, 1, taskId);

      return DownloadResult(
        track: track,
        publicUri: publicUri,
        warnings: warnings,
        taskId: taskId,
      );
    } on SonoraException catch (error) {
      final mapped = mapError(
        code: error.code,
        message: error.message,
        details: error.details,
        context: 'ytdlp.download',
      );
      if (error.canceled || error.code == 'CANCELED') {
        history.cancelTask(taskId);
      } else {
        history.failTask(
          taskId,
          code: error.code,
          message: mapped.message,
          diagnostics: mapped.diagnostics,
        );
      }
      diagnostics.add(
        channel: 'sonora/ytdlp',
        method: 'download',
        code: error.code,
        message: mapped.message,
        details: mapped.diagnostics,
      );
      throw SonoraException(
        error.code,
        mapped.message,
        details: mapped.diagnostics,
        canceled: error.canceled,
      );
    } on PlatformException catch (error) {
      final mapped = mapError(
        code: error.code,
        message: error.message,
        details: error.details?.toString(),
        context: 'ytdlp.download',
      );
      if (mapped.canceled || error.code == 'CANCELED') {
        history.cancelTask(taskId);
      } else {
        history.failTask(
          taskId,
          code: error.code,
          message: mapped.message,
          diagnostics: mapped.diagnostics,
        );
      }
      _recordError('download', error.code, error.message, error.details);
      throw SonoraException(
        error.code,
        mapped.message,
        details: mapped.diagnostics,
        canceled: mapped.canceled,
      );
    } catch (error) {
      final mapped = mapError(
        code: 'YTDLP_ERROR',
        message: error.toString(),
        context: 'ytdlp.download',
      );
      history.failTask(
        taskId,
        code: 'YTDLP_ERROR',
        message: mapped.message,
        diagnostics: mapped.diagnostics,
      );
      _recordError('download', 'YTDLP_ERROR', error.toString(), null);
      throw SonoraException(
        'YTDLP_ERROR',
        mapped.message,
        details: mapped.diagnostics,
      );
    } finally {
      _currentProcessId = null;
      _currentTaskId = null;
      _phase = ProgressPhase.idle;
      if (operationDir != null) {
        try {
          if (operationDir.existsSync()) {
            await operationDir.delete(recursive: true);
          }
        } catch (_) {
          // Temporary files are best-effort cleanup.
        }
      }
    }
  }

  Future<ConversionResult> convertPickedFile({
    required PickedMediaFile picked,
    required AudioFormat format,
    required int bitrateKbps,
    String? title,
    String? artist,
  }) {
    if (kIsWeb) {
      return Future<ConversionResult>.error(
        const SonoraException(
          'ENGINE_UNAVAILABLE',
          'Conversions need the Android app.',
        ),
      );
    }

    final key = '${picked.path}|${format.name}|$bitrateKbps';
    final existing = _activeConversions[key];
    if (existing != null) return existing;

    final future = _doConvertPicked(
      picked: picked,
      format: format,
      bitrateKbps: bitrateKbps,
      title: title,
      artist: artist,
    );
    _activeConversions[key] = future;
    return future.whenComplete(() {
      _activeConversions.remove(key);
    });
  }

  Future<ConversionResult> _doConvertPicked({
    required PickedMediaFile picked,
    required AudioFormat format,
    required int bitrateKbps,
    String? title,
    String? artist,
  }) async {
    final displayTitle = (title?.trim().isNotEmpty ?? false)
        ? title!.trim()
        : _stripExtension(picked.name);
    final task = history.addTask(
      action: TaskAction.convert,
      source: picked.path,
      title: displayTitle,
      format: format,
      bitrate: bitrateKbps,
      inputLabel: picked.name,
      artist: artist,
    );
    final taskId = task.id;
    final warnings = <String>[];
    String? publicUri;
    _currentTaskId = taskId;
    _lastReportedPercent = -1;

    try {
      _setProgress(ProgressPhase.converting, 0, taskId);
      final output = await converter.convertToFile(
        inputPath: picked.path,
        format: format,
        bitrateKbps: bitrateKbps,
        title: displayTitle,
        artist: artist,
        onProgress: (fraction) {
          _setProgress(ProgressPhase.converting, fraction, taskId);
        },
      );

      _setProgress(ProgressPhase.saving, 0.97, taskId);
      var track = await library.importFile(
        File(output.path),
        title: displayTitle,
        artist: artist,
        durationMs: output.durationMs,
        preferredName: '${sanitizeFileName(displayTitle)}.${format.extension}',
      );

      track = await _applyPublicCopy(track, displayTitle, artist ?? '', warnings);
      publicUri = track.contentUri;

      history.completeTask(
        taskId,
        outputPath: track.filePath,
        sizeBytes: track.sizeBytes,
        durationMs: track.durationMs,
        title: track.title,
        artist: track.artist,
        contentUri: publicUri,
      );
      _setProgress(ProgressPhase.done, 1, taskId);

      if (output.path != track.filePath) {
        try {
          final tempFile = File(output.path);
          if (tempFile.existsSync()) await tempFile.delete();
        } catch (_) {
          // Temp cleanup is best-effort.
        }
      }

      return ConversionResult(
        track: track,
        publicUri: publicUri,
        warnings: warnings,
        taskId: taskId,
      );
    } on SonoraException catch (error) {
      final mapped = mapError(
        code: error.code,
        message: error.message,
        details: error.details,
        context: 'converter.convert',
      );
      if (error.canceled || error.code == 'CANCELED') {
        history.cancelTask(taskId);
      } else {
        history.failTask(
          taskId,
          code: error.code,
          message: mapped.message,
          diagnostics: mapped.diagnostics,
        );
      }
      diagnostics.add(
        channel: 'sonora/converter',
        method: 'convert',
        code: error.code,
        message: mapped.message,
        details: mapped.diagnostics,
      );
      throw SonoraException(
        error.code,
        mapped.message,
        details: mapped.diagnostics,
        canceled: error.canceled,
      );
    } catch (error) {
      final mapped = mapError(
        code: 'FFMPEG_ERROR',
        message: error.toString(),
        context: 'converter.convert',
      );
      history.failTask(
        taskId,
        code: 'FFMPEG_ERROR',
        message: mapped.message,
        diagnostics: mapped.diagnostics,
      );
      _recordError('convert', 'FFMPEG_ERROR', error.toString(), null);
      throw SonoraException(
        'FFMPEG_ERROR',
        mapped.message,
        details: mapped.diagnostics,
      );
    } finally {
      _currentTaskId = null;
      _phase = ProgressPhase.idle;
    }
  }

  Future<bool> cancelActive() async {
    final processId = _currentProcessId;
    var canceled = false;
    if (processId != null) {
      try {
        canceled = await _channel.invokeMethod<bool>(
              'cancelDownload',
              <String, dynamic>{'processId': processId},
            ) ??
            false;
      } catch (_) {
        canceled = false;
      }
    }
    final converterCanceled = await converter.cancel();
    return canceled || converterCanceled;
  }

  /// Best-effort rename of the public Music/Sonora copy created by
  /// [saveToMusic]. Only meaningful when the track has a stored content URI.
  Future<bool> renameMedia({
    required String uri,
    required String displayName,
  }) async {
    if (kIsWeb || uri.isEmpty || displayName.trim().isEmpty) return false;
    try {
      return await _mediaStore.invokeMethod<bool>(
            'renameMedia',
            <String, dynamic>{'uri': uri, 'displayName': displayName},
          ) ??
          false;
    } on MissingPluginException catch (error) {
      diagnostics.add(
        channel: 'sonora/mediastore',
        method: 'renameMedia',
        code: 'MEDIASTORE_UNAVAILABLE',
        message: error.toString(),
      );
      return false;
    } on PlatformException catch (error) {
      diagnostics.add(
        channel: 'sonora/mediastore',
        method: 'renameMedia',
        code: error.code,
        message: error.message ?? 'Could not rename the Music copy.',
        details: error.details?.toString(),
      );
      return false;
    } catch (error) {
      diagnostics.add(
        channel: 'sonora/mediastore',
        method: 'renameMedia',
        code: 'MEDIASTORE_ERROR',
        message: error.toString(),
      );
      return false;
    }
  }

  /// Copies the track to the user's chosen public destination, records the
  /// plain location label, and returns the updated track. Failures become
  /// warnings so the canonical library copy still counts as a success.
  Future<LibraryTrack> _applyPublicCopy(
    LibraryTrack track,
    String title,
    String artist,
    List<String> warnings,
  ) async {
    try {
      final copy = await _savePublicCopy(track, title, artist);
      if (copy.warning != null) {
        warnings.add(copy.warning!);
      }
      if (copy.uri != null) {
        await library.updateTrack(
          track,
          contentUri: copy.uri,
          publicLocation: copy.location,
        );
        return track.copyWith(
          contentUri: copy.uri,
          publicLocation: copy.location,
        );
      }
      await library.updateTrack(track, publicLocation: copy.location);
      return track.copyWith(publicLocation: copy.location);
    } on SonoraException catch (error) {
      warnings.add(error.message);
      diagnostics.add(
        channel: 'sonora/mediastore',
        method: 'savePublicCopy',
        code: error.code,
        message: error.message,
        details: error.details,
      );
      return track;
    }
  }

  /// Downloads a YouTube thumbnail image and saves it to the library directory
  /// so it can be shown as cover art in the player. Returns the local file path
  /// or null on failure (non-fatal — cover art is best-effort only).
  Future<String?> _downloadThumbnail(String thumbnailUrl, String fileNameBase) async {
    try {
      final directory = Directory(library.libraryPath);
      if (!directory.existsSync()) {
        await directory.create(recursive: true);
      }
      final httpClient = HttpClient();
      final request = await httpClient.getUrl(Uri.parse(thumbnailUrl));
      final response = await request.close();
      if (response.statusCode == 200) {
        final bytes = <int>[];
        await for (final data in response) {
          bytes.addAll(data);
        }
        final thumbnailFile = File(
          '${directory.path}/${sanitizeFileName(fileNameBase, fallback: 'thumb')}.jpg',
        );
        await thumbnailFile.writeAsBytes(bytes);
        return thumbnailFile.path;
      }
    } catch (_) {
      // Cover art is best-effort; a missing thumbnail is not an error.
    }
    return null;
  }

  Future<_PublicCopy> _savePublicCopy(
    LibraryTrack track,
    String title,
    String artist,
  ) async {
    if (kIsWeb) {
      return const _PublicCopy(location: 'Sonora library');
    }

    final settingsValue = settings.value;
    final destination = settingsValue.saveDestination;
    final plan = planSave(
      destination,
      customFolderUri: settingsValue.customFolderUri,
    );

    switch (plan.kind) {
      case SaveKind.none:
        return _PublicCopy(
          location: publicLocationLabel(SaveDestination.appOnly),
        );
      case SaveKind.mediaStoreAudio:
      case SaveKind.mediaStoreDownloads:
        final uri = await _saveToMediaStore(track, title, artist, plan);
        // A custom destination without a URI routes through the Phone Music
        // plan, so label the copy by where it actually went.
        final effective = plan.kind == SaveKind.mediaStoreDownloads
            ? SaveDestination.downloads
            : SaveDestination.phoneMusic;
        return _PublicCopy(
          uri: uri,
          location: publicLocationLabel(effective),
        );
      case SaveKind.tree:
        try {
          final uri = await _saveToTree(track, title, plan.treeUri);
          return _PublicCopy(
            uri: uri,
            location: publicLocationLabel(
              SaveDestination.customFolder,
              customFolderName: settingsValue.customFolderName,
            ),
          );
        } on SonoraException catch (error) {
          diagnostics.add(
            channel: 'sonora/mediastore',
            method: 'saveToTree',
            code: error.code,
            message: error.message,
            details: error.details,
          );
          // The custom folder is best-effort: keep a visible warning and fall
          // back to Phone Music so the user still gets a copy.
          try {
            final uri = await _saveToMediaStore(
              track,
              title,
              artist,
              phoneMusicPlan,
            );
            return _PublicCopy(
              uri: uri,
              location: publicLocationLabel(SaveDestination.phoneMusic),
              warning: 'Could not save to the custom folder '
                  '(${error.message}). Saved to the Phone Music folder instead.',
            );
          } on SonoraException catch (fallbackError) {
            throw SonoraException(
              'MEDIASTORE_ERROR',
              'Could not save to the custom folder or the Phone Music folder.',
              details: 'custom: ${error.message} | '
                  'phone music: ${fallbackError.message}',
            );
          }
        }
    }
  }

  Future<String?> _saveToMediaStore(
    LibraryTrack track,
    String title,
    String artist,
    SavePlan plan,
  ) async {
    if (kIsWeb) return null;

    Future<String?> invoke() {
      return _mediaStore.invokeMethod<String>('saveToMusic', <String, dynamic>{
        'filePath': track.filePath,
        'displayName': '${sanitizeFileName(title)}.${track.format.extension}',
        'mime': track.format.mimeType,
        'title': title,
        'artist': artist,
        'collection': plan.collection,
        'relativePath': plan.relativePath,
      });
    }

    try {
      return await invoke();
    } on MissingPluginException {
      throw const SonoraException(
        'MEDIASTORE_ERROR',
        'Saving a public copy is not available in this build.',
      );
    } on PlatformException catch (error) {
      if (error.code == 'MEDIASTORE_PERMISSION') {
        final status = await Permission.storage.request();
        if (status.isGranted) {
          try {
            return await invoke();
          } on PlatformException catch (retryError) {
            throw SonoraException(
              retryError.code,
              'Android refused to copy the track into ${plan.relativePath}.',
              details: retryError.details?.toString(),
            );
          }
        }
        throw SonoraException(
          'MEDIASTORE_PERMISSION',
          'Storage permission was not granted.',
          details: error.details?.toString(),
        );
      }
      throw SonoraException(
        error.code,
        'Android could not copy the track into ${plan.relativePath}.',
        details: error.details?.toString(),
      );
    }
  }

  Future<String?> _saveToTree(
    LibraryTrack track,
    String title,
    String treeUri,
  ) async {
    if (kIsWeb) return null;

    try {
      final uri = await _mediaStore.invokeMethod<String>(
        'saveToTree',
        <String, dynamic>{
          'filePath': track.filePath,
          'treeUri': treeUri,
          'displayName': '${sanitizeFileName(title)}.${track.format.extension}',
          'mime': track.format.mimeType,
        },
      );
      if (uri == null || uri.isEmpty) {
        throw const SonoraException(
          'MEDIASTORE_ERROR',
          'The custom folder did not report a saved file.',
        );
      }
      return uri;
    } on MissingPluginException {
      throw const SonoraException(
        'MEDIASTORE_ERROR',
        'Saving to a custom folder is not available in this build.',
      );
    } on PlatformException catch (error) {
      throw SonoraException(
        error.code,
        'Android could not copy the track into the custom folder.',
        details: error.details?.toString(),
      );
    }
  }

  void _handleEvent(dynamic event) {
    if (event is! Map) return;
    if (_phase != ProgressPhase.downloading) return;
    final percent = (event['percent'] as num?)?.toDouble() ?? 0;
    final line = event['line']?.toString();
    final eta = (event['etaSeconds'] as num?)?.toInt();
    _setProgress(
      ProgressPhase.downloading,
      (percent.clamp(0.0, 1.0) * 0.5).toDouble(),
      _currentTaskId,
      line: line,
      etaSeconds: eta,
    );
  }

  void _setProgress(
    ProgressPhase phase,
    double fraction,
    String? taskId, {
    String? line,
    int? etaSeconds,
  }) {
    _phase = phase;
    final clamped = fraction.clamp(0.0, 1.0).toDouble();
    progress.value = OperationProgress(
      phase: phase,
      fraction: clamped,
      line: line,
      etaSeconds: etaSeconds,
    );
    if (taskId != null) {
      final percent = (clamped * 100).round();
      if (percent != _lastReportedPercent) {
        _lastReportedPercent = percent;
        history.setProgress(taskId, clamped);
      }
    }
  }

  void _recordError(
    String method,
    String code,
    String? message,
    Object? details,
  ) {
    diagnostics.add(
      channel: 'sonora/ytdlp',
      method: method,
      code: code,
      message: message ?? 'No message',
      details: details?.toString(),
    );
  }

  void dispose() {
    _eventSubscription?.cancel();
    progress.dispose();
  }
}

class _PublicCopy {
  const _PublicCopy({this.uri, required this.location, this.warning});

  final String? uri;
  final String location;
  final String? warning;
}

String _stripExtension(String name) {
  final index = name.lastIndexOf('.');
  if (index <= 0) return name;
  return name.substring(0, index);
}

/// Builds a yt-dlp search input such as `ytsearch12:cats`. Collapses
/// whitespace, clamps [limit] to 1..25, and rejects a blank query locally
/// (no native call). Kept pure so it can be unit tested.
String ytSearchInput(String query, {int limit = 12}) {
  final collapsed = query.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (collapsed.isEmpty) {
    throw const SonoraException(
      'YTDLP_ERROR',
      'Type something to search for.',
    );
  }
  return 'ytsearch${limit.clamp(1, 25)}:$collapsed';
}

String? _firstNonEmptyString(Object? a, [Object? b, Object? c]) {
  for (final value in <Object?>[a, b, c]) {
    if (value is String && value.trim().isNotEmpty) return value.trim();
  }
  return null;
}

/// Parses the JSON printed by `--dump-single-json --flat-playlist` into
/// video results. Tolerates null/malformed entries and missing fields so a
/// single bad entry never breaks the whole search. Kept pure for tests.
List<VideoInfoModel> parseVideoSearchResults(String? raw) {
  if (raw == null || raw.trim().isEmpty) return const <VideoInfoModel>[];
  Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } catch (_) {
    return const <VideoInfoModel>[];
  }
  final entries = decoded is Map ? decoded['entries'] : null;
  if (entries is! List) return const <VideoInfoModel>[];
  final results = <VideoInfoModel>[];
  for (final entry in entries) {
    if (entry is! Map) continue;
    final id = entry['id'] is String ? (entry['id'] as String).trim() : '';
    if (id.isEmpty) continue;

    // Flat searches often return `url` as a bare video id, not a real URL.
    final rawUrl = _firstNonEmptyString(entry['webpage_url'], entry['url']);
    final url = (rawUrl != null && rawUrl.contains('://'))
        ? _upgradeToHttps(rawUrl)
        : 'https://www.youtube.com/watch?v=$id';

    final duration = entry['duration'];
    final creators = entry['creators'];
    final creatorText = creators is List
        ? creators
            .whereType<String>()
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty)
            .join(', ')
        : null;

    results.add(VideoInfoModel.fromMap(<String, dynamic>{
      'title': _firstNonEmptyString(entry['title'], entry['fulltitle']) ??
          'Untitled',
      'uploader': _firstNonEmptyString(
            entry['uploader'],
            entry['channel'],
            entry['extractor'],
          ) ?? 'Unknown channel',
      'channel': _firstNonEmptyString(entry['channel'], entry['uploader']),
      'artist': _firstNonEmptyString(
        entry['artist'],
        entry['creator'],
        creatorText,
      ),
      'webpageUrl': url,
      'thumbnail': _pickThumbnail(entry, url),
      'durationSeconds': duration is num
          ? duration.round()
          : int.tryParse(duration?.toString() ?? '') ?? 0,
    }));
  }
  return List<VideoInfoModel>.unmodifiable(results);
}

String _upgradeToHttps(String url) =>
    url.startsWith('http://') ? 'https://${url.substring(7)}' : url;

/// Prefers a direct thumbnail, then the best URL from `thumbnails[]`, and
/// finally synthesizes YouTube's standard cover for the video id.
String? _pickThumbnail(Map entry, String? webpageUrl) {
  final direct = _firstNonEmptyString(entry['thumbnail']);
  if (direct != null) return _upgradeToHttps(direct);
  final thumbs = entry['thumbnails'];
  if (thumbs is List) {
    for (final thumb in thumbs.reversed) {
      if (thumb is! Map) continue;
      final url = _firstNonEmptyString(thumb['url']);
      if (url != null) return _upgradeToHttps(url);
    }
  }
  return youtubeThumbnailUrl(webpageUrl);
}
