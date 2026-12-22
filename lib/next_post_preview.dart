import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'post_notification_service.dart';

/// Title of the floating next-post preview message.
const String nextPostPreviewTitle = 'Next post preview';

const String _kDraftId = 'sonora_next_post_draft_id';
const String _kIntendedAtMs = 'sonora_next_post_intended_at_ms';
const String _kOwnerScheduled = 'sonora_next_post_owner_scheduled';
const String _kAlertedDraftId = 'sonora_next_post_alerted_draft_id';
const String _kTouched = 'sonora_next_post_touched';

/// The next queued post the owner may change before its hour.
class NextPostPreview {
  const NextPostPreview({
    required this.draftId,
    required this.intendedAt,
    this.ownerScheduled = false,
  });

  final String draftId;
  final DateTime intendedAt;
  final bool ownerScheduled;

  @override
  bool operator ==(Object other) =>
      other is NextPostPreview &&
      other.draftId == draftId &&
      other.intendedAt == intendedAt &&
      other.ownerScheduled == ownerScheduled;

  @override
  int get hashCode => Object.hash(draftId, intendedAt, ownerScheduled);
}

String _hhmm(DateTime time) =>
    '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';

/// Exact floating/card alert text, e.g. "Next post at 14:00 Manila - tap to change."
String nextPostAlertText(NextPostPreview preview) =>
    'Next post at ${_hhmm(preview.intendedAt)} Manila - tap to change.';

/// Shown during the final 2 minutes before the hour.
String postingStatusText(NextPostPreview preview) =>
    'Posting at ${_hhmm(preview.intendedAt)} Manila';

/// :01 after the previous hourly post (assuming an on-the-hour intended time).
DateTime alertAt(NextPostPreview preview) =>
    preview.intendedAt.subtract(const Duration(minutes: 59));

bool shouldAlertOnQueueLoad(
  DateTime now,
  NextPostPreview preview,
  String? alertedDraftId,
) =>
    !now.isBefore(alertAt(preview)) &&
    now.isBefore(preview.intendedAt) &&
    alertedDraftId != preview.draftId;

bool shouldShowPostingStatus(DateTime now, NextPostPreview preview) {
  final remaining = preview.intendedAt.difference(now);
  return remaining.inSeconds > 0 &&
      remaining <= const Duration(minutes: 2);
}

/// Posting never waits on the preview: once the hour passes, post unless the
/// owner explicitly took over posting for this draft.
bool shouldAutoPost(DateTime now, NextPostPreview preview, bool touched) =>
    !now.isBefore(preview.intendedAt) && !touched;

/// Persists only the draft id, intended time and local UI flags — no tokens.
class NextPostPreviewStore {
  NextPostPreviewStore(this._prefs);

  final SharedPreferences _prefs;

  Future<NextPostPreview?> load() async {
    final draftId = _prefs.getString(_kDraftId);
    final intendedAtMs = _prefs.getInt(_kIntendedAtMs);
    if (draftId == null || draftId.isEmpty || intendedAtMs == null) {
      return null;
    }
    return NextPostPreview(
      draftId: draftId,
      intendedAt: DateTime.fromMillisecondsSinceEpoch(intendedAtMs),
      ownerScheduled: _prefs.getBool(_kOwnerScheduled) ?? false,
    );
  }

  Future<void> save(NextPostPreview preview) async {
    await _prefs.setString(_kDraftId, preview.draftId);
    await _prefs.setInt(
      _kIntendedAtMs,
      preview.intendedAt.millisecondsSinceEpoch,
    );
    await _prefs.setBool(_kOwnerScheduled, preview.ownerScheduled);
  }

  Future<void> clear() async {
    await _prefs.remove(_kDraftId);
    await _prefs.remove(_kIntendedAtMs);
    await _prefs.remove(_kOwnerScheduled);
    await _prefs.remove(_kAlertedDraftId);
    await _prefs.remove(_kTouched);
  }

  String? get alertedDraftId => _prefs.getString(_kAlertedDraftId);

  Future<void> markAlerted(String draftId) =>
      _prefs.setString(_kAlertedDraftId, draftId);

  bool get touched => _prefs.getBool(_kTouched) ?? false;

  Future<void> markTouched() => _prefs.setBool(_kTouched, true);
}

/// Small bridge to the native 6-hour preview check and pending-float flag.
abstract class NextPostBackgroundBridge {
  Future<void> schedulePreviewCheck();

  Future<bool> consumePendingPreviewFloat();

  Future<void> savePreviewMarker({
    required String draftId,
    required int intendedAtMs,
  });
}

