import 'dart:convert';

enum AudioFormat { mp3, m4a, wav, flac, aac, opus }

extension AudioFormatInfo on AudioFormat {
  String get label => switch (this) {
        AudioFormat.mp3 => 'MP3',
        AudioFormat.m4a => 'M4A',
        AudioFormat.wav => 'WAV',
        AudioFormat.flac => 'FLAC',
        AudioFormat.aac => 'AAC',
        AudioFormat.opus => 'OPUS',
      };

  String get extension => name;

  String get mimeType => switch (this) {
        AudioFormat.mp3 => 'audio/mpeg',
        AudioFormat.m4a => 'audio/mp4',
        AudioFormat.wav => 'audio/wav',
        AudioFormat.flac => 'audio/flac',
        AudioFormat.aac => 'audio/aac',
        AudioFormat.opus => 'audio/opus',
      };

  bool get usesBitrate => switch (this) {
        AudioFormat.wav || AudioFormat.flac => false,
        _ => true,
      };

  int get defaultBitrate => switch (this) {
        AudioFormat.opus => 192,
        _ => 320,
      };
}

const List<int> supportedBitrates = <int>[128, 192, 256, 320];

const List<String> supportedInputExtensions = <String>[
  'mp3',
  'm4a',
  'wav',
  'flac',
  'aac',
  'opus',
  'ogg',
  'mp4',
  'mkv',
  'webm',
  'mov',
  'avi',
  '3gp',
];

AudioFormat audioFormatFromName(
  String? value, {
  AudioFormat fallback = AudioFormat.mp3,
}) {
  if (value == null) return fallback;
  for (final format in AudioFormat.values) {
    if (format.name == value) return format;
  }
  return fallback;
}

AudioFormat? audioFormatFromExtension(String extension) {
  final normalized = extension.toLowerCase().replaceFirst('.', '');
  for (final format in AudioFormat.values) {
    if (format.extension == normalized) return format;
  }
  if (normalized == 'ogg') return AudioFormat.opus;
  return null;
}

enum UrlKind { youtubeVideo, youtubeShorts, youtuBe, directMedia, otherWeb }

class UrlValidation {
  const UrlValidation({
    required this.isValid,
    this.kind,
    this.error,
    this.normalizedUrl,
  });

  final bool isValid;
  final UrlKind? kind;
  final String? error;
  final String? normalizedUrl;

  bool get isYoutube =>
      kind == UrlKind.youtubeVideo ||
      kind == UrlKind.youtubeShorts ||
      kind == UrlKind.youtuBe;

  bool get isDirectMedia => kind == UrlKind.directMedia;
}

enum TaskAction { download, convert }

enum TaskStatus { queued, running, completed, failed, canceled }

class TaskRecord {
  const TaskRecord({
    required this.id,
    required this.action,
    required this.source,
    required this.title,
    required this.format,
    required this.bitrate,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    this.inputLabel,
    this.artist,
    this.progress = 0,
    this.outputPath,
    this.sizeBytes = 0,
    this.durationMs = 0,
    this.thumbnail,
    this.errorCode,
    this.errorMessage,
    this.diagnostics,
    this.attempt = 1,
    this.parentId,
    this.contentUri,
  });

  final String id;
  final TaskAction action;
  final String source;
  final String? inputLabel;
  final String title;
  final String? artist;
  final AudioFormat format;
  final int bitrate;
  final TaskStatus status;
  final double progress;
  final String? outputPath;
  final int sizeBytes;
  final int durationMs;
  final String? thumbnail;
  final String? errorCode;
  final String? errorMessage;
  final String? diagnostics;
  final DateTime createdAt;
  final DateTime updatedAt;
  final int attempt;
  final String? parentId;
  final String? contentUri;

  bool get isActive =>
      status == TaskStatus.queued || status == TaskStatus.running;

  bool get isCompleted => status == TaskStatus.completed;

  String get dedupeKey => '${action.name}|$source|${format.name}|$bitrate';

