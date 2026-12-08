import 'dart:async';
import 'dart:io';

import 'package:ffmpeg_kit_flutter_new_audio/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_audio/ffmpeg_session.dart';
import 'package:ffmpeg_kit_flutter_new_audio/ffprobe_kit.dart';
import 'package:ffmpeg_kit_flutter_new_audio/return_code.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'format_args.dart';
import 'models.dart';

class ConverterService {
  ConverterService();

  final ValueNotifier<OperationProgress> progress =
      ValueNotifier<OperationProgress>(
    const OperationProgress(phase: ProgressPhase.idle, fraction: 0),
  );

  final Map<String, Future<ConversionOutput>> _active =
      <String, Future<ConversionOutput>>{};
  int? _activeSessionId;
  bool _cancelRequested = false;

  bool get isBusy => _active.isNotEmpty;

  Future<PickedMediaFile?> pickFile() async {
    if (kIsWeb) {
      throw const SonoraException(
        'ENGINE_UNAVAILABLE',
        'File picking is only available in the Android app.',
      );
    }

    try {
      final picked = await FilePicker.pickFile(
        dialogTitle: 'Choose an audio or video file',
        type: FileType.custom,
        allowedExtensions: supportedInputExtensions,
      );
      if (picked == null) return null;

      var path = picked.path;
      path ??= await _cachePickedFile(picked);

      var size = 0;
      try {
        size = await File(path).length();
      } on FileSystemException {
        size = picked.lengthSync() ?? 0;
      }

      final extension = (picked.extension ?? '').toLowerCase().ifEmpty(
            _extensionOf(path),
          );

      return PickedMediaFile(
        name: picked.name,
        path: path,
        sizeBytes: size,
        extension: extension.ifEmpty('audio'),
      );
    } on SonoraException {
      rethrow;
    } catch (error) {
      throw SonoraException(
        'FILE_PICK_ERROR',
        'The file picker could not return that file.',
        details: error.toString(),
      );
    }
  }

  Future<ConversionOutput> convertToFile({
    required String inputPath,
    required AudioFormat format,
    required int bitrateKbps,
    String? title,
    String? artist,
    String? outputDir,
    void Function(double fraction)? onProgress,
  }) {
    final key = '$inputPath|${format.name}|$bitrateKbps';
    final existing = _active[key];
    if (existing != null) return existing;
    if (_active.isNotEmpty) {
      throw const SonoraException(
        'BUSY',
        'A conversion is already running. Wait for it to finish.',
      );
    }

    final future = _doConvert(
      inputPath: inputPath,
      format: format,
      bitrateKbps: bitrateKbps,
      title: title,
      artist: artist,
      outputDir: outputDir,
      onProgress: onProgress,
    );
    _active[key] = future;
    return future.whenComplete(() {
      _active.remove(key);
    });
  }

  Future<bool> cancel() async {
    final sessionId = _activeSessionId;
    if (sessionId == null) return false;
    _cancelRequested = true;
    await FFmpegKit.cancel(sessionId);
    return true;
  }

