import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// In-app updater for Sonora, ported from OC Console Android: the Aki build
/// publishes `version.json` next to the APK in the rolling `apk-aki-latest`
/// release (this branch's own channel — never main's `apk-latest`, whose
/// APK is a different app id and would not install over Aki). The app
/// compares `version_code` (the pubspec build number, bumped per Aki
/// release) with the installed build, downloads the new APK with progress,
/// verifies size and SHA-256, and hands it to the system installer (which
/// additionally verifies package name, version, and signing certificate
/// natively).
const String sonoraVersionUrl =
    'https://github.com/ddertmo/sonora/releases/download/apk-aki-latest/version.json';
const String sonoraApkUrl =
    'https://github.com/ddertmo/sonora/releases/download/apk-aki-latest/Sonora-aki-latest.apk';

const MethodChannel _installerChannel = MethodChannel('sonora/installer');

/// Pure decision: a stored download is only reusable for [versionCode] when a
/// path was saved and the version codes match exactly. Keeping this top-level
/// makes the decision unit-testable without touching storage or the network.
bool shouldReuseDownloadedUpdate(
  String? storedPath,
  int storedVersionCode,
  int versionCode,
) {
  return versionCode > 0 &&
      storedPath != null &&
      storedPath.isNotEmpty &&
      storedVersionCode == versionCode;
}

/// Pure decision for opening the dedicated Update page. A manual check always
/// opens it; the automatic launch check only opens for a newer version that was
/// never auto-shown before. Keeping this top-level makes the decision
/// unit-testable without touching storage, time, or the network.
bool shouldOpenUpdatePage({
  required bool manual,
  required int? latestVersionCode,
  required int currentVersionCode,
  int? lastAutoShownVersionCode,
}) {
  if (manual) return true;
  if (latestVersionCode == null || latestVersionCode <= 0) return false;
  if (latestVersionCode <= currentVersionCode) return false;
  return latestVersionCode != lastAutoShownVersionCode;
}

final RegExp _bulletPattern = RegExp(r'^\s*[-*•]\s*');

/// Cleans raw release-note lines into short, user-facing bullets.
///
/// CI derives these from PR/commit titles, which can carry conventional-commit
/// prefixes, merge noise and console boilerplate. This is pure so it can be
/// unit-tested, and it doubles as a guard against old published `version.json`
/// files that still contain the generic placeholder.
List<String> cleanUpdateChanges(Iterable<Object?> raw) {
  const generic = <String>{
    'bug fixes and improvements',
    'bug fixes and improvements.',
    'no user-facing changes detected.',
    'no user-facing changes detected',
  };
  final noise = RegExp(
    r'^(merge\b|chore(\([^)]*\))?:|ci(\([^)]*\))?:|'
    r'docs(\([^)]*\))?:|style(\([^)]*\))?:|test(\([^)]*\))?:|'
    r'opencode/task-|build repo:)',
    caseSensitive: false,
  );
  final prefix = RegExp(
    r'^(feat|fix|perf|refactor|build|revert)(\([^)]*\))?:\s*',
    caseSensitive: false,
  );
  final cleaned = <String>[];
  final seen = <String>{};
  for (final item in raw) {
    var text = (item?.toString() ?? '').trim();
    text = text.replaceFirst(_bulletPattern, '').trim();
    text = text.replaceFirst(prefix, '').trim();
    text = text.replaceFirst(RegExp(r'\s*\(#\d+\)\s*$'), '').trim();
    text = text
        .replaceAllMapped(
          RegExp(r'\[([^\]]+)\]\([^)]*\)'),
          (match) => match.group(1) ?? '',
        )
        .replaceAll(RegExp(r'[`*_]'), '')
        .trim();
    if (text.isEmpty || text.length > 160) continue;
    if (generic.contains(text.toLowerCase()) || noise.hasMatch(text)) continue;
    final key = text.toLowerCase();
    if (!seen.add(key)) continue;
    cleaned.add('${text.substring(0, 1).toUpperCase()}${text.substring(1)}');
    if (cleaned.length >= 15) break;
  }
  return List<String>.unmodifiable(cleaned);
}

class AppUpdateInfo {
  const AppUpdateInfo({
    required this.versionName,
    required this.versionCode,
    required this.sha256,
    required this.size,
    this.publishedAt,
    this.changes = const <String>[],
  });

  final String versionName;
  final int versionCode;
  final String sha256;
  final int size;

  /// UTC publish time from version.json; null when absent or malformed so
  /// older version.json files keep working.
  final DateTime? publishedAt;

  /// Clean, user-facing release-note bullets for this build; empty when
  /// absent so older version.json files keep working.
  final List<String> changes;