  TaskRecord copyWith({
    String? title,
    String? artist,
    TaskStatus? status,
    double? progress,
    String? outputPath,
    int? sizeBytes,
    int? durationMs,
    String? thumbnail,
    String? errorCode,
    String? errorMessage,
    String? diagnostics,
    DateTime? updatedAt,
    int? attempt,
    String? parentId,
    String? contentUri,
  }) {
    return TaskRecord(
      id: id,
      action: action,
      source: source,
      inputLabel: inputLabel,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      format: format,
      bitrate: bitrate,
      status: status ?? this.status,
      progress: progress ?? this.progress,
      outputPath: outputPath ?? this.outputPath,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      durationMs: durationMs ?? this.durationMs,
      thumbnail: thumbnail ?? this.thumbnail,
      errorCode: errorCode ?? this.errorCode,
      errorMessage: errorMessage ?? this.errorMessage,
      diagnostics: diagnostics ?? this.diagnostics,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      attempt: attempt ?? this.attempt,
      parentId: parentId ?? this.parentId,
      contentUri: contentUri ?? this.contentUri,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'action': action.name,
        'source': source,
        'inputLabel': inputLabel,
        'title': title,
        'artist': artist,
        'format': format.name,
        'bitrate': bitrate,
        'status': status.name,
        'progress': progress,
        'outputPath': outputPath,
        'sizeBytes': sizeBytes,
        'durationMs': durationMs,
        'thumbnail': thumbnail,
        'errorCode': errorCode,
        'errorMessage': errorMessage,
        'diagnostics': diagnostics,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'attempt': attempt,
        'parentId': parentId,
        'contentUri': contentUri,
      };

  factory TaskRecord.fromJson(Map<String, dynamic> json) {
    return TaskRecord(
      id: _string(json['id'], fallback: ''),
      action: _enumByName(
        TaskAction.values,
        json['action'],
        TaskAction.download,
      ),
      source: _string(json['source']),
      inputLabel: _nullableString(json['inputLabel']),
      title: _string(json['title'], fallback: 'Untitled'),
      artist: _nullableString(json['artist']),
      format: audioFormatFromName(_nullableString(json['format'])),
      bitrate: _int(json['bitrate'], 320),
      status: _enumByName(
        TaskStatus.values,
        json['status'],
        TaskStatus.failed,
      ),
      progress: _double(json['progress']),
      outputPath: _nullableString(json['outputPath']),
      sizeBytes: _int(json['sizeBytes']),
      durationMs: _int(json['durationMs']),
      thumbnail: _nullableString(json['thumbnail']),
      errorCode: _nullableString(json['errorCode']),
      errorMessage: _nullableString(json['errorMessage']),
      diagnostics: _nullableString(json['diagnostics']),
      createdAt: _date(json['createdAt']),
      updatedAt: _date(json['updatedAt']),
      attempt: _int(json['attempt'], 1),
      parentId: _nullableString(json['parentId']),
      contentUri: _nullableString(json['contentUri']),
    );
  }
}

class LibraryTrack {
  const LibraryTrack({
    required this.id,
    required this.filePath,
    required this.fileName,
    required this.title,
    required this.artist,
    required this.addedAt,
    required this.format,
    required this.sizeBytes,
    this.durationMs = 0,
    this.artworkPath,
    this.sourceUrl,
    this.contentUri,
    this.publicLocation = '',
    this.thumbnailUrl,
    this.streamUrl,
  });

  final String id;
  final String filePath;
  final String fileName;
  final String title;
  final String artist;
  final int durationMs;
  final String? artworkPath;
  final DateTime addedAt;
  final AudioFormat format;
  final int sizeBytes;
  final String? sourceUrl;
  final String? contentUri;

  /// Plain-language label for the optional public copy, for example
  /// "Phone Music folder" or "Custom folder (My Music)".
  final String publicLocation;

