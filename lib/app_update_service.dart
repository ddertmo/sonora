import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

/// In-app updater for Sonora, ported from OC Console Android: the CI build
/// publishes `version.json` next to the APK in the rolling `apk-latest`
/// release. The app compares `version_code` (the CI run number) with the
/// installed build, downloads the new APK with progress, verifies size and
/// SHA-256, and hands it to the system installer (which additionally
/// verifies package name, version, and signing certificate natively).
const String sonoraVersionUrl =
    'https://github.com/ddertmo/sonora/releases/download/apk-latest/version.json';
const String sonoraApkUrl =
    'https://github.com/ddertmo/sonora/releases/download/apk-latest/Sonora-latest.apk';

const MethodChannel _installerChannel = MethodChannel('sonora/installer');

class AppUpdateInfo {
  const AppUpdateInfo({
    required this.versionName,
    required this.versionCode,
    required this.sha256,
    required this.size,
  });

  final String versionName;
  final int versionCode;
  final String sha256;
  final int size;

  factory AppUpdateInfo.fromJson(Map<String, dynamic> json) {
    return AppUpdateInfo(
      versionName: json['version_name']?.toString() ?? '',
      versionCode: int.tryParse('${json['version_code'] ?? ''}') ?? 0,
      sha256: json['sha256']?.toString().toLowerCase() ?? '',
      size: json['size'] is num
          ? (json['size'] as num).toInt()
          : int.tryParse('${json['size'] ?? ''}') ?? 0,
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
  })  : _httpClientFactory = httpClientFactory ?? HttpClient.new,
        _temporaryDirectory = temporaryDirectory ?? getTemporaryDirectory;

  static const Duration networkTimeout = Duration(seconds: 20);

  final HttpClient Function() _httpClientFactory;
  final Future<Directory> Function() _temporaryDirectory;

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

  /// Returns update info when the published build is newer than the
  /// installed one, or null when already up to date.
  Future<AppUpdateInfo?> checkForUpdate() async {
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
      final info = AppUpdateInfo.fromJson(Map<String, dynamic>.from(decoded));
      final current = await currentVersionCode();
      return info.versionCode > current ? info : null;
    } on AppUpdateException {
      rethrow;
    } catch (error) {
      throw AppUpdateException('Could not check for updates: $error');
    } finally {
      client.close(force: true);
    }
  }

  /// Downloads the new APK to a temp file, verifying size and SHA-256
  /// against [info] before returning it.
  Future<File> downloadUpdate(
    AppUpdateInfo info, {
    void Function(double? progress)? onProgress,
  }) async {
    final client = _httpClientFactory();
    File? output;
    IOSink? sink;
    try {
      final dir = await _temporaryDirectory();
      // The temp cache directory is not guaranteed to exist (it can be
      // cleared while the app is away), and opening a file inside a
      // missing directory is exactly the PathNotFoundException users hit
      // on "Download and install". Recreate it, clear stale partial
      // downloads from earlier attempts, and write this attempt to its
      // own file so an overlapping retry can never truncate or delete
      // the file another attempt is verifying.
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
      output = File(
        '${dir.path}/sonora-update-${DateTime.now().microsecondsSinceEpoch}.apk',
      );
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
      if (!await output.exists()) {
        throw const AppUpdateException(
          'Downloaded update file is missing. Please try downloading again.',
        );
      }
      if (info.sha256.isNotEmpty) {
        final digest = await crypto.sha256.bind(output.openRead()).first;
        if (digest.toString() != info.sha256) {
          throw const AppUpdateException('Downloaded file failed verification.');
        }
      }
      return output;
    } catch (error) {
      await sink?.close();
      try {
        await output?.delete();
      } catch (_) {
        // Best-effort cleanup.
      }
      if (error is AppUpdateException) rethrow;
      throw AppUpdateException('Update download failed: $error');
    } finally {
      client.close(force: true);
    }
  }

  /// Opens the system installer for a verified downloaded APK. The native
  /// side re-verifies package, version, and signing certificate first.
  Future<bool> installUpdate(File apk) async {
    final ok = await _installerChannel.invokeMethod<bool>(
      'installApk',
      <String, String>{'path': apk.path},
    );
    return ok == true;
  }
}
