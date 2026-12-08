import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonora/models.dart';
import 'package:sonora/widgets/sonora_modal.dart';

LibraryTrack _track() {
  return LibraryTrack(
    id: 'Song.mp3',
    filePath: '/tmp/Song.mp3',
    fileName: 'Song.mp3',
    title: 'Song',
    artist: 'Artist',
    addedAt: DateTime.fromMillisecondsSinceEpoch(0),
    format: AudioFormat.mp3,
    sizeBytes: 1024,
  );
}

Widget _host(Future<void> Function(BuildContext) open) {
  return MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (context) => Center(
          child: ElevatedButton(
            onPressed: () => open(context),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('confirm modal returns true only when confirmed',
      (tester) async {
    bool? result;
    await tester.pumpWidget(
      _host((context) async {
        result = await showSonoraConfirmModal(
          context,
          title: 'Delete track?',
          message: 'This cannot be undone.',
        );
      }),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Delete track?'), findsOneWidget);

    await tester.tap(find.text('Keep'));
    await tester.pumpAndSettle();
    expect(result, isFalse);

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(result, isTrue);
  });

  testWidgets('error modal shows details and invokes retry', (tester) async {
    var retried = 0;
    await tester.pumpWidget(
      _host((context) async {
        await showSonoraErrorModal(
          context,
          title: 'Download failed',
          message: 'The link could not be read.',
          details: 'ERROR: unsupported url',
          onRetry: () async {
            retried++;
          },
        );
      }),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Download failed'), findsOneWidget);
    expect(find.text('The link could not be read.'), findsOneWidget);

    await tester.tap(find.text('Details'));
    await tester.pumpAndSettle();
    expect(find.text('ERROR: unsupported url'), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(retried, 1);
  });

  testWidgets('success modal shows the friendly location and Done',
      (tester) async {
    await tester.pumpWidget(
      _host((context) async {
        await showSonoraSuccessModal(context, track: _track());
      }),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Song'), findsOneWidget);
    expect(find.text('Sonora library'), findsOneWidget);

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Song'), findsNothing);
  });

  testWidgets('success modal prefers the stored public location label',
      (tester) async {
    final track = _track().copyWith(publicLocation: 'Downloads folder');
    await tester.pumpWidget(
      _host((context) async {
        await showSonoraSuccessModal(context, track: track);
      }),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Downloads folder'), findsOneWidget);
  });
}