  /// YouTube thumbnail URL (cover art) for this track, if available.
  final String? thumbnailUrl;

  /// Transient http(s) stream URL for online previews (Audius Discover).
  /// Null for downloaded library files, which play from [filePath] instead.
  /// Not restored by the library scan — online previews are not library items.
  final String? streamUrl;

  String get durationLabel => formatDuration(durationMs);
  String get sizeLabel => formatBytes(sizeBytes);

  LibraryTrack copyWith({
    String? id,
    String? filePath,
    String? fileName,
    String? title,
    String? artist,
    int? durationMs,
    String? artworkPath,
    String? contentUri,
    int? sizeBytes,
    String? sourceUrl,
    String? publicLocation,
    String? thumbnailUrl,
    String? streamUrl,
  }) {
    return LibraryTrack(
      id: id ?? this.id,
      filePath: filePath ?? this.filePath,
      fileName: fileName ?? this.fileName,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      durationMs: durationMs ?? this.durationMs,
      artworkPath: artworkPath ?? this.artworkPath,
      addedAt: addedAt,
      format: format,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      sourceUrl: sourceUrl ?? this.sourceUrl,
      contentUri: contentUri ?? this.contentUri,
      publicLocation: publicLocation ?? this.publicLocation,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
      streamUrl: streamUrl ?? this.streamUrl,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'filePath': filePath,
        'fileName': fileName,
        'title': title,
        'artist': artist,
        'durationMs': durationMs,
        'artworkPath': artworkPath,
        'addedAt': addedAt.toIso8601String(),
        'format': format.name,
        'sizeBytes': sizeBytes,
        'sourceUrl': sourceUrl,
        'contentUri': contentUri,
        'publicLocation': publicLocation,
        'thumbnailUrl': thumbnailUrl,
        'streamUrl': streamUrl,
      };

  factory LibraryTrack.fromJson(Map<String, dynamic> json) {
    return LibraryTrack(
      id: _string(json['id']),
      filePath: _string(json['filePath']),
      fileName: _string(json['fileName']),
      title: _string(json['title'], fallback: 'Untitled'),
      artist: _string(json['artist'], fallback: 'Unknown artist'),
      durationMs: _int(json['durationMs']),
      artworkPath: _nullableString(json['artworkPath']),
      addedAt: _date(json['addedAt']),
      format: audioFormatFromName(_nullableString(json['format'])),
      sizeBytes: _int(json['sizeBytes']),
      sourceUrl: _nullableString(json['sourceUrl']),
      contentUri: _nullableString(json['contentUri']),
      publicLocation: _string(json['publicLocation']),
      thumbnailUrl: _nullableString(json['thumbnailUrl']),
      streamUrl: _nullableString(json['streamUrl']),
    );
  }
}

class VideoInfoModel {
  const VideoInfoModel({
    required this.title,
    required this.uploader,
    required this.webpageUrl,
    this.thumbnail,
    this.durationSeconds = 0,
    this.channel,
    this.artist,
  });

  final String title;

  /// Uploader/channel as reported by the engine. Kept for backwards
  /// compatibility with cached previews; [displayArtist] is preferred in UI.
  final String uploader;
  final String webpageUrl;
  final String? thumbnail;
  final int durationSeconds;

  /// Explicit `channel` metadata, when the payload provided it.
  final String? channel;

  /// Explicit `artist`/`creator` metadata, when the payload provided it.
  final String? artist;

  String get durationLabel => formatDuration(durationSeconds * 1000);

  /// Best-effort real artist for display. For covers the original artist often
  /// is not in the metadata; we never invent one — the download form's artist
  /// field stays editable so the user can correct it.
  String get displayArtist => inferVideoArtist(
        title: title,
        artist: artist,
        channel: channel,
        uploader: uploader,
      );

