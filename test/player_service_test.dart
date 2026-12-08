import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sonora/player_service.dart';
import 'package:sonora/widgets/seek_bar.dart';

void main() {
  group('Player controls', () {
    test('repeat cycles off -> all -> one -> off', () {
      expect(nextRepeatMode(LoopMode.off), LoopMode.all);
      expect(nextRepeatMode(LoopMode.all), LoopMode.one);
      expect(nextRepeatMode(LoopMode.one), LoopMode.off);
    });

    test('shuffle toggles its boolean state', () {
      expect(toggledShuffle(false), isTrue);
      expect(toggledShuffle(true), isFalse);
    });
  });

  testWidgets('shared seek bar renders fallback duration', (tester) async {
    final player = PlayerService();
    addTearDown(player.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SeekBar(player: player, fallbackDurationMs: 65000),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(Slider), findsOneWidget);
    expect(find.text('0:00'), findsOneWidget);
    expect(find.text('1:05'), findsOneWidget);
  });
}
