import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sonora/app_update_service.dart';

void main() {
  group('AppUpdateInfo', () {
    test('parses version.json fields', () {
      final info = AppUpdateInfo.fromJson(<String, dynamic>{
        'version_name': '1.0.0',
        'version_code': 42,
        'apk': 'Sonora-latest.apk',
        'abi': 'arm64-v8a',
        'sha256': 'ABCDEF',
        'size': 218921280,
      });
      expect(info.versionName, '1.0.0');
      expect(info.versionCode, 42);
      expect(info.sha256, 'abcdef');
      expect(info.size, 218921280);
      expect(info.sizeLabel, contains('MB'));
    });

    test('parses published_at and changes', () {
      final info = AppUpdateInfo.fromJson(<String, dynamic>{
        'version_name': '1.0.1',
        'version_code': 43,
        'published_at': '2026-12-16T10:30:00Z',
        'changes': <dynamic>['Fixed the update popup', 'Faster downloads'],
      });
      expect(info.publishedAt, DateTime.utc(2026, 12, 16, 10, 30));
      expect(info.changes, <String>['Fixed the update popup', 'Faster downloads']);
    });

    test('tolerates missing new fields (old version.json)', () {
      final info = AppUpdateInfo.fromJson(<String, dynamic>{});
      expect(info.versionCode, 0);
      expect(info.sha256, '');
      expect(info.size, 0);
      expect(info.sizeLabel, '');
      expect(info.publishedAt, isNull);
      expect(info.changes, isEmpty);
    });

    test('tolerates a malformed date and mixed change entries', () {
      final info = AppUpdateInfo.fromJson(<String, dynamic>{
        'published_at': 'not-a-date',
        'changes': <dynamic>['  First  ', '', 7, null, 'Second'],
      });
      expect(info.publishedAt, isNull);
      expect(info.changes, <String>['First', '7', 'Second']);
    });

    test('tolerates a non-list changes value', () {
      final info = AppUpdateInfo.fromJson(<String, dynamic>{
        'changes': 'not a list',
      });
      expect(info.changes, isEmpty);
    });
  });

  group('cleanUpdateChanges', () {
    test('drops generic placeholders and console noise', () {
      expect(
        cleanUpdateChanges(<Object?>[
          'Bug fixes and improvements.',
          'No user-facing changes detected.',
          'chore: opencode task (49746906994)',
          'Merge opencode/task-1',
          'Build repo: ddertmo/sonora',
          '  - Fixed the playback tile disappearing while paused  ',
          '* Faster downloads',
          '',
          null,
        ]),
        <String>[
          'Fixed the playback tile disappearing while paused',
          'Faster downloads',
        ],
      );
    });

    test('strips commit prefixes, PR numbers and markdown', () {
      expect(
        cleanUpdateChanges(<Object?>[
          'fix(lyrics): highlight lands on the exact beat (#42)',
          '`Fixed` **artwork** loading on [the card](https://x.dev)',
        ]),
        <String>[
          'Highlight lands on the exact beat',
          'Fixed artwork loading on the card',
        ],
      );
    });

    test('dedupes case-insensitively and caps the list', () {
      final cleaned = cleanUpdateChanges(
        <Object?>[
          ...List<String>.generate(30, (i) => 'Change number $i'),
          'change NUMBER 0',
        ],
      );
      expect(cleaned.length, 15);
      expect(cleaned.first, 'Change number 0');
    });

    test('parses newline changes and release_notes fallback', () {
      final fromString = AppUpdateInfo.fromJson(<String, dynamic>{
        'changes': '- First fix\n- Second fix',
      });
      expect(fromString.changes, <String>['First fix', 'Second fix']);

      final fromNotes = AppUpdateInfo.fromJson(<String, dynamic>{
        'release_notes': '- Third fix\n- Fourth fix',
      });
      expect(fromNotes.changes, <String>['Third fix', 'Fourth fix']);

      final notes = AppUpdateInfo.fromJson(<String, dynamic>{
        'changes': 'Bug fixes and improvements.',
        'notes': '- Real fix',
      });
      expect(notes.changes, <String>['Real fix']);
    });
  });

  group('shouldReuseDownloadedUpdate', () {
    test('reuses for an exact version match with a stored path', () {
      expect(
        shouldReuseDownloadedUpdate('/tmp/sonora-update.apk', 42, 42),
        isTrue,
      );
    });

    test('does not reuse for a different version', () {
      expect(
        shouldReuseDownloadedUpdate('/tmp/sonora-update.apk', 41, 42),
        isFalse,
      );
    });

    test('does not reuse with a missing path or unknown version', () {
      expect(shouldReuseDownloadedUpdate(null, 42, 42), isFalse);
      expect(shouldReuseDownloadedUpdate('', 42, 42), isFalse);
      expect(shouldReuseDownloadedUpdate('/tmp/x.apk', 0, 0), isFalse);
    });
  });

  group('verifiedDownloadedUpdate', () {
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('sonora-update-test');
    });

    tearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    AppUpdateService serviceWith(SharedPreferences prefs) => AppUpdateService(
          prefs: prefs,
          temporaryDirectory: () async => dir,
        );

    test('reuses a verified file for the same version', () async {
      final bytes = utf8.encode('a verified apk payload');
      final file = File('${dir.path}/${AppUpdateService.updateFileName}');
      await file.writeAsBytes(bytes);
      SharedPreferences.setMockInitialValues(<String, Object>{
        AppUpdateService.downloadedPathKey: file.path,
        AppUpdateService.downloadedVersionKey: 42,
      });
      final prefs = await SharedPreferences.getInstance();
      final info = AppUpdateInfo(
        versionName: '1.0.0',
        versionCode: 42,
        sha256: sha256.convert(bytes).toString(),
        size: bytes.length,
      );

      final reused = await serviceWith(prefs).verifiedDownloadedUpdate(info);

      expect(reused, isNotNull);
      expect(reused!.path, file.path);
    });

    test('rejects and clears a corrupt file', () async {
      final file = File('${dir.path}/${AppUpdateService.updateFileName}');
      await file.writeAsBytes(utf8.encode('wrong payload'));
      SharedPreferences.setMockInitialValues(<String, Object>{
        AppUpdateService.downloadedPathKey: file.path,
        AppUpdateService.downloadedVersionKey: 42,
      });
      final prefs = await SharedPreferences.getInstance();
      final info = AppUpdateInfo(
        versionName: '1.0.0',
        versionCode: 42,
        sha256: sha256.convert(utf8.encode('expected')).toString(),
        size: 0,
      );

      expect(
        await serviceWith(prefs).verifiedDownloadedUpdate(info),
        isNull,
      );
      expect(prefs.getString(AppUpdateService.downloadedPathKey), isNull);
      expect(prefs.getInt(AppUpdateService.downloadedVersionKey), isNull);
    });
  });

  group('shouldOpenUpdatePage', () {
    test('auto-opens a newer version that was never shown', () {
      expect(
        shouldOpenUpdatePage(
          manual: false,
          latestVersionCode: 43,
          currentVersionCode: 42,
          lastAutoShownVersionCode: null,
        ),
        isTrue,
      );
    });

    test('auto-opens a newer version last shown in an older release', () {
      expect(
        shouldOpenUpdatePage(
          manual: false,
          latestVersionCode: 43,
          currentVersionCode: 42,
          lastAutoShownVersionCode: 41,
        ),
        isTrue,
      );
    });

    test('does not auto-open the same version twice', () {
      expect(
        shouldOpenUpdatePage(
          manual: false,
          latestVersionCode: 43,
          currentVersionCode: 42,
          lastAutoShownVersionCode: 43,
        ),
        isFalse,
      );
    });

    test('does not auto-open when up to date or already newer', () {
      expect(
        shouldOpenUpdatePage(
          manual: false,
          latestVersionCode: 42,
          currentVersionCode: 42,
          lastAutoShownVersionCode: null,
        ),
        isFalse,
      );
      expect(
        shouldOpenUpdatePage(
          manual: false,
          latestVersionCode: 41,
          currentVersionCode: 42,
          lastAutoShownVersionCode: null,
        ),
        isFalse,
      );
    });

    test('does not auto-open without a valid latest version', () {
      expect(
        shouldOpenUpdatePage(
          manual: false,
          latestVersionCode: null,
          currentVersionCode: 42,
          lastAutoShownVersionCode: null,
        ),
        isFalse,
      );
      expect(
        shouldOpenUpdatePage(
          manual: false,
          latestVersionCode: 0,
          currentVersionCode: 42,
          lastAutoShownVersionCode: null,
        ),
        isFalse,
      );
    });

    test('manual check always opens the page', () {
      expect(
        shouldOpenUpdatePage(
          manual: true,
          latestVersionCode: 42,
          currentVersionCode: 42,
          lastAutoShownVersionCode: 42,
        ),
        isTrue,
      );
      expect(
        shouldOpenUpdatePage(
          manual: true,
          latestVersionCode: 43,
          currentVersionCode: 42,
          lastAutoShownVersionCode: 43,
        ),
        isTrue,
      );
      expect(
        shouldOpenUpdatePage(
          manual: true,
          latestVersionCode: null,
          currentVersionCode: 42,
          lastAutoShownVersionCode: null,
        ),
        isTrue,
      );
    });
  });

  group('auto-shown version persistence', () {
    test('stores and reads the last auto-shown version code', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final service = AppUpdateService(prefs: prefs);
      expect(await service.lastAutoShownVersionCode(), isNull);
      await service.markUpdateAutoShown(43);
      expect(await service.lastAutoShownVersionCode(), 43);
    });

    test('ignores invalid version codes', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final service = AppUpdateService(prefs: prefs);
      await service.markUpdateAutoShown(0);
      expect(await service.lastAutoShownVersionCode(), isNull);
    });
  });
}