  factory VideoInfoModel.fromMap(Map<dynamic, dynamic> map, {String? fallbackUrl}) {
    final webpageUrl = _string(map['webpageUrl'], fallback: fallbackUrl ?? '');
    return VideoInfoModel(
      title: _string(
        map['title'],
        fallback: _string(map['fulltitle'], fallback: 'Untitled'),
      ),
      uploader: _firstNonEmpty(map['uploader'], map['channel']) ??
          'Unknown channel',
      webpageUrl: webpageUrl,
      thumbnail: _nullableString(map['thumbnail']) ??
          youtubeThumbnailUrl(webpageUrl),
      durationSeconds: _int(map['durationSeconds']),
      channel: _firstNonEmpty(map['channel'], map['uploader']),
      artist: _firstNonEmpty(map['artist'], map['creator'], _joined(map['creators'])),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'title': title,
        'uploader': uploader,
        'webpageUrl': webpageUrl,
        'thumbnail': thumbnail,
        'durationSeconds': durationSeconds,
        'channel': channel,
        'artist': artist,
      };

  factory VideoInfoModel.fromJson(Map<String, dynamic> json) {
    final webpageUrl = _string(json['webpageUrl']);
    return VideoInfoModel(
      title: _string(json['title'], fallback: 'Untitled'),
      uploader: _string(json['uploader'], fallback: 'Unknown channel'),
      webpageUrl: webpageUrl,
      thumbnail: _nullableString(json['thumbnail']) ??
          youtubeThumbnailUrl(webpageUrl),
      durationSeconds: _int(json['durationSeconds']),
      channel: _nullableString(json['channel']),
      artist: _nullableString(json['artist']),
    );
  }
}

/// Extra phases let the progress UI show the small steps around a download.
/// They are mapped to ordered steps by [downloadStepIndex].
enum ProgressPhase {
  idle,
  searching,
  fetching,
  downloading,
  converting,
  finishing,
  saving,
  done,
}

/// Ordered, user-facing steps of a YouTube download. Shown as a checklist by
/// the progress card so the user can see the app is making progress.
const List<String> downloadSteps = <String>[
  'Searching',
  'Fetching video info',
  'Downloading & extracting audio',
  'Converting',
  'Adding lyrics, cover & tags',
  'Saving',
];

/// Maps an engine phase to the index of the current step in [downloadSteps].
/// `-1` means the phase is not a download step; `downloadSteps.length` means
/// every step is complete. Kept pure so the mapping can be unit tested.
int downloadStepIndex(ProgressPhase phase) => switch (phase) {
      ProgressPhase.idle => -1,
      ProgressPhase.searching => 0,
      ProgressPhase.fetching => 1,
      ProgressPhase.downloading => 2,
      ProgressPhase.converting => 3,
      ProgressPhase.finishing => 4,
      ProgressPhase.saving => 5,
      ProgressPhase.done => downloadSteps.length,
    };

class OperationProgress {
  const OperationProgress({
    required this.phase,
    required this.fraction,
    this.line,
    this.etaSeconds,
  });

  final ProgressPhase phase;
  final double fraction;
  final String? line;
  final int? etaSeconds;

  int get percent => (fraction.clamp(0, 1) * 100).round();
}

/// Where Sonora puts an extra public copy of each finished track.
///
/// The canonical library copy always stays in the app-private library; this
/// only controls the optional copy the user can see in Files or another app.
enum SaveDestination { phoneMusic, downloads, appOnly, customFolder }

extension SaveDestinationInfo on SaveDestination {
  String get title => switch (this) {
        SaveDestination.phoneMusic => 'Phone Music folder',
        SaveDestination.downloads => 'Downloads folder',
        SaveDestination.appOnly => 'Sonora library only',
        SaveDestination.customFolder => 'Custom folder',
      };

  String get description => switch (this) {
        SaveDestination.phoneMusic =>
          'Music/Sonora — visible in the Files app',
        SaveDestination.downloads =>
          'Download/Sonora — visible in the Files app',
        SaveDestination.appOnly => 'Inside the app, not in Files',
        SaveDestination.customFolder => 'Choose any folder you can write to',
      };

