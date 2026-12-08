import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sonora/models.dart';
import 'package:sonora/settings_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Save destination persistence', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('missing setting defaults to Phone Music', () async {
      final prefs = await SharedPreferences.getInstance();
      final store = SettingsStore(prefs);
      await store.load();

      expect(store.value.saveDestination, SaveDestination.phoneMusic);
      expect(store.value.customFolderUri, '');
      expect(store.value.customFolderName, '');
    });

    test('destination and custom folder round-trip', () async {
      final prefs = await SharedPreferences.getInstance();
      final store = SettingsStore(prefs);
      await store.load();

      await store.setSaveDestination(SaveDestination.downloads);
      await store.setCustomFolder(
        uri: 'content://tree/primary%3AMusic',
        name: 'Music',
      );

      final reloaded = SettingsStore(await SharedPreferences.getInstance());
      await reloaded.load();

      expect(reloaded.value.saveDestination, SaveDestination.customFolder);
      expect(
        reloaded.value.customFolderUri,
        'content://tree/primary%3AMusic',
      );
      expect(reloaded.value.customFolderName, 'Music');
    });

    test('unknown persisted value falls back to Phone Music', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        SettingsStore.saveDestinationKey: 'cloudSync',
      });
      final store = SettingsStore(await SharedPreferences.getInstance());
      await store.load();

      expect(store.value.saveDestination, SaveDestination.phoneMusic);
    });
  });

  group('planSave routing', () {
    test('phone music routes to the audio MediaStore collection', () {
      final plan = planSave(SaveDestination.phoneMusic);

      expect(plan.kind, SaveKind.mediaStoreAudio);
      expect(plan.collection, 'audio');
      expect(plan.relativePath, 'Music/Sonora');
      expect(plan.savesCopy, isTrue);
    });

    test('downloads routes to the downloads MediaStore collection', () {
      final plan = planSave(SaveDestination.downloads);

      expect(plan.kind, SaveKind.mediaStoreDownloads);
      expect(plan.collection, 'downloads');
      expect(plan.relativePath, 'Download/Sonora');
    });

    test('app only saves no public copy', () {
      final plan = planSave(SaveDestination.appOnly);

      expect(plan.kind, SaveKind.none);
      expect(plan.savesCopy, isFalse);
    });

    test('custom folder routes to a SAF tree', () {
      final plan = planSave(
        SaveDestination.customFolder,
        customFolderUri: 'content://tree/x',
      );

      expect(plan.kind, SaveKind.tree);
      expect(plan.treeUri, 'content://tree/x');
    });

    test('custom folder without a URI falls back to Phone Music', () {
      final missing = planSave(SaveDestination.customFolder);
      final blank = planSave(
        SaveDestination.customFolder,
        customFolderUri: '   ',
      );

      expect(missing.kind, SaveKind.mediaStoreAudio);
      expect(missing.relativePath, 'Music/Sonora');
      expect(blank.kind, SaveKind.mediaStoreAudio);
    });
  });

  group('Location labels', () {
    test('plain labels for each destination', () {
      expect(
        publicLocationLabel(SaveDestination.phoneMusic),
        'Phone Music folder',
      );
      expect(
        publicLocationLabel(SaveDestination.downloads),
        'Downloads folder',
      );
      expect(
        publicLocationLabel(SaveDestination.appOnly),
        'Sonora library only',
      );
      expect(
        publicLocationLabel(
          SaveDestination.customFolder,
          customFolderName: 'My Music',
        ),
        'Custom folder (My Music)',
      );
      expect(
        publicLocationLabel(SaveDestination.customFolder),
        'Custom folder',
      );
    });

    LibraryTrack track({
      String? contentUri,
      String publicLocation = '',
    }) {
      return LibraryTrack(
        id: 'a.mp3',
        filePath: '/tmp/a.mp3',
        fileName: 'a.mp3',
        title: 'A',
        artist: 'B',
        addedAt: DateTime(2026),
        format: AudioFormat.mp3,
        sizeBytes: 1,
        contentUri: contentUri,
        publicLocation: publicLocation,
      );
    }

    test('stored label wins over the content URI', () {
      final label = resolvePublicLocation(
        track(
          contentUri: 'content://media/external/audio/media/7',
          publicLocation: 'Custom folder (X)',
        ),
      );

      expect(label, 'Custom folder (X)');
    });

    test('old tracks derive the label from the content URI', () {
      expect(resolvePublicLocation(track()), 'Sonora library');
      expect(
        resolvePublicLocation(
          track(contentUri: 'content://media/external/audio/media/7'),
        ),
        'Phone Music folder',
      );
      expect(
        resolvePublicLocation(
          track(contentUri: 'content://media/external/downloads/7'),
        ),
        'Downloads folder',
      );
      expect(
        resolvePublicLocation(
          track(
            contentUri:
                'content://com.android.externalstorage.documents/tree/primary%3AMusic',
          ),
        ),
        'Custom folder',
      );
    });

    test('custom folder name is derived from a tree URI', () {
      expect(
        customFolderNameFromUri(
          'content://com.android.externalstorage.documents/tree/primary%3AMusic%2FSonora',
        ),
        'Sonora',
      );
      expect(
        customFolderNameFromUri(
          'content://com.android.externalstorage.documents/tree/primary%3ADownload%2FMy%20Audio',
        ),
        'My Audio',
      );
      expect(customFolderNameFromUri(null), '');
      expect(customFolderNameFromUri('   '), '');
    });
  });

  group('LibraryTrack JSON', () {
    test('missing publicLocation loads as empty for old data', () {
      final json = <String, dynamic>{
        'id': 'a.mp3',
        'filePath': '/tmp/a.mp3',
        'fileName': 'a.mp3',
        'title': 'A',
        'artist': 'B',
        'addedAt': '2026-01-01T00:00:00.000',
        'format': 'mp3',
        'sizeBytes': 1,
      };

      expect(LibraryTrack.fromJson(json).publicLocation, '');
    });

    test('publicLocation round-trips through JSON', () {
      final original = LibraryTrack(
        id: 'a.mp3',
        filePath: '/tmp/a.mp3',
        fileName: 'a.mp3',
        title: 'A',
        artist: 'B',
        addedAt: DateTime(2026),
        format: AudioFormat.mp3,
        sizeBytes: 1,
        publicLocation: 'Downloads folder',
      );

      expect(
        LibraryTrack.fromJson(original.toJson()).publicLocation,
        'Downloads folder',
      );
    });
  });
}
