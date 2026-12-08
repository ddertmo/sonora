import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sonora/audio_metadata_service.dart';
import 'package:sonora/history_store.dart';
import 'package:sonora/library_store.dart';
import 'package:sonora/models.dart';
import 'package:sonora/naming.dart';

class _FakeAudioMetadata extends AudioMetadataService {
  @override
  Future<bool> writeTitleArtist(
    File file, {
    String? title,
    String? artist,
  }) async {
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Suggested names', () {
    test('cleanSuggestedName strips directories and extension', () {
      expect(
        cleanSuggestedName('/cache/My_Cool_Song.mp3'),
        'My Cool Song',
      );
    });

    test('cleanSuggestedName collapses whitespace', () {
      expect(cleanSuggestedName('  A   B  '), 'A B');
    });

    test('direct media links suggest their file name', () {
      expect(
        suggestDirectMediaName('https://cdn.example.com/audio/My_Track.m4a'),
        'My Track',
      );
    });

    test('YouTube links never become a file name', () {
      expect(suggestDirectMediaName('https://youtu.be/dQw4w9WgXcQ'), '');
      expect(
        suggestDirectMediaName('https://youtube.com/shorts/abc123XYZ'),
        '',
      );
      expect(
        suggestDirectMediaName('https://www.youtube.com/watch?v=dQw4w9WgXcQ'),
        '',
      );
    });

    test('non-media URLs never become a file name', () {
      expect(suggestDirectMediaName('https://example.com/article/hello'), '');
    });

    test('suggestedFileName sanitizes illegal characters', () {
      expect(suggestedFileName('AC/DC: Live?', 'mp3'), 'AC_DC_ Live_.mp3');
    });
  });

  group('Library rename', () {
    late Directory directory;
    late SharedPreferences prefs;

    setUp(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      prefs = await SharedPreferences.getInstance();
      directory = await Directory.systemTemp.createTemp('sonora_library_');
    });

    tearDown(() {
      if (directory.existsSync()) directory.deleteSync(recursive: true);
    });

    Future<LibraryStore> storeWith(List<String> names) async {
      for (final name in names) {
        await File('${directory.path}/$name')
            .writeAsBytes(List<int>.generate(32, (index) => index));
      }
      final store = LibraryStore(
        prefs,
        directory: directory,
        audioMetadata: _FakeAudioMetadata(),
      );
      await store.load();
      return store;
    }

    test('renames the file, tags, and metadata key together', () async {
      final store = await storeWith(<String>['Old Song.mp3']);
      final track = store.tracks.single;

      final outcome = await store.renameTrack(
        track,
        title: 'New Song',
        artist: 'New Artist',
      );

      expect(outcome.collided, isFalse);
      expect(outcome.tagsUpdated, isTrue);
      expect(outcome.track.title, 'New Song');
      expect(outcome.track.artist, 'New Artist');
      expect(outcome.track.fileName, 'New Song.mp3');
      expect(outcome.track.id, 'New Song.mp3');

      expect(File('${directory.path}/New Song.mp3').existsSync(), isTrue);
      expect(File('${directory.path}/Old Song.mp3').existsSync(), isFalse);
      expect(store.byPath('${directory.path}/Old Song.mp3'), isNull);
      expect(store.byPath('${directory.path}/New Song.mp3'), isNotNull);

      final metadata = jsonDecode(prefs.getString(LibraryStore.storageKey)!)
          as Map<String, dynamic>;
      expect(metadata.containsKey('Old Song.mp3'), isFalse);
      final saved = metadata['New Song.mp3'] as Map<String, dynamic>;
      expect(saved['title'], 'New Song');
      expect(saved['artist'], 'New Artist');
    });

    test('preserves the original file extension when renaming', () async {
      final store = await storeWith(<String>['Voice Memo.ogg']);
      final outcome = await store.renameTrack(
        store.tracks.single,
        title: 'Voice Note',
      );

      expect(outcome.track.fileName, 'Voice Note.ogg');
      expect(File('${directory.path}/Voice Note.ogg').existsSync(), isTrue);
      expect(File('${directory.path}/Voice Memo.ogg').existsSync(), isFalse);
    });

    test('avoids silently overwriting an existing file', () async {
      final store = await storeWith(<String>['Old Song.mp3', 'Taken.mp3']);
      final track = store.tracks.firstWhere(
        (item) => item.fileName == 'Old Song.mp3',
      );

      final outcome = await store.renameTrack(track, title: 'Taken');

      expect(outcome.collided, isTrue);
      expect(outcome.track.fileName, 'Taken (2).mp3');
      expect(File('${directory.path}/Taken.mp3').existsSync(), isTrue);
      expect(File('${directory.path}/Taken (2).mp3').existsSync(), isTrue);
    });

    test('reports a missing file instead of renaming metadata', () async {
      final store = await storeWith(<String>['Old Song.mp3']);
      final track = store.tracks.single;
      File(track.filePath).deleteSync();

      await expectLater(
        store.renameTrack(track, title: 'New Song'),
        throwsA(isA<FileSystemException>()),
      );
      expect(store.tracks.single.title, 'Old Song');
    });
  });

  group('History reconcile on load', () {
    test('an interrupted active task becomes a failed INTERRUPTED record',
        () async {
      final now = DateTime.now();
      final interrupted = TaskRecord(
        id: 'task-1',
        action: TaskAction.download,
        source: 'https://youtu.be/abc',
        title: 'Track',
        format: AudioFormat.mp3,
        bitrate: 320,
        status: TaskStatus.running,
        createdAt: now,
        updatedAt: now,
      );
      SharedPreferences.setMockInitialValues(<String, Object>{
        'sonora_history_v1': jsonEncode(<Object>[interrupted.toJson()]),
      });
      final prefs = await SharedPreferences.getInstance();
      final store = HistoryStore(prefs);

      await store.load();

      final task = store.tasks.single;
      expect(task.status, TaskStatus.failed);
      expect(task.errorCode, 'INTERRUPTED');
      expect(task.isActive, isFalse);
    });
  });
}