  /// Plain label stored on a track and shown in File info.
  String locationLabel({String? customFolderName}) {
    if (this != SaveDestination.customFolder) return title;
    final name = (customFolderName ?? '').trim();
    return name.isEmpty ? title : '$title ($name)';
  }
}

/// Top-level alias kept next to [planSave] so routing and labelling live
/// together for tests.
String publicLocationLabel(
  SaveDestination destination, {
  String? customFolderName,
}) =>
    destination.locationLabel(customFolderName: customFolderName);

SaveDestination saveDestinationFromName(String? value) {
  for (final destination in SaveDestination.values) {
    if (destination.name == value) return destination;
  }
  return SaveDestination.phoneMusic;
}

enum SaveKind { mediaStoreAudio, mediaStoreDownloads, tree, none }

/// Pure routing decision for a finished track. No platform calls happen here,
/// so the destination rules can be unit tested.
class SavePlan {
  const SavePlan({
    required this.kind,
    this.relativePath = '',
    this.collection = '',
    this.treeUri = '',
  });

  final SaveKind kind;

  /// MediaStore RELATIVE_PATH, for example "Music/Sonora".
  final String relativePath;

  /// "audio" or "downloads" for the native MediaStore handler.
  final String collection;

  /// SAF tree URI for [SaveKind.tree].
  final String treeUri;

  bool get savesCopy => kind != SaveKind.none;
}

const SavePlan phoneMusicPlan = SavePlan(
  kind: SaveKind.mediaStoreAudio,
  relativePath: 'Music/Sonora',
  collection: 'audio',
);

const SavePlan downloadsPlan = SavePlan(
  kind: SaveKind.mediaStoreDownloads,
  relativePath: 'Download/Sonora',
  collection: 'downloads',
);

/// Chooses how to save the public copy.
///
/// A custom folder without a persisted tree URI falls back to Phone Music so
/// the user still gets a file; the UI prevents this state, but stored settings
/// from an interrupted pick could still reach it.
SavePlan planSave(
  SaveDestination destination, {
  String? customFolderUri,
}) {
  switch (destination) {
    case SaveDestination.phoneMusic:
      return phoneMusicPlan;
    case SaveDestination.downloads:
      return downloadsPlan;
    case SaveDestination.customFolder:
      final uri = (customFolderUri ?? '').trim();
      if (uri.isEmpty) return phoneMusicPlan;
      return SavePlan(kind: SaveKind.tree, treeUri: uri);
    case SaveDestination.appOnly:
      return const SavePlan(kind: SaveKind.none);
  }
}

/// Resolves the plain location shown for a track, including tracks saved
/// before [LibraryTrack.publicLocation] existed.
String resolvePublicLocation(LibraryTrack track) {
  final stored = track.publicLocation.trim();
  if (stored.isNotEmpty) return stored;
  final uri = (track.contentUri ?? '').trim();
  if (uri.isEmpty) return 'Sonora library';
  if (uri.contains('/downloads')) return 'Downloads folder';
  if (uri.contains('/audio')) return 'Phone Music folder';
  if (uri.startsWith('content://') &&
      (uri.contains('/tree/') || uri.contains('/document/'))) {
    return 'Custom folder';
  }
  return 'Sonora library';
}

/// Derives a friendly folder name from a SAF tree URI such as
/// `content://com.android.externalstorage.documents/tree/primary%3AMusic%2FSonora`.
String customFolderNameFromUri(String? uri) {
  final raw = (uri ?? '').trim();
  if (raw.isEmpty) return '';
  try {
    final segments = Uri.parse(raw).pathSegments.where((s) => s.isNotEmpty);
    if (segments.isEmpty) return '';
    var last = segments.last;
    final colon = last.lastIndexOf(':');
    if (colon >= 0 && colon < last.length - 1) {
      last = last.substring(colon + 1);
    }
    final parts = last.split('/').where((s) => s.trim().isNotEmpty);
    if (parts.isEmpty) return '';
    return parts.last.trim();
  } catch (_) {
    return '';
  }
}

/// One plain sentence for the Downloader helper footer.
String saveDestinationFooter(
  SaveDestination destination, {
  String? customFolderName,
}) {
  switch (destination) {
    case SaveDestination.phoneMusic:
      return 'Audio is converted on-device, saved to Sonora, and copied to '
          'your Phone Music folder (Music/Sonora).';
    case SaveDestination.downloads:
      return 'Audio is converted on-device, saved to Sonora, and copied to '
          'your Downloads folder (Download/Sonora).';
    case SaveDestination.appOnly:
      return 'Audio is converted on-device and kept in the Sonora library '
          'only — not in Files.';
    case SaveDestination.customFolder:
      final name = (customFolderName ?? '').trim();
      return name.isEmpty
          ? 'Audio is converted on-device and saved to Sonora. Choose a '
              'custom folder in Settings to copy it there.'
          : 'Audio is converted on-device, saved to Sonora, and copied to '
              'your custom folder ($name).';
  }
}

/// Visual theme chosen in Settings → Appearance. Dark is the default
/// Sonora look; Aki adds the photo background with pink overlay.
enum AppThemeMode { dark, aki }

AppThemeMode appThemeModeFromName(
  String? value, {
  AppThemeMode fallback = AppThemeMode.dark,
}) {
  if (value == null) return fallback;
  for (final mode in AppThemeMode.values) {
    if (mode.name == value) return mode;
  }
  return fallback;
}

class AppSettings {
  const AppSettings({
    this.defaultFormat = AudioFormat.mp3,
    this.defaultBitrate = 320,
    this.saveDestination = SaveDestination.phoneMusic,
    this.customFolderUri = '',
    this.customFolderName = '',
    this.themeMode = AppThemeMode.dark,
  });

