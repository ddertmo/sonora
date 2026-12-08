import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

/// Unified, persisted log of download and conversion attempts.
///
/// Active operations are deduplicated by action + source + target format +
/// bitrate. Completed or failed attempts never block a retry; a retry creates a
/// new record linked to the previous attempt via [TaskRecord.parentId].
class HistoryStore extends ChangeNotifier {
  HistoryStore(this._prefs);

  static const String storageKey = 'sonora_history_v1';
  static const int _maxEntries = 250;
  static const Duration _failedDedupeWindow = Duration(seconds: 20);

  final SharedPreferences _prefs;
  final List<TaskRecord> _tasks = <TaskRecord>[];
  int _sequence = 0;

  List<TaskRecord> get tasks => List<TaskRecord>.unmodifiable(_tasks);

  List<TaskRecord> get activeTasks =>
      _tasks.where((task) => task.isActive).toList(growable: false);

  List<TaskRecord> get completedTasks => _tasks
      .where((task) => task.status == TaskStatus.completed)
      .toList(growable: false);

  List<TaskRecord> get downloads => _tasks
      .where((task) => task.action == TaskAction.download)
      .toList(growable: false);

  List<TaskRecord> get conversions => _tasks
      .where((task) => task.action == TaskAction.convert)
      .toList(growable: false);

  int get completedDownloadCount => _tasks
      .where((task) =>
          task.action == TaskAction.download && task.status == TaskStatus.completed)
      .length;

  int get completedConversionCount => _tasks
      .where((task) =>
          task.action == TaskAction.convert && task.status == TaskStatus.completed)
      .length;

