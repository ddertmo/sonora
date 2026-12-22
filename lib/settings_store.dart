import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

class SettingsStore extends ChangeNotifier {
  SettingsStore(this._prefs);

  static const String formatKey = 'sonora_default_format';
  static const String bitrateKey = 'sonora_default_bitrate';
  static const String saveDestinationKey = 'sonora_save_destination';
  static const String customFolderUriKey = 'sonora_custom_folder_uri';
  static const String customFolderNameKey = 'sonora_custom_folder_name';
  static const String themeModeKey = 'sonora_theme_mode';

  final SharedPreferences _prefs;
  AppSettings _settings = const AppSettings();

  AppSettings get value => _settings;

  Future<void> load() async {
    final formatName = _prefs.getString(formatKey);
    final bitrate = _prefs.getInt(bitrateKey);
    // Missing destination means the app was installed before destinations
    // existed, so it keeps the original Phone Music behaviour.
    final destination = saveDestinationFromName(
      _prefs.getString(saveDestinationKey),
    );
    _settings = AppSettings(
      defaultFormat: audioFormatFromName(formatName),
      defaultBitrate: supportedBitrates.contains(bitrate) ? bitrate! : 320,
      saveDestination: destination,
      customFolderUri: _prefs.getString(customFolderUriKey) ?? '',
      customFolderName: _prefs.getString(customFolderNameKey) ?? '',
      themeMode: appThemeModeFromName(_prefs.getString(themeModeKey)),
    );
    notifyListeners();
  }

  Future<void> setDefaultFormat(AudioFormat format) async {
    _settings = _settings.copyWith(defaultFormat: format);
    notifyListeners();
    await _prefs.setString(formatKey, format.name);
  }

  Future<void> setDefaultBitrate(int bitrate) async {
    _settings = _settings.copyWith(defaultBitrate: bitrate);
    notifyListeners();
    await _prefs.setInt(bitrateKey, bitrate);
  }

  Future<void> setThemeMode(AppThemeMode mode) async {
    _settings = _settings.copyWith(themeMode: mode);
    notifyListeners();
    await _prefs.setString(themeModeKey, mode.name);
  }

  Future<void> setSaveDestination(SaveDestination destination) async {
    _settings = _settings.copyWith(saveDestination: destination);
    notifyListeners();
    await _prefs.setString(saveDestinationKey, destination.name);
  }

  /// Stores the SAF tree URI and its display name, and selects the custom
  /// folder in one step so a successful pick can never leave the destination
  /// pointing at an empty URI.
  Future<void> setCustomFolder({
    required String uri,
    required String name,
  }) async {
    _settings = _settings.copyWith(
      saveDestination: SaveDestination.customFolder,
      customFolderUri: uri,
      customFolderName: name,
    );
    notifyListeners();
    await _prefs.setString(
      saveDestinationKey,
      SaveDestination.customFolder.name,
    );
    await _prefs.setString(customFolderUriKey, uri);
    await _prefs.setString(customFolderNameKey, name);
  }
}