  final AudioFormat defaultFormat;
  final int defaultBitrate;
  final SaveDestination saveDestination;
  final String customFolderUri;
  final String customFolderName;
  final AppThemeMode themeMode;

  AppSettings copyWith({
    AudioFormat? defaultFormat,
    int? defaultBitrate,
    SaveDestination? saveDestination,
    String? customFolderUri,
    String? customFolderName,
    AppThemeMode? themeMode,
  }) {
    return AppSettings(
      defaultFormat: defaultFormat ?? this.defaultFormat,
      defaultBitrate: defaultBitrate ?? this.defaultBitrate,
      saveDestination: saveDestination ?? this.saveDestination,
      customFolderUri: customFolderUri ?? this.customFolderUri,
      customFolderName: customFolderName ?? this.customFolderName,
      themeMode: themeMode ?? this.themeMode,
    );
  }
}

class DiagnosticEntry {
  const DiagnosticEntry({
    required this.timestamp,
    required this.channel,
    required this.method,
    required this.message,
    this.code,
    this.details,
  });

  final DateTime timestamp;
  final String channel;
  final String method;
  final String? code;
  final String message;
  final String? details;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'timestamp': timestamp.toIso8601String(),
        'channel': channel,
        'method': method,
        'code': code,
        'message': message,
        'details': details,
      };

  factory DiagnosticEntry.fromJson(Map<String, dynamic> json) {
    return DiagnosticEntry(
      timestamp: _date(json['timestamp']),
      channel: _string(json['channel'], fallback: 'unknown'),
      method: _string(json['method'], fallback: 'unknown'),
      code: _nullableString(json['code']),
      message: _string(json['message']),
      details: _nullableString(json['details']),
    );
  }

  String get displayTime {
    final local = timestamp.toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
  }
}

class EngineInfo {
  const EngineInfo({
    required this.ready,
    required this.version,
    this.python,
  });

  final bool ready;
  final String version;
  final String? python;
}

class DownloadResult {
  const DownloadResult({
    required this.track,
    this.publicUri,
    this.warnings = const <String>[],
    this.taskId,
  });

