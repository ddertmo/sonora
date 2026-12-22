import 'package:flutter_test/flutter_test.dart';
import 'package:sonora/models.dart';
import 'package:sonora/theme.dart';

void main() {
  group('AppThemeMode', () {
    test('defaults to dark', () {
      expect(const AppSettings().themeMode, AppThemeMode.dark);
      expect(appThemeModeFromName(null), AppThemeMode.dark);
      expect(appThemeModeFromName('bogus'), AppThemeMode.dark);
    });

    test('reads the stored aki name', () {
      expect(appThemeModeFromName('aki'), AppThemeMode.aki);
      expect(appThemeModeFromName('dark'), AppThemeMode.dark);
    });
  });

  group('SonoraPalette', () {
    test('dark is the original Sonora look', () {
      expect(SonoraPalette.dark.background, SonoraColors.background);
      expect(SonoraPalette.dark.lyricHighlight, SonoraColors.yellow);
      expect(SonoraPalette.dark.showBackgroundImage, isFalse);
    });

    test('aki is pink background with blue lyrics highlight', () {
      expect(SonoraPalette.aki.background, akiPink);
      expect(SonoraPalette.aki.lyricHighlight, akiBlue);
      expect(SonoraPalette.aki.accent, akiBlue);
      expect(SonoraPalette.aki.showBackgroundImage, isTrue);
    });

    test('forMode maps each mode to its palette', () {
      expect(SonoraPalette.forMode(AppThemeMode.dark), SonoraPalette.dark);
      expect(SonoraPalette.forMode(AppThemeMode.aki), SonoraPalette.aki);
    });
  });
}