  factory AppUpdateInfo.fromJson(Map<String, dynamic> json) {
    final rawChanges = json['changes'];
    // A string is only a change list when it is newline-separated or
    // bullet-prefixed; a stray single sentence is not release notes.
    final fromString = rawChanges is String &&
        (rawChanges.contains('\n') || _bulletPattern.hasMatch(rawChanges));
    Iterable<Object?> entries = rawChanges is List
        ? rawChanges
        : (fromString ? rawChanges.split('\n') : const <Object>[]);
    var changes = cleanUpdateChanges(entries);
    if (changes.isEmpty) {
      final notes = json['release_notes'] ?? json['notes'];
      if (notes is String && notes.trim().isNotEmpty) {
        changes = cleanUpdateChanges(notes.split('\n'));
      }
    }
    return AppUpdateInfo(
      versionName: json['version_name']?.toString() ?? '',
      versionCode: int.tryParse('${json['version_code'] ?? ''}') ?? 0,
      sha256: json['sha256']?.toString().toLowerCase() ?? '',
      size: json['size'] is num
          ? (json['size'] as num).toInt()
          : int.tryParse('${json['size'] ?? ''}') ?? 0,
      publishedAt: DateTime.tryParse(json['published_at']?.toString() ?? ''),
      changes: List<String>.unmodifiable(changes),
    );
  }

  String get sizeLabel {
    if (size <= 0) return '';
    final mb = size / (1024 * 1024);
    return mb >= 10 ? '${mb.toStringAsFixed(0)} MB' : '${mb.toStringAsFixed(1)} MB';
  }
}

class AppUpdateException implements Exception {
  const AppUpdateException(this.message);

  final String message;

  @override
  String toString() => message;
}

class AppUpdateService {
  AppUpdateService({
    HttpClient Function()? httpClientFactory,
    Future<Directory> Function()? temporaryDirectory,
    SharedPreferences? prefs,
  })  : _httpClientFactory = httpClientFactory ?? HttpClient.new,
        _temporaryDirectory = temporaryDirectory ?? getTemporaryDirectory,
        // ignore: prefer_initializing_formals
        _prefs = prefs;

  static const Duration networkTimeout = Duration(seconds: 20);

  /// One fixed filename; a service-level guard prevents overlapping writes.
  static const String updateFileName = 'sonora-update.apk';
  static const String downloadedPathKey = 'sonora.update.downloaded_path';
  static const String downloadedVersionKey = 'sonora.update.downloaded_version';
  static const String lastAutoShownVersionKey =
      'sonora.update.last_auto_shown_version_code';

  final HttpClient Function() _httpClientFactory;
  final Future<Directory> Function() _temporaryDirectory;
  final SharedPreferences? _prefs;

  bool _downloadInProgress = false;

  Future<SharedPreferences> get _preferences async {
    final injected = _prefs;
    return injected ?? await SharedPreferences.getInstance();
  }

  Future<int> currentVersionCode() async {
    try {
      final info = await PackageInfo.fromPlatform();
      return int.tryParse(info.buildNumber) ?? 0;
    } catch (_) {
      return 0;
    }
  }

  Future<String> currentVersionLabel() async {
    try {
      final info = await PackageInfo.fromPlatform();
      final code = int.tryParse(info.buildNumber) ?? 0;
      return code > 0 ? '${info.version} ($code)' : info.version;
    } catch (_) {
      return '';
    }
  }