  Future<ConversionOutput> _doConvert({
    required String inputPath,
    required AudioFormat format,
    required int bitrateKbps,
    String? title,
    String? artist,
    String? outputDir,
    void Function(double fraction)? onProgress,
  }) async {
    _cancelRequested = false;
    final input = File(inputPath);
    if (!input.existsSync()) {
      throw const SonoraException(
        'FILE_PICK_ERROR',
        'The selected file is no longer available.',
      );
    }

    final durationMs = await _probeDurationAndAudio(inputPath);
    final directory = outputDir ?? (await getTemporaryDirectory()).path;
    final outDirectory = Directory(directory);
    if (!outDirectory.existsSync()) {
      await outDirectory.create(recursive: true);
    }

    final base = sanitizeFileName(title ?? _baseName(inputPath));
    final extension = outputExtensionFor(format);
    final outputPath = _uniqueOutputPath(outDirectory.path, base, extension);
    final args = buildFfmpegArgs(
      inputPath: inputPath,
      outputPath: outputPath,
      format: format,
      bitrateKbps: bitrateKbps,
      title: title,
      artist: artist,
    );

    final logLines = <String>[];
    final completer = Completer<FFmpegSession>();

    void report(double fraction, {String? line}) {
      final clamped = fraction.clamp(0.0, 1.0).toDouble();
      progress.value = OperationProgress(
        phase: ProgressPhase.converting,
        fraction: clamped,
        line: line,
      );
      onProgress?.call(clamped);
    }

    report(0);

    try {
      final session = await FFmpegKit.executeWithArgumentsAsync(
        args,
        (completed) {
          if (!completer.isCompleted) completer.complete(completed);
        },
        (log) {
          final message = log.getMessage();
          if (message.trim().isEmpty) return;
          logLines.add(message);
          if (logLines.length > 160) logLines.removeAt(0);
        },
        (statistics) {
          if (durationMs <= 0) return;
          final time = statistics.getTime();
          if (time <= 0) return;
          report((time / durationMs).clamp(0.0, 0.985).toDouble());
        },
      );

      _activeSessionId = session.getSessionId();
      if (_cancelRequested) {
        await FFmpegKit.cancel(_activeSessionId);
      }

      final completed = await completer.future.timeout(
        const Duration(minutes: 45),
      );
      _activeSessionId = null;

      final returnCode = await completed.getReturnCode();
      final value = returnCode?.getValue();
      final rawTail = logLines.isEmpty
          ? (await completed.getOutput() ?? '')
          : logLines.join('\n');
      final tail = _sanitizeLogs(rawTail, inputPath, outputPath);

      if (ReturnCode.isCancel(returnCode) || _cancelRequested) {
        throw const SonoraException(
          'CANCELED',
          'Conversion canceled.',
          canceled: true,
        );
      }

      if (!ReturnCode.isSuccess(returnCode)) {
        throw SonoraException(
          'FFMPEG_ERROR',
          'FFmpeg exited with code ${value ?? 'unknown'}.',
          details: tail,
        );
      }

      final output = File(outputPath);
      if (!output.existsSync() || output.lengthSync() <= 0) {
        throw SonoraException(
          'FFMPEG_ERROR',
          'FFmpeg reported success but produced no output file.',
          details: tail,
        );
      }

      final finalDuration = durationMs > 0
          ? durationMs
          : await _probeDurationMs(outputPath);

      report(1);
      progress.value = const OperationProgress(
        phase: ProgressPhase.done,
        fraction: 1,
      );

      return ConversionOutput(
        path: outputPath,
        sizeBytes: output.lengthSync(),
        durationMs: finalDuration,
      );
    } on SonoraException {
      rethrow;
    } on TimeoutException {
      throw SonoraException(
        'FFMPEG_ERROR',
        'The conversion timed out.',
        details: _sanitizeLogs(logLines.join('\n'), inputPath, outputPath),
      );
    } catch (error) {
      throw SonoraException(
        'FFMPEG_ERROR',
        'The conversion failed.',
        details: _sanitizeLogs('$error\n${logLines.join('\n')}', inputPath, outputPath),
      );
    } finally {
      _activeSessionId = null;
    }
  }

  /// Returns input duration in milliseconds. Throws NO_AUDIO when FFprobe can
  /// see streams but none of them are audio. Probe failures are tolerated so
  /// FFmpeg's own stderr can still drive the no-audio error path.
  Future<int> _probeDurationAndAudio(String inputPath) async {
    try {
      final session = await FFprobeKit.getMediaInformation(inputPath);
      final info = session.getMediaInformation();
      if (info == null) return 0;

      final streams = info.getStreams();
      if (streams.isNotEmpty) {
        final hasAudio = streams.any(
          (stream) => (stream.getType() ?? '').toLowerCase() == 'audio',
        );
        if (!hasAudio) {
          throw const SonoraException(
            'NO_AUDIO',
            'This file has no audio track.',
          );
        }
      }

      final seconds = double.tryParse(info.getDuration() ?? '') ?? 0;
      return seconds > 0 ? (seconds * 1000).round() : 0;
    } on SonoraException {
      rethrow;
    } catch (_) {
      return 0;
    }
  }

  Future<int> _probeDurationMs(String path) async {
    try {
      final session = await FFprobeKit.getMediaInformation(path);
      final info = session.getMediaInformation();
      final seconds = double.tryParse(info?.getDuration() ?? '') ?? 0;
      return seconds > 0 ? (seconds * 1000).round() : 0;
    } catch (_) {
      return 0;
    }
  }

  Future<String> _cachePickedFile(PlatformFile picked) async {
    final temp = await getTemporaryDirectory();
    final extension = (picked.extension ?? '').toLowerCase().ifEmpty('audio');
    final target = File(
      '${temp.path}/sonora_pick_${DateTime.now().microsecondsSinceEpoch}.$extension',
    );
    final sink = target.openWrite();
    try {
      await for (final chunk in picked.xFile.openRead()) {
        sink.add(chunk);
      }
    } finally {
      await sink.close();
    }
    return target.path;
  }

  String _uniqueOutputPath(String directory, String base, String extension) {
    var candidate = '$directory/$base.$extension';
    var counter = 2;
    while (File(candidate).existsSync()) {
      candidate = '$directory/$base ($counter).$extension';
      counter++;
    }
    return candidate;
  }

  String _sanitizeLogs(String raw, String inputPath, String outputPath) {
    var text = raw
        .replaceAll(inputPath, '<input>')
        .replaceAll(outputPath, '<output>')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (text.length > 4000) {
      text = text.substring(text.length - 4000);
    }
    return text;
  }

  void dispose() {
    progress.dispose();
  }
}

String _baseName(String path) => path.split('/').last;

String _extensionOf(String name) {
  final index = name.lastIndexOf('.');
  if (index <= 0 || index == name.length - 1) return '';
  return name.substring(index + 1).toLowerCase();
}

extension _IfEmpty on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}
