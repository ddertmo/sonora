import 'package:flutter_test/flutter_test.dart';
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

    test('tolerates missing fields', () {
      final info = AppUpdateInfo.fromJson(<String, dynamic>{});
      expect(info.versionCode, 0);
      expect(info.sha256, '');
      expect(info.size, 0);
      expect(info.sizeLabel, '');
    });
  });
}