class MethodChannelNextPostBackgroundBridge implements NextPostBackgroundBridge {
  MethodChannelNextPostBackgroundBridge({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('sonora/post_notification');

  final MethodChannel _channel;

  @override
  Future<void> schedulePreviewCheck() async {
    try {
      await _channel.invokeMethod<void>('schedulePreviewCheck');
    } on MissingPluginException {
      // Unit tests and non-Android shells have no native worker.
    } catch (_) {
      // Best-effort background check.
    }
  }

  @override
  Future<bool> consumePendingPreviewFloat() async {
    try {
      return await _channel.invokeMethod<bool>('consumePendingPreviewFloat') ??
          false;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> savePreviewMarker({
    required String draftId,
    required int intendedAtMs,
  }) async {
    try {
      await _channel.invokeMethod<void>('savePreviewMarker', <String, Object?>{
        'draftId': draftId,
        'intendedAtMs': intendedAtMs,
      });
    } on MissingPluginException {
      // Best-effort marker for the native worker.
    } catch (_) {
      // Best-effort marker for the native worker.
    }
  }
}

/// Coordinates the preview float, the Schedule card, and the auto-post timeout.
class NextPostPreviewController extends ChangeNotifier {
  NextPostPreviewController({
    required this.store,
    required this.bridge,
    required this.background,
    DateTime Function()? now,
    this.onAutoPost,
    this.onChange,
    this.onRegenerate,
    this.startTicker = true,
  }) : _now = now ?? DateTime.now;

  final NextPostPreviewStore store;
  final PostNotificationBridge bridge;
  final NextPostBackgroundBridge background;
  final DateTime Function() _now;
  final Future<void> Function(NextPostPreview)? onAutoPost;
  final Future<void> Function(NextPostPreview)? onChange;
  final Future<void> Function(NextPostPreview)? onRegenerate;
  final bool startTicker;

  NextPostPreview? preview;
  bool alertVisible = false;
  String? _alertedDraftId;
  bool _touched = false;
  String? _autoPostedDraftId;
  Timer? _ticker;

  Future<void> load() async {
    preview = await store.load();
    _alertedDraftId = store.alertedDraftId;
    _touched = store.touched;
    if (preview != null) {
      await background.savePreviewMarker(
        draftId: preview!.draftId,
        intendedAtMs: preview!.intendedAt.millisecondsSinceEpoch,
      );
    }
    await background.schedulePreviewCheck();
    if (await background.consumePendingPreviewFloat() &&
        await bridge.canDrawOverlays()) {
      await _showFloat();
    }
    _startTickerIfNeeded();
    notifyListeners();
  }

  /// Called when the queue / preview is loaded (including screen refresh).
  Future<void> onQueueLoad() async {
    final current = preview;
    if (current == null) return;
    if (shouldAlertOnQueueLoad(_now(), current, _alertedDraftId) &&
        await bridge.canDrawOverlays()) {
      await _showFloat();
    }
    await tick();
  }

  /// Replaces the current preview (e.g. owner changed or regenerated it).
  Future<void> setPreview(NextPostPreview next) async {
    if (preview?.draftId != next.draftId) {
      _alertedDraftId = null;
      _touched = false;
      _autoPostedDraftId = null;
      alertVisible = false;
    }
    await store.save(next);
    await background.savePreviewMarker(
      draftId: next.draftId,
      intendedAtMs: next.intendedAt.millisecondsSinceEpoch,
    );
    preview = next;
    notifyListeners();
    await onQueueLoad();
  }

  Future<void> _showFloat() async {
    final current = preview;
    if (current == null) return;
    await bridge.showPostPublished(
      title: nextPostPreviewTitle,
      text: nextPostAlertText(current),
    );
    await store.markAlerted(current.draftId);
    _alertedDraftId = current.draftId;
    alertVisible = true;
    notifyListeners();
  }

  /// Dismissing the message never stops the post at the hour.
  Future<void> dismissAlert() async {
    final current = preview;
    if (current != null) {
      await store.markAlerted(current.draftId);
      _alertedDraftId = current.draftId;
    }
    alertVisible = false;
    notifyListeners();
  }

  /// Keep the scheduled draft; the post still goes out at its hour.
  Future<void> keep() => dismissAlert();

  /// Explicitly marks that the owner took over posting for this draft.
  Future<void> markTouched() async {
    await store.markTouched();
    _touched = true;
    alertVisible = false;
    notifyListeners();
  }

  /// Timeout guard: fires onAutoPost once the hour passes, whether or not the
  /// owner ever saw or dismissed the preview.
  Future<void> tick() async {
    final current = preview;
    if (current == null || _autoPostedDraftId == current.draftId) return;
    if (!shouldAutoPost(_now(), current, _touched)) return;

    _autoPostedDraftId = current.draftId;
    await onAutoPost?.call(current);
    await store.clear();
    preview = null;
    alertVisible = false;
    _alertedDraftId = null;
    _touched = false;
    notifyListeners();
  }

  void _startTickerIfNeeded() {
    if (!startTicker || _ticker != null) return;
    _ticker = Timer.periodic(const Duration(seconds: 30), (_) {
      unawaited(tick());
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _ticker = null;
    super.dispose();
  }
}
