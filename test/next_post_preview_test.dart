import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sonora/next_post_preview.dart';
import 'package:sonora/post_notification_service.dart';
import 'package:sonora/screens/post_overlay_permission_screen.dart';
import 'package:sonora/widgets/next_post_preview_card.dart';

class _FakeBridge implements PostNotificationBridge {
  _FakeBridge({required this.allowed});

  bool allowed;
  int shown = 0;
  String? shownTitle;
  String? shownText;

  @override
  Future<bool> canDrawOverlays() async => allowed;

  @override
  Future<bool> openOverlaySettings() async => true;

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

class _FakeBackground implements NextPostBackgroundBridge {
  _FakeBackground({this.pendingFloat = false});

  bool pendingFloat;
  int scheduled = 0;
  String? markerDraftId;
  int? markerIntendedAtMs;

  @override
  Future<void> schedulePreviewCheck() async {
    scheduled++;
  }

  @override
  Future<bool> consumePendingPreviewFloat() async {
    final pending = pendingFloat;
    pendingFloat = false;
    return pending;
  }

  @override
  Future<void> savePreviewMarker({
    required String draftId,
    required int intendedAtMs,
  }) async {
    markerDraftId = draftId;
    markerIntendedAtMs = intendedAtMs;
  }
}

NextPostPreviewController _controller({
  required SharedPreferences prefs,
  required _FakeBridge bridge,
  required _FakeBackground background,
  required DateTime now,
  Future<void> Function(NextPostPreview)? onAutoPost,
  Future<void> Function(NextPostPreview)? onChange,
  Future<void> Function(NextPostPreview)? onRegenerate,
}) {
  return NextPostPreviewController(
    store: NextPostPreviewStore(prefs),
    bridge: bridge,
    background: background,
    now: () => now,
    onAutoPost: onAutoPost,
    onChange: onChange,
    onRegenerate: onRegenerate,
    startTicker: false,
  );
}

void main() {
  final intended = DateTime(2026, 12, 22, 14);
  final preview = NextPostPreview(draftId: 'draft-14', intendedAt: intended);
  final ownerPreview = NextPostPreview(
    draftId: 'owner-14',
    intendedAt: intended,
    ownerScheduled: true,
  );

  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    prefs = await SharedPreferences.getInstance();
  });

  group('preview text and timing', () {
    test('formats the exact alert and posting status with zero padding', () {
      expect(
        nextPostAlertText(preview),
        'Next post at 14:00 Manila - tap to change.',
      );
      expect(
        nextPostAlertText(
          NextPostPreview(draftId: 'd', intendedAt: DateTime(2026, 1, 1, 0, 5)),
        ),
        'Next post at 00:05 Manila - tap to change.',
      );
      expect(postingStatusText(preview), 'Posting at 14:00 Manila');
    });

    test('alerts at :01 after the hourly auto-post, once per draft', () {
      expect(alertAt(preview), DateTime(2026, 12, 22, 13, 1));
      expect(
        shouldAlertOnQueueLoad(DateTime(2026, 12, 22, 13, 1), preview, null),
        isTrue,
      );
      expect(
        shouldAlertOnQueueLoad(DateTime(2026, 12, 22, 13, 0, 59), preview, null),
        isFalse,
      );
      expect(
        shouldAlertOnQueueLoad(
          DateTime(2026, 12, 22, 13, 1),
          preview,
          'draft-14',
        ),
        isFalse,
      );
      expect(
        shouldAlertOnQueueLoad(intended, preview, null),
        isFalse,
      );
    });

    test('posting status shows only in the final 2 minutes', () {
      expect(
        shouldShowPostingStatus(DateTime(2026, 12, 22, 13, 58), preview),
        isTrue,
      );
      expect(
        shouldShowPostingStatus(DateTime(2026, 12, 22, 13, 59), preview),
        isTrue,
      );
      expect(
        shouldShowPostingStatus(DateTime(2026, 12, 22, 13, 57), preview),
        isFalse,
      );
      expect(shouldShowPostingStatus(intended, preview), isFalse);
    });
  });

  group('NextPostPreviewStore', () {
    test('roundtrips the preview and stores no tokens', () async {
      final prefs = await SharedPreferences.getInstance();
      final store = NextPostPreviewStore(prefs);
      expect(await store.load(), isNull);

      await store.save(ownerPreview);
      await store.markAlerted(ownerPreview.draftId);

      expect(await store.load(), ownerPreview);
      expect(store.alertedDraftId, 'owner-14');
      expect(store.touched, isFalse);
      expect(
        prefs.getKeys().toSet(),
        <String>{
          'sonora_next_post_draft_id',
          'sonora_next_post_intended_at_ms',
          'sonora_next_post_owner_scheduled',
          'sonora_next_post_alerted_draft_id',
        },
      );

      await store.clear();
      expect(await store.load(), isNull);
      expect(prefs.getKeys(), isEmpty);
    });
  });

  group('float alert on queue load', () {
    test('shows the exact alert text once at :01 and schedules the check',
        () async {
      final bridge = _FakeBridge(allowed: true);
      final background = _FakeBackground();
      final controller = _controller(
        prefs: prefs,
        bridge: bridge,
        background: background,
        now: DateTime(2026, 12, 22, 13, 1),
      );
      addTearDown(controller.dispose);
      await controller.load();
      await controller.setPreview(preview);
      await controller.onQueueLoad();

      expect(bridge.shown, 1);
      expect(bridge.shownTitle, nextPostPreviewTitle);
      expect(
        bridge.shownText,
        'Next post at 14:00 Manila - tap to change.',
      );
      expect(controller.alertVisible, isTrue);
      expect(background.scheduled, 1);
      expect(background.markerDraftId, 'draft-14');
      expect(background.markerIntendedAtMs, intended.millisecondsSinceEpoch);

      await controller.dismissAlert();
      await controller.onQueueLoad();
      expect(bridge.shown, 1);
      expect(controller.alertVisible, isFalse);
    });

    test('does not alert before :01 or without overlay permission', () async {
      final bridge = _FakeBridge(allowed: false);
      final background = _FakeBackground();
      final controller = _controller(
        prefs: prefs,
        bridge: bridge,
        background: background,
        now: DateTime(2026, 12, 22, 13, 0, 30),
      );
      addTearDown(controller.dispose);
      await controller.load();
      await controller.setPreview(preview);
      expect(bridge.shown, 0);
    });

    test('shows a pending background preview float on next app open', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'sonora_next_post_draft_id': 'draft-14',
        'sonora_next_post_intended_at_ms': intended.millisecondsSinceEpoch,
      });
      prefs = await SharedPreferences.getInstance();
      final bridge = _FakeBridge(allowed: true);
      final background = _FakeBackground(pendingFloat: true);
      final controller = _controller(
        prefs: prefs,
        bridge: bridge,
        background: background,
        now: DateTime(2026, 12, 22, 13, 20),
      );
      addTearDown(controller.dispose);
      await controller.load();

      expect(bridge.shown, 1);
      expect(
        bridge.shownText,
        'Next post at 14:00 Manila - tap to change.',
      );
      expect(controller.alertVisible, isTrue);
      expect(controller.preview, preview);
      expect(background.pendingFloat, isFalse);
    });

    testWidgets('float and Schedule card show the same info on queue load',
        (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'sonora_next_post_draft_id': 'draft-14',
        'sonora_next_post_intended_at_ms': intended.millisecondsSinceEpoch,
      });
      prefs = await SharedPreferences.getInstance();
      final bridge = _FakeBridge(allowed: true);
      final controller = _controller(
        prefs: prefs,
        bridge: bridge,
        background: _FakeBackground(),
        now: DateTime(2026, 12, 22, 13, 1),
      );
      addTearDown(controller.dispose);
      await controller.load();

      await tester.pumpWidget(
        MaterialApp(home: PostOverlayPermissionScreen(
          bridge: bridge,
          controller: controller,
        )),
      );
      await tester.pumpAndSettle();

      expect(bridge.shownText, nextPostAlertText(preview));
      expect(find.text(nextPostAlertText(preview)), findsOneWidget);
      expect(find.text('Dismiss'), findsOneWidget);
    });
  });

  group('timeout guard and no-wait posting fallback', () {
    test('posts automatically at the hour and never twice', () async {
      final posted = <String>[];
      var now = DateTime(2026, 12, 22, 13, 59);
      final bridge = _FakeBridge(allowed: true);
      final clockController = NextPostPreviewController(
        store: NextPostPreviewStore(prefs),
        bridge: bridge,
        background: _FakeBackground(),
        now: () => now,
        onAutoPost: (p) async {
          posted.add(p.draftId);
        },
        startTicker: false,
      );
      addTearDown(clockController.dispose);
      await clockController.load();
      await clockController.setPreview(preview);
      await clockController.tick();
      expect(posted, isEmpty);

      // Move past the hour without any owner interaction.
      now = intended;
      await clockController.tick();
      await clockController.tick();
      expect(posted, <String>['draft-14']);
      expect(clockController.preview, isNull);
    });

    test('dismissed alert and never-alerted preview both still post at the hour',
        () async {
      final posted = <String>[];
      var now = DateTime(2026, 12, 22, 13, 1);
      final bridge = _FakeBridge(allowed: true);
      final dismissed = NextPostPreviewController(
        store: NextPostPreviewStore(prefs),
        bridge: bridge,
        background: _FakeBackground(),
        now: () => now,
        onAutoPost: (p) async {
          posted.add('dismissed:${p.draftId}');
        },
        startTicker: false,
      );
      addTearDown(dismissed.dispose);
      await dismissed.load();
      await dismissed.setPreview(preview);
      await dismissed.dismissAlert();
      await dismissed.onQueueLoad();
      expect(bridge.shown, 1);

      // The hour arrives after Dismiss: posting still goes ahead.
      now = intended;
      await dismissed.onQueueLoad();

      final neverAlerted = _controller(
        prefs: prefs,
        bridge: _FakeBridge(allowed: false),
        background: _FakeBackground(),
        now: intended.add(const Duration(minutes: 2)),
        onAutoPost: (p) async {
          posted.add('fallback:${p.draftId}');
        },
      );
      addTearDown(neverAlerted.dispose);
      await neverAlerted.load();
      await neverAlerted.setPreview(preview);
      await neverAlerted.onQueueLoad();

      expect(posted, <String>[
        'dismissed:draft-14',
        'fallback:draft-14',
      ]);
    });
  });

  group('NextPostPreviewCard', () {
    testWidgets('shows Change / Regenerate / Keep and firing callbacks',
        (tester) async {
      final changed = <String>[];
      final regenerated = <String>[];
      final kept = <String>[];
      final dismissed = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NextPostPreviewCard(
              preview: preview,
              now: DateTime(2026, 12, 22, 13, 1),
              showAlert: true,
              onChange: () => changed.add('change'),
              onRegenerate: () => regenerated.add('regenerate'),
              onKeep: () => kept.add('keep'),
              onDismiss: () => dismissed.add('dismiss'),
            ),
          ),
        ),
      );

      expect(find.text(nextPostAlertText(preview)), findsOneWidget);
      expect(find.text('Posting at 14:00 Manila'), findsNothing);
      await tester.tap(find.text('Change'));
      await tester.tap(find.text('Regenerate'));
      await tester.tap(find.text('Keep'));
      await tester.tap(find.text('Dismiss'));
      await tester.pump();

      expect(changed, <String>['change']);
      expect(regenerated, <String>['regenerate']);
      expect(kept, <String>['keep']);
      expect(dismissed, <String>['dismiss']);
    });

    testWidgets('owner-scheduled Regenerate confirms with Keep / Regenerate / Cancel',
        (tester) async {
      final regenerated = <String>[];
      final kept = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NextPostPreviewCard(
              preview: ownerPreview,
              now: DateTime(2026, 12, 22, 13, 1),
              onRegenerate: () => regenerated.add('regenerate'),
              onKeep: () => kept.add('keep'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Regenerate'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'This will replace your scheduled draft with a new random gallery. Proceed?',
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Keep'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Cancel'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Regenerate'),
        ),
        findsOneWidget,
      );

      // Cancel does nothing.
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Cancel'),
        ),
      );
      await tester.pumpAndSettle();
      expect(regenerated, isEmpty);
      expect(kept, isEmpty);

      // Keep keeps the scheduled draft.
      await tester.tap(find.text('Regenerate'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Keep'),
        ),
      );
      await tester.pumpAndSettle();
      expect(kept, <String>['keep']);
      expect(regenerated, isEmpty);

      // Regenerate replaces it.
      await tester.tap(find.text('Regenerate'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Regenerate'),
        ),
      );
      await tester.pumpAndSettle();
      expect(regenerated, <String>['regenerate']);
    });

    testWidgets('shows Posting at HH:MM Manila only in final 2 minutes',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NextPostPreviewCard(
              preview: preview,
              now: DateTime(2026, 12, 22, 13, 58),
            ),
          ),
        ),
      );
      expect(find.text('Posting at 14:00 Manila'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NextPostPreviewCard(
              preview: preview,
              now: DateTime(2026, 12, 22, 13, 50),
            ),
          ),
        ),
      );
      expect(find.text('Posting at 14:00 Manila'), findsNothing);
    });
  });
}
