import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'error_mapper.dart';
import 'models.dart';

class DiagnosticsStore extends ChangeNotifier {
  DiagnosticsStore(this._prefs);

  static const String storageKey = 'sonora_diagnostics_v1';
  static const int maxEntries = 60;

  final SharedPreferences _prefs;
  final List<DiagnosticEntry> _entries = <DiagnosticEntry>[];

  List<DiagnosticEntry> get entries =>
      List<DiagnosticEntry>.unmodifiable(_entries);

  bool get isEmpty => _entries.isEmpty;

  Future<void> load() async {
    final raw = _prefs.getString(storageKey);
    _entries.clear();
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map) {
              _entries.add(
                DiagnosticEntry.fromJson(Map<String, dynamic>.from(item)),
              );
            }
          }
        }
      } catch (_) {
        _entries.clear();
      }
    }
    notifyListeners();
  }

  void add({
    required String channel,
    required String method,
    required String message,
    String? code,
    String? details,
  }) {
    final entry = DiagnosticEntry(
      timestamp: DateTime.now(),
      channel: channel,
      method: method,
      code: code,
      message: sanitizeDiagnosticText(message),
      details: details == null ? null : sanitizeDiagnosticText(details),
    );
    _entries.insert(0, entry);
    if (_entries.length > maxEntries) {
      _entries.removeRange(maxEntries, _entries.length);
    }
    notifyListeners();
    unawaited(_persist());
  }

  void clear() {
    _entries.clear();
    notifyListeners();
    unawaited(_persist());
  }

  String asText() {
    if (_entries.isEmpty) return 'No diagnostics recorded.';
    return _entries.map((entry) {
      final code = entry.code == null ? '' : ' [${entry.code}]';
      final details = entry.details == null ? '' : '\n${entry.details}';
      return '${entry.displayTime} ${entry.channel}/${entry.method}$code\n'
          '${entry.message}$details';
    }).join('\n\n');
  }

  Future<void> _persist() async {
    await _prefs.setString(
      storageKey,
      jsonEncode(_entries.map((entry) => entry.toJson()).toList()),
    );
  }
}