  /// Verifies an existing file against the published metadata: it must exist,
  /// match the declared size, and match the SHA-256 when one is published.
  Future<bool> _verifyFile(File file, AppUpdateInfo info) async {
    try {
      if (!await file.exists()) return false;
      if (info.size > 0 && await file.length() != info.size) return false;
      if (info.sha256.isNotEmpty) {
        final digest = await crypto.sha256.bind(file.openRead()).first;
        if (digest.toString() != info.sha256) return false;
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Removes the remembered download path/version so a later tap re-downloads.
  Future<void> clearDownloadedUpdate() async {
    final prefs = await _preferences;
    await prefs.remove(downloadedPathKey);
    await prefs.remove(downloadedVersionKey);
  }

  /// Returns a previously downloaded, re-verified file for [info] when one is
  /// stored for the exact same version. Stale/corrupt entries are cleared.
  Future<File?> verifiedDownloadedUpdate(AppUpdateInfo info) async {
    try {
      final prefs = await _preferences;
      final path = prefs.getString(downloadedPathKey);
      final versionCode = prefs.getInt(downloadedVersionKey) ?? 0;
      if (!shouldReuseDownloadedUpdate(path, versionCode, info.versionCode)) {
        return null;
      }
      final file = File(path!);
      if (await _verifyFile(file, info)) return file;
      await clearDownloadedUpdate();
      try {
        await file.delete();
      } catch (_) {
        // Best-effort cleanup of a stale/corrupt file.
      }
      return null;
    } catch (_) {
      // A cleared app cache or unavailable preferences must never crash the
      // "Check for updates" flow; treat it as "nothing to reuse".
      return null;
    }
  }

  /// Fetches and parses the published version metadata unconditionally. The
  /// dedicated Update page needs the latest name/date/notes even when the app
  /// is already up to date, so it uses this instead of [checkForUpdate].
  Future<AppUpdateInfo> fetchLatestUpdate() async {
    final client = _httpClientFactory();
    try {
      final request =
          await client.getUrl(Uri.parse(sonoraVersionUrl)).timeout(networkTimeout);
      request.headers.set(HttpHeaders.userAgentHeader, 'Sonora/1.0.0');
      final response = await request.close().timeout(networkTimeout);
      if (response.statusCode != HttpStatus.ok) {
        throw AppUpdateException(
          'Could not check for updates (${response.statusCode}).',
        );
      }
      final body =
          await response.transform(utf8.decoder).join().timeout(networkTimeout);
      final decoded = jsonDecode(body);
      if (decoded is! Map) {
        throw const AppUpdateException('Unexpected update response.');
      }
      return AppUpdateInfo.fromJson(Map<String, dynamic>.from(decoded));
    } on AppUpdateException {
      rethrow;
    } catch (error) {
      throw AppUpdateException('Could not check for updates: $error');
    } finally {
      client.close(force: true);
    }
  }

  /// Returns update info when the published build is newer than the
  /// installed one, or null when already up to date.
  Future<AppUpdateInfo?> checkForUpdate() async {
    final info = await fetchLatestUpdate();
    final current = await currentVersionCode();
    return info.versionCode > current ? info : null;
  }

  /// The version code whose release was last shown by the automatic launch
  /// check; null when none was recorded yet.
  Future<int?> lastAutoShownVersionCode() async {
    try {
      final prefs = await _preferences;
      return prefs.getInt(lastAutoShownVersionKey);
    } catch (_) {
      return null;
    }
  }

  /// Remembers that [code] was auto-shown so later launches never re-open it.
  Future<void> markUpdateAutoShown(int code) async {
    if (code <= 0) return;
    try {
      final prefs = await _preferences;
      await prefs.setInt(lastAutoShownVersionKey, code);
    } catch (_) {
      // Best-effort persistence: a failed write must not interrupt launch.
    }
  }

  /// Downloads the new APK to one fixed temp file, verifying size and
  /// SHA-256 against [info] before remembering and returning it. A guard
  /// rejects overlapping downloads so the shared file cannot be truncated.
  Future<File> downloadUpdate(
    AppUpdateInfo info, {
    void Function(double? progress)? onProgress,
  }) async {
    if (_downloadInProgress) {
      throw const AppUpdateException(
        'A download is already in progress. Please wait for it to finish.',
      );
    }
    _downloadInProgress = true;
    final client = _httpClientFactory();
    File? output;
    IOSink? sink;
    try {
      final dir = await _temporaryDirectory();
      // The temp cache directory can be cleared while the app is away, so
      // recreate it and drop stale sonora-update files before a new download.
      await dir.create(recursive: true);
      try {
        await for (final entity in dir.list()) {
          if (entity is File &&
              entity.path.split('/').last.startsWith('sonora-update')) {
            try {
              await entity.delete();
            } catch (_) {
              // Best-effort cleanup of stale partial downloads.
            }
          }
        }
      } catch (_) {
        // Listing is best-effort; the download below reports real errors.
      }
      output = File('${dir.path}/$updateFileName');
      final request =
          await client.getUrl(Uri.parse(sonoraApkUrl)).timeout(networkTimeout);
      request.headers.set(HttpHeaders.userAgentHeader, 'Sonora/1.0.0');
      final response = await request.close().timeout(networkTimeout);
      if (response.statusCode != HttpStatus.ok) {
        throw AppUpdateException('Download failed (${response.statusCode}).');
      }
      final declared = response.contentLength;
      sink = output.openWrite();
      var received = 0;
      var lastPercent = -1;
      await for (final chunk in response) {
        sink.add(chunk);
        received += chunk.length;
        if (declared > 0) {
          final percent = (received * 100 ~/ declared).clamp(0, 100);
          if (percent != lastPercent) {
            lastPercent = percent;
            onProgress?.call(percent / 100);
          }
        } else {
          onProgress?.call(null);
        }
      }
      await sink.flush();
      await sink.close();
      sink = null;
      if (received == 0 ||
          (info.size > 0 && received != info.size) ||
          (declared > 0 && received != declared)) {
        throw const AppUpdateException('Download was incomplete.');
      }
      if (!await _verifyFile(output, info)) {
        throw const AppUpdateException('Downloaded file failed verification.');
      }
      final prefs = await _preferences;
      await prefs.setString(downloadedPathKey, output.path);
      await prefs.setInt(downloadedVersionKey, info.versionCode);
      return output;
    } catch (error) {
      await sink?.close();
      try {
        await output?.delete();
      } catch (_) {
        // Best-effort cleanup of a partial file.
      }
      if (error is AppUpdateException) rethrow;
      throw AppUpdateException('Update download failed: $error');
    } finally {
      client.close(force: true);
      _downloadInProgress = false;
    }
  }

  /// Opens the system installer for a verified downloaded APK. The native
  /// side re-verifies package, version, and signing certificate first.
  /// Returns false on any installer failure so the UI can show a visible
  /// "Install again" action instead of silently doing nothing.
  Future<bool> installUpdate(File apk) async {
    try {
      final ok = await _installerChannel.invokeMethod<bool>(
        'installApk',
        <String, String>{'path': apk.path},
      );
      return ok == true;
    } catch (_) {
      return false;
    }
  }
}
