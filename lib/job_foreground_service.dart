import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

/// Dart side of the native `SonoraJobService`.
///
/// Everything is best-effort: missing plugins, web and denied notification
/// permissions must never block a download or conversion.
abstract class JobNotificationBridge {
  Future<void> start({
    required String title,
    required String text,
    int progressPercent = -1,
  });

  Future<void> update({
    required String title,
    required String text,
    int progressPercent = -1,
  });

  Future<void> stop();
}

class MethodChannelJobNotificationBridge implements JobNotificationBridge {
  MethodChannelJobNotificationBridge({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('sonora/jobs');

  final MethodChannel _channel;
  bool _permissionRequested = false;
  Future<void> _tail = Future<void>.value();

  bool get _supported => !kIsWeb && Platform.isAndroid;

  /// Keeps start/update/stop in call order even when the first notification
  /// permission request is still in flight.
  Future<void> _serialize(Future<void> Function() action) {
    final next = _tail.then((_) => action());
    _tail = next.catchError((Object _) {});
    return next;
  }

  Future<void> _requestNotificationPermission() async {
    if (_permissionRequested) return;
    _permissionRequested = true;
    try {
      await Permission.notification.request();
    } catch (_) {
      // Denied or unavailable: jobs continue with a possibly hidden notification.
    }
  }

  Future<void> _invoke(String method, Map<String, Object?> arguments) async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<void>(method, arguments);
    } on MissingPluginException {
      // Unit tests and non-Android shells have no native service.
    } catch (_) {
      // Notification failures are diagnostic only.
    }
  }

  @override
  Future<void> start({
    required String title,
    required String text,
    int progressPercent = -1,
  }) {
    return _serialize(() async {
      await _requestNotificationPermission();
      await _invoke('startJobService', <String, Object?>{
        'title': title,
        'text': text,
        'progressPercent': progressPercent,
      });
    });
  }

  @override
  Future<void> update({
    required String title,
    required String text,
    int progressPercent = -1,
  }) {
    return _serialize(
      () => _invoke('updateJobNotification', <String, Object?>{
        'title': title,
        'text': text,
        'progressPercent': progressPercent,
      }),
    );
  }

  @override
  Future<void> stop() {
    return _serialize(
      () => _invoke('stopJobService', const <String, Object?>{}),
    );
  }
}
