import 'dart:async';

import 'package:flutter_lyric/flutter_lyric.dart';
import 'package:flutter_test/flutter_test.dart';

/// Minimal [LyricProgressSource] driven by the test, mirroring how the
/// player screen's just_audio adapter reports position + change events.
class _FakeLyricSource implements LyricProgressSource {
  _FakeLyricSource(this._position);

  Duration _position;
  final StreamController<void> _changes =
      StreamController<void>.broadcast();

  @override
  Duration get position => _position;

  @override
  bool get isAdvancing => true;

  @override
  Stream<void> get changes => _changes.stream;

  Future<void> moveTo(Duration position) async {
    _position = position;
    _changes.add(null);
    // Let the controller's stream listener run its sample.
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
  }

  Future<void> dispose() => _changes.close();
}

void main() {
  group('synced lyric transitions through a progress source', () {
    test('a line becomes active exactly at its timestamp, never early/late', () async {
      final source = _FakeLyricSource(Duration.zero);
      final controller = LyricController(progressSource: source)
        ..load(
          '[00:01.00]one\n'
          '[00:02.50]two\n'
          '[00:05.00]three\n',
        );
      addTearDown(() async {
        controller.dispose();
        await source.dispose();
      });

      Future<int?> activeAt(Duration position) async {
        await source.moveTo(position);
        return controller.activeLineIndex;
      }

      // Before the first line: nothing active yet.
      expect(await activeAt(const Duration(milliseconds: 999)), isNull);
      // Exactly on each timestamp the new line takes over.
      expect(await activeAt(const Duration(milliseconds: 1000)), 0);
      expect(await activeAt(const Duration(milliseconds: 2499)), 0);
      expect(await activeAt(const Duration(milliseconds: 2500)), 1);
      expect(await activeAt(const Duration(milliseconds: 4999)), 1);
      expect(await activeAt(const Duration(milliseconds: 5000)), 2);
      // ...and stays put between timestamps (no drift, no late flip).
      expect(await activeAt(const Duration(milliseconds: 7200)), 2);
    });

    test('seeking backwards reactivates the earlier line immediately', () async {
      final source = _FakeLyricSource(const Duration(seconds: 6));
      final controller = LyricController(progressSource: source)
        ..load('[00:01.00]one\n[00:02.50]two\n[00:05.00]three\n');
      addTearDown(() async {
        controller.dispose();
        await source.dispose();
      });

      expect(controller.activeLineIndex, 2);
      await source.moveTo(const Duration(milliseconds: 1500));
      expect(controller.activeLineIndex, 0);
      await source.moveTo(const Duration(milliseconds: 2600));
      expect(controller.activeLineIndex, 1);
    });
  });
}