  final LibraryTrack track;
  final String? publicUri;
  final List<String> warnings;
  final String? taskId;
}

class ConversionResult {
  const ConversionResult({
    required this.track,
    this.publicUri,
    this.warnings = const <String>[],
    this.taskId,
  });

  final LibraryTrack track;
  final String? publicUri;
  final List<String> warnings;
  final String? taskId;
}

class PickedMediaFile {
  const PickedMediaFile({
    required this.name,
    required this.path,
    required this.sizeBytes,
    required this.extension,
  });

  final String name;
  final String path;
  final int sizeBytes;
  final String extension;

  String get sizeLabel => formatBytes(sizeBytes);
}

class ConversionOutput {
  const ConversionOutput({
    required this.path,
    required this.sizeBytes,
    required this.durationMs,
  });

  final String path;
  final int sizeBytes;
  final int durationMs;
}

class SonoraException implements Exception {
  const SonoraException(
    this.code,
    this.message, {
    this.details,
    this.canceled = false,
  });

  final String code;
  final String message;
  final String? details;
  final bool canceled;

  @override
  String toString() => 'SonoraException($code): $message';
}

String formatDuration(int milliseconds) {
  if (milliseconds <= 0) return '0:00';
  final totalSeconds = (milliseconds / 1000).round();
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  final two = seconds.toString().padLeft(2, '0');
  if (hours > 0) {
    return '$hours:${minutes.toString().padLeft(2, '0')}:$two';
  }
  return '$minutes:$two';
}

String formatBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  const units = <String>['B', 'KB', 'MB', 'GB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  final digits = value >= 100 || unit == 0 ? 0 : 1;
  return '${value.toStringAsFixed(digits)} ${units[unit]}';
}

String sanitizeFileName(String input, {String fallback = 'sonora_audio'}) {
  final cleaned = input
      .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), '_')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .replaceAll(RegExp(r'^\.+'), '')
      .replaceAll(RegExp(r'\.+$'), '');
  if (cleaned.isEmpty) return fallback;
  return cleaned.length <= 90 ? cleaned : cleaned.substring(0, 90).trim();
}

String jsonEncodePretty(Object? value) {
  const encoder = JsonEncoder.withIndent('  ');
  return encoder.convert(value);
}

/// Picks a plain 11-character YouTube video id from a bare id or a watch,
/// Shorts, youtu.be, embed or music URL. Returns null when nothing matches.
String? extractVideoId(String? input) {
  final value = (input ?? '').trim();
  if (value.isEmpty) return null;
  final valid = RegExp(r'^[A-Za-z0-9_-]{11}$');
  final urlId = RegExp(r'^[A-Za-z0-9_-]+$');
  if (valid.hasMatch(value)) return value;
  try {
    final uri = Uri.parse(value);
    final host = uri.host.toLowerCase().replaceFirst('www.', '');
    if (host == 'youtu.be') {
      final segments = uri.pathSegments;
      if (segments.isNotEmpty && urlId.hasMatch(segments.first)) {
        return segments.first;
      }
    }
    if (host == 'youtube.com' ||
        host == 'm.youtube.com' ||
        host == 'music.youtube.com') {
      final v = uri.queryParameters['v'];
      if (v != null && urlId.hasMatch(v)) return v;
      final segments = uri.pathSegments;
      for (final marker in <String>['shorts', 'embed', 'v']) {
        final index = segments.indexOf(marker);
        if (index >= 0 && index + 1 < segments.length) {
          final id = segments[index + 1];
          if (urlId.hasMatch(id)) return id;
        }
      }
    }
  } catch (_) {
    // Not a parseable URL.
  }
  return null;
}

/// Builds a YouTube cover URL from a video id or URL. Returns null when the
/// input is not a recognizable YouTube link.
String? youtubeThumbnailUrl(String? urlOrId) {
  final id = extractVideoId(urlOrId);
  if (id == null) return null;
  return 'https://i.ytimg.com/vi/$id/hqdefault.jpg';
}

