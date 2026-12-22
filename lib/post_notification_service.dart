import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

/// Plain confirmation shown when a post goes live.
const String postPublishedTitle = 'Post published to Facebook';

/// Builds the floating confirmation text. The caller supplies the post number
/// and local time label when available; otherwise a plain confirmation is used.
String postPublishedText({int? postNumber, String? timeLabel}) {
  final time = timeLabel?.trim() ?? '';
  if (postNumber != null && time.isNotEmpty) {
    return 'Auto-post #$postNumber went live at $time';
  }
  return postPublishedTitle;
}

/// Best-effort bridge to the native floating post confirmation.
abstract class PostNotificationBridge {
  Future<bool> canDrawOverlays();

  Future<bool> openOverlaySettings();

  Future<void> showPostPublished({
    required String title,
    required String text,
  });
}

class MethodChannelPostNotificationBridge implements PostNotificationBridge {
  MethodChannelPostNotificationBridge({
    MethodChannel? channel,
    bool? supported,
  })  : _channel = channel ?? const MethodChannel('sonora/post_notification'),
        _supportedOverride = supported;

  final MethodChannel _channel;
  final bool? _supportedOverride;
  bool _permissionRequested = false;

  bool get _supported => _supportedOverride ?? (!kIsWeb && Platform.isAndroid);

  Future<bool> _invokeBool(String method) async {
    if (!_supported) return false;
    try {
      return await _channel.invokeMethod<bool>(method) ?? false;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<void> _requestNotificationPermission() async {
    if (_permissionRequested) return;
    _permissionRequested = true;
    try {
      await Permission.notification.request();
    } catch (_) {
      // Denied or unavailable: best-effort only.
    }
  }

  @override
  Future<bool> canDrawOverlays() => _invokeBool('canDrawOverlays');

  @override
  Future<bool> openOverlaySettings() => _invokeBool('openOverlaySettings');

  @override
  Future<void> showPostPublished({
    required String title,
    required String text,
  }) async {
    if (!_supported) return;
    await _requestNotificationPermission();
    try {
      await _channel.invokeMethod<void>('showPostPublished', <String, Object?>{
        'title': title,
        'text': text,
      });
    } on MissingPluginException {
      // Unit tests and non-Android shells have no native service.
    } catch (_) {
      // Notification failures are diagnostic only.
    }
  }
}
