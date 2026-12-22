import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sonora/post_notification_service.dart';
import 'package:sonora/screens/post_overlay_permission_screen.dart';

class _FakeBridge implements PostNotificationBridge {
  _FakeBridge({required this.allowed});

  bool allowed;
  int opened = 0;
  int shown = 0;
  String? shownTitle;
  String? shownText;

  @override
  Future<bool> canDrawOverlays() async => allowed;

  @override
  Future<bool> openOverlaySettings() async {
    opened++;
    return true;
  }

  @override
  Future<void> showPostPublished({
    required String title,
    required String text,
  }) async {
    shown++;
    shownTitle = title;
    shownText = text;
  }
}

void main() {
  const channel = MethodChannel('sonora/post_notification');

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  group('postPublishedText', () {
    test('uses the plain fallback by default', () {
      expect(postPublishedText(), 'Post published to Facebook');
    });

    test('formats post number and local time when both are provided', () {
      expect(
        postPublishedText(postNumber: 129, timeLabel: '7:16 AM Manila'),
        'Auto-post #129 went live at 7:16 AM Manila',
      );
    });

    test('falls back when either argument is missing or blank', () {
      expect(postPublishedText(postNumber: 129), 'Post published to Facebook');
      expect(
        postPublishedText(postNumber: 129, timeLabel: '   '),
        'Post published to Facebook',
      );
      expect(
        postPublishedText(timeLabel: '7:16 AM Manila'),
        'Post published to Facebook',
      );
    });
  });

  group('MethodChannelPostNotificationBridge', () {
    test('forwards overlay settings and post confirmation calls', () async {
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (call.method == 'canDrawOverlays') return true;
        if (call.method == 'openOverlaySettings') return true;
        return null;
      });
      final bridge = MethodChannelPostNotificationBridge(supported: true);

      expect(await bridge.canDrawOverlays(), isTrue);
      expect(await bridge.openOverlaySettings(), isTrue);
      await bridge.showPostPublished(
        title: postPublishedTitle,
        text: postPublishedText(postNumber: 129, timeLabel: '7:16 AM Manila'),
      );

      expect(calls.map((c) => c.method), <String>[
        'canDrawOverlays',
        'openOverlaySettings',
        'showPostPublished',
      ]);
      expect(calls.last.arguments, <String, Object?>{
        'title': 'Post published to Facebook',
        'text': 'Auto-post #129 went live at 7:16 AM Manila',
      });
    });

    test('does not throw when the native channel is missing', () async {
      final bridge = MethodChannelPostNotificationBridge(supported: true);
      expect(await bridge.canDrawOverlays(), isFalse);
      expect(await bridge.openOverlaySettings(), isFalse);
      await expectLater(
        bridge.showPostPublished(
          title: postPublishedTitle,
          text: postPublishedText(),
        ),
        completes,
      );
    });
  });

  group('PostOverlayPermissionScreen', () {
    testWidgets('asks to allow drawing over other apps and opens settings',
        (tester) async {
      final bridge = _FakeBridge(allowed: false);
      await tester.pumpWidget(
        MaterialApp(home: PostOverlayPermissionScreen(bridge: bridge)),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Allow Saucerer to draw over other apps?'),
        findsOneWidget,
      );
      expect(find.text('Open settings'), findsOneWidget);

      bridge.allowed = true; // User grants permission in system settings.
      await tester.tap(find.text('Open settings'));
      await tester.pumpAndSettle();
      expect(bridge.opened, 1);
      expect(find.text('Floating post updates are allowed.'), findsOneWidget);
    });

    testWidgets('offers an example once permission is granted', (tester) async {
      final bridge = _FakeBridge(allowed: true);
      await tester.pumpWidget(
        MaterialApp(home: PostOverlayPermissionScreen(bridge: bridge)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Floating post updates are allowed.'), findsOneWidget);
      await tester.tap(find.text('Show example'));
      await tester.pumpAndSettle();
      expect(bridge.shown, 1);
      expect(bridge.shownTitle, 'Post published to Facebook');
      expect(bridge.shownText, 'Post published to Facebook');
    });
  });
}