  Future<void> load() async {
    final raw = _prefs.getString(storageKey);
    _tasks.clear();
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map) {
              _tasks.add(
                TaskRecord.fromJson(Map<String, dynamic>.from(item)),
              );
            }
          }
        }
      } catch (_) {
        // Corrupt history should never stop the app from starting.
        _tasks.clear();
      }
    }

    var changed = false;
    final now = DateTime.now();
    for (var index = 0; index < _tasks.length; index++) {
      final task = _tasks[index];
      if (task.isActive) {
        _tasks[index] = task.copyWith(
          status: TaskStatus.failed,
          errorCode: 'INTERRUPTED',
          errorMessage: 'The app closed before this task finished.',
          updatedAt: now,
        );
        changed = true;
      }
    }

    _sort();
    notifyListeners();
    if (changed) {
      unawaited(_persist());
    }
  }

  TaskRecord? findActive({
    required TaskAction action,
    required String source,
    required AudioFormat format,
    required int bitrate,
  }) {
    final key = '${action.name}|$source|${format.name}|$bitrate';
    for (final task in _tasks) {
      if (task.isActive && task.dedupeKey == key) return task;
    }
    return null;
  }

  TaskRecord addTask({
    required TaskAction action,
    required String source,
    required String title,
    required AudioFormat format,
    required int bitrate,
    String? inputLabel,
    String? artist,
    String? thumbnail,
    int durationMs = 0,
    int attempt = 1,
    String? parentId,
  }) {
    final existing = findActive(
      action: action,
      source: source,
      format: format,
      bitrate: bitrate,
    );
    if (existing != null) return existing;

    final key = '${action.name}|$source|${format.name}|$bitrate';

    // A double-tap that fails immediately must not create a second row. Only
    // an explicit retry (attempt > 1) is allowed to append a new attempt.
    if (attempt <= 1) {
      final recentFailure = _findRecentFailure(key);
      if (recentFailure != null) {
        final index = _tasks.indexWhere((task) => task.id == recentFailure.id);
        if (index >= 0) {
          final revived = recentFailure.copyWith(
            status: TaskStatus.queued,
            progress: 0,
            title: title,
            artist: artist,
            thumbnail: thumbnail,
            durationMs: durationMs,
            errorCode: '',
            errorMessage: '',
            diagnostics: '',
            updatedAt: DateTime.now(),
          );
          _tasks[index] = revived;
          notifyListeners();
          unawaited(_persist());
          return revived;
        }
      }
    }

    TaskRecord? previous;
    for (final task in _tasks) {
      if (!task.isActive && task.dedupeKey == key) {
        previous = task;
        break;
      }
    }
    final resolvedAttempt =
        attempt > 1 ? attempt : (previous?.attempt ?? 0) + 1;
    final resolvedParentId = parentId ?? previous?.id;

    final now = DateTime.now();
    final task = TaskRecord(
      id: _newId(),
      action: action,
      source: source,
      inputLabel: inputLabel,
      title: title,
      artist: artist,
      format: format,
      bitrate: bitrate,
      status: TaskStatus.queued,
      createdAt: now,
      updatedAt: now,
      thumbnail: thumbnail,
      durationMs: durationMs,
      attempt: resolvedAttempt,
      parentId: resolvedParentId,
    );
    _tasks.insert(0, task);
    _trim();
    notifyListeners();
    unawaited(_persist());
    return task;
  }

  TaskRecord retryTask(TaskRecord previous) {
    return addTask(
      action: previous.action,
      source: previous.source,
      title: previous.title,
      format: previous.format,
      bitrate: previous.bitrate,
      inputLabel: previous.inputLabel,
      artist: previous.artist,
      thumbnail: previous.thumbnail,
      durationMs: previous.durationMs,
      attempt: previous.attempt + 1,
      parentId: previous.parentId ?? previous.id,
    );
  }

  void updateTask(
    String id, {
    TaskStatus? status,
    double? progress,
    String? outputPath,
    int? sizeBytes,
    int? durationMs,
    String? title,
    String? artist,
    String? errorCode,
    String? errorMessage,
    String? diagnostics,
    String? contentUri,
  }) {
    final index = _tasks.indexWhere((task) => task.id == id);
    if (index < 0) return;
    _tasks[index] = _tasks[index].copyWith(
      status: status,
      progress: progress,
      outputPath: outputPath,
      sizeBytes: sizeBytes,
      durationMs: durationMs,
      title: title,
      artist: artist,
      errorCode: errorCode,
      errorMessage: errorMessage,
      diagnostics: diagnostics,
      contentUri: contentUri,
      updatedAt: DateTime.now(),
    );
    notifyListeners();
    unawaited(_persist());
  }

  void completeTask(
    String id, {
    required String outputPath,
    required int sizeBytes,
    required int durationMs,
    String? title,
    String? artist,
    String? contentUri,
  }) {
    updateTask(
      id,
      status: TaskStatus.completed,
      progress: 1,
      outputPath: outputPath,
      sizeBytes: sizeBytes,
      durationMs: durationMs,
      title: title,
      artist: artist,
      contentUri: contentUri,
    );
  }

  void failTask(
    String id, {
    required String code,
    required String message,
    String? diagnostics,
  }) {
    updateTask(
      id,
      status: TaskStatus.failed,
      errorCode: code,
      errorMessage: message,
      diagnostics: diagnostics,
    );
  }

  void cancelTask(String id) {
    updateTask(
      id,
      status: TaskStatus.canceled,
      errorCode: 'CANCELED',
      errorMessage: 'Canceled by the user.',
    );
  }

  /// Removes a history record entirely (used to clear past conversions/downloads).
  void removeTask(String id) {
    _tasks.removeWhere((task) => task.id == id);
    notifyListeners();
    unawaited(_persist());
  }

  void setProgress(String id, double fraction) {
    final index = _tasks.indexWhere((task) => task.id == id);
    if (index < 0) return;
    if (!_tasks[index].isActive) return;
    _tasks[index] = _tasks[index].copyWith(
      status: TaskStatus.running,
      progress: fraction.clamp(0, 1).toDouble(),
      updatedAt: DateTime.now(),
    );
    notifyListeners();
  }

  TaskRecord? _findRecentFailure(String key) {
    final now = DateTime.now();
    for (final task in _tasks) {
      if (task.dedupeKey != key) continue;
      if (task.status != TaskStatus.failed) continue;
      if (now.difference(task.updatedAt) > _failedDedupeWindow) continue;
      return task;
    }
    return null;
  }

  String _newId() {
    _sequence++;
    return '${DateTime.now().microsecondsSinceEpoch}_$_sequence';
  }

  void _trim() {
    if (_tasks.length <= _maxEntries) return;
    final active = _tasks.where((task) => task.isActive).toList();
    final inactive = _tasks.where((task) => !task.isActive).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final keepInactive = _maxEntries - active.length;
    final kept = <TaskRecord>[
      ...active,
      ...inactive.take(keepInactive < 0 ? 0 : keepInactive),
    ];
    _tasks
      ..clear()
      ..addAll(kept);
    _sort();
  }

  void _sort() {
    _tasks.sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  Future<void> _persist() async {
    await _prefs.setString(
      storageKey,
      jsonEncode(_tasks.map((task) => task.toJson()).toList()),
    );
  }
}