/// Best-effort real-artist inference.
///
/// Priority: explicit artist/creator metadata, then a clean `Artist - Title`
/// title prefix, then the channel/uploader. Cover credits in the title are
/// removed before splitting so the cover uploader is never mistaken for the
/// original artist; if nothing reliable is left we fall back to the channel
/// and let the user fix it in the download form.
String inferVideoArtist({
  required String title,
  String? artist,
  String? channel,
  String? uploader,
}) {
  final explicit = _firstNonEmpty(artist);
  if (explicit != null) {
    final cleaned = _cleanArtist(explicit);
    if (cleaned.isNotEmpty) return cleaned;
  }

  final prefix = _splitArtistTitle(_stripCoverNoise(title));
  if (prefix != null) {
    final cleaned = _cleanArtist(prefix);
    if (cleaned.isNotEmpty && cleaned.length <= 40) return cleaned;
  }

  final fallback = _firstNonEmpty(channel, uploader);
  if (fallback != null) {
    final cleaned = _cleanArtist(fallback);
    if (cleaned.isNotEmpty) return cleaned;
  }
  return 'Unknown artist';
}

final RegExp _coverNoisePattern = RegExp(
  r'[\(\[][^)\]]*\b(cover|karaoke|instrumental|tribute)\b[^)\]]*[\)\]]'
  r'|\|\s*cover\b.*$',
  caseSensitive: false,
);

String _stripCoverNoise(String title) =>
    title.replaceAll(_coverNoisePattern, ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

String? _splitArtistTitle(String title) {
  final match = RegExp(r'\s+[-–—]\s+').firstMatch(title);
  if (match == null) return null;
  final left = title.substring(0, match.start).trim();
  final right = title.substring(match.end).trim();
  if (left.isEmpty || right.isEmpty) return null;
  return left;
}

String _cleanArtist(String value) {
  var cleaned = value.trim();
  // "Adele - Topic" and "Adele VEVO" are auto-generated uploader names.
  cleaned = cleaned.replaceAll(RegExp(r'\s*[-–—]?\s*topic\s*$', caseSensitive: false), '');
  cleaned = cleaned.replaceAll(RegExp(r'\s*vevo\s*$', caseSensitive: false), '');
  cleaned = cleaned.replaceAll(
    RegExp(r'\s*[\(\[][^)\]]*(official|music video|lyrics|visualizer|audio)[^)\]]*[\)\]]\s*$', caseSensitive: false),
    '',
  );
  return cleaned.replaceAll(RegExp(r'\s+'), ' ').trim();
}

String? _joined(Object? value) {
  if (value is! List) return _firstNonEmpty(value);
  final parts = value
      .whereType<String>()
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList(growable: false);
  return parts.isEmpty ? null : parts.join(', ');
}

String? _firstNonEmpty(Object? a, [Object? b, Object? c]) {
  for (final value in <Object?>[a, b, c]) {
    if (value is String && value.trim().isNotEmpty) return value.trim();
  }
  return null;
}

T _enumByName<T extends Enum>(List<T> values, Object? name, T fallback) {
  for (final value in values) {
    if (value.name == name) return value;
  }
  return fallback;
}

String _string(Object? value, {String fallback = ''}) {
  if (value is String && value.isNotEmpty) return value;
  return fallback;
}

String? _nullableString(Object? value) {
  if (value is String && value.isNotEmpty) return value;
  return null;
}

int _int(Object? value, [int fallback = 0]) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? fallback;
  return fallback;
}

double _double(Object? value, [double fallback = 0]) {
  if (value is double) return value;
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value) ?? fallback;
  return fallback;
}

DateTime _date(Object? value) {
  if (value is String) {
    return DateTime.tryParse(value) ?? DateTime.fromMillisecondsSinceEpoch(0);
  }
  return DateTime.fromMillisecondsSinceEpoch(0);
}
