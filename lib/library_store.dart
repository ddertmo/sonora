import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'audio_metadata_service.dart';
import 'models.dart';
import 'naming.dart';

/// Outcome of [LibraryStore.renameTrack], used to surface non-fatal warnings.
class RenameOutcome {
  const RenameOutcome({
    required this.track,
    required this.collided,
    required this.tagsUpdated,
  });

  final LibraryTrack track;
  final bool collided;
  final bool tagsUpdated;
}

/// Canonical, app-private music library.
///
/// Files on disk are the source of truth. A small JSON sidecar in
/// SharedPreferences carries title/artist/duration/artwork metadata; entries
/// for missing files are discarded on every scan.
class LibraryStore extends ChangeNotifier {
  LibraryStore(
    this._prefs, {
    Directory? directory,
    AudioMetadataService? audioMetadata,
  })  : _injectedDirectory = directory,
        _audioMetadata = audioMetadata ?? AudioMetadataService();

  static const String storageKey = 'sonora_library_v1';
  static const String folderName = 'sonora_music';

  final SharedPreferences _prefs;
  final Directory? _injectedDirectory;
  final AudioMetadataService _audioMetadata;
  final List<LibraryTrack> _tracks = <LibraryTrack>[];
  final Map<String, Map<String, dynamic>> _metadata =
      <String, Map<String, dynamic>>{};
  Directory? _directory;

  List<LibraryTrack> get tracks => List<LibraryTrack>.unmodifiable(_tracks);

  String get libraryPath => _directory?.path ?? '';

  int get storageBytes =>
      _tracks.fold<int>(0, (total, track) => total + track.sizeBytes);

  LibraryTrack? byPath(String path) {
    for (final track in _tracks) {
      if (track.filePath == path) return track;
    }
    return null;
  }

  Future<void> load() async {
    final directory = _injectedDirectory ??
        Directory(
          '${(await getApplicationDocumentsDirectory()).path}/$folderName',
        );
    if (!directory.existsSync()) {
      await directory.create(recursive: true);
    }
    _directory = directory;

    _metadata
      ..clear()
      ..addAll(_readMetadata());

    await _scan();
    notifyListeners();
  }

  Future<void> refresh() async {
    if (_directory == null) {
      await load();
      return;
    }
    await _scan();
    notifyListeners();
  }

  /// Scans [folders] for audio files and imports any that are not already in
  /// the library. Files are copied into Sonora's library (originals left in
  /// place), so this can recover tracks after a reinstall when the public copy
  /// (e.g. Music/Sonora or Download/Sonora) is still on disk but the app's
  /// private library/index was wiped.
  ///
  /// Returns the number of newly imported tracks. Best-effort: unreadable
  /// folders/files are skipped.
  Future<int> importFromFolders(Iterable<Directory> folders) async {
    final directory = _directory;
    if (directory == null) {
      throw StateError('LibraryStore.load() must run before importFromFolders().');
    }
    var imported = 0;
    String sig(int size, String fileName) {
      final ext = _extensionOf(fileName);
      final base = sanitizeFileName(_stripExtension(fileName), fallback: fileName)
          .toLowerCase();
      return '$ext|$size|$base';
    }

    final known = <String>{
      for (final t in _tracks) sig(t.sizeBytes, t.fileName),
    };
    final knownNames = <String>{
      for (final t in _tracks) t.fileName.toLowerCase(),
    };

    for (final folder in folders) {
      if (!folder.existsSync()) continue;
      List<FileSystemEntity> entities;
      try {
        entities = await folder.list(followLinks: false).toList();
      } catch (_) {
        continue;
      }
      for (final entity in entities) {
        if (entity is! File) continue;
        final name = _baseName(entity.path);
        final ext = _extensionOf(name);
        final format = audioFormatFromExtension(ext);
        if (format == null) continue;
        // Never re-import from the library's own private directory.
        if (entity.parent.absolute.path == directory.absolute.path) continue;
        int size;
        try {
          size = await entity.length();
        } catch (_) {
          continue;
        }
        final s = sig(size, name);
        if (known.contains(s) || knownNames.contains(name.toLowerCase())) {
          continue;
        }
        try {
          final title = _stripExtension(name).replaceAll('_', ' ').trim();
          final track = await importFile(
            entity,
            title: title.isEmpty ? 'Imported track' : title,
            artist: 'Unknown artist',
            preferredName: name,
          );
          known.add(sig(track.sizeBytes, track.fileName));
          knownNames.add(track.fileName.toLowerCase());
          imported++;
        } catch (_) {
          // Best-effort: skip files that can't be read/copied.
        }
      }
    }
    return imported;
  }

  Future<LibraryTrack> importFile(
    File source, {
    required String title,
    String? artist,
    int durationMs = 0,
    String? sourceUrl,
    String? artworkPath,
    String? preferredName,
  }) async {
    final directory = _directory;
    if (directory == null) {
      throw StateError('LibraryStore.load() must run before importFile().');
    }
    if (!source.existsSync()) {
      throw FileSystemException('Source file does not exist.', source.path);
    }

    if (source.parent.absolute.path == directory.absolute.path) {
      final existing = _tracks.where((track) => track.filePath == source.path);
      if (existing.isNotEmpty) {
        final updated = existing.first.copyWith(
          title: title,
          artist: artist,
          durationMs: durationMs,
          sourceUrl: sourceUrl,
          artworkPath: artworkPath,
        );
        await _upsert(updated);
        return updated;
      }
    }

    final sourceName = _baseName(source.path);
    final ext = _extensionOf(preferredName ?? sourceName).ifEmpty(
      _extensionOf(sourceName).ifEmpty('mp3'),
    );
    final base = sanitizeFileName(
      _stripExtension(preferredName ?? title),
      fallback: 'sonora_audio',
    );
    final fileName = _uniqueName(base, ext);
    final destination = File('${directory.path}/$fileName');

    if (source.absolute.path != destination.absolute.path) {
      await source.copy(destination.path);
    }
    final size = await destination.length();
    final now = DateTime.now();
    final track = LibraryTrack(
      id: fileName,
      filePath: destination.path,
      fileName: fileName,
      title: title.trim().isEmpty ? base : title.trim(),
      artist: (artist?.trim().isNotEmpty ?? false) ? artist!.trim() : 'Unknown artist',
      durationMs: durationMs,
      artworkPath: artworkPath,
      addedAt: now,
      format: audioFormatFromExtension(ext) ?? AudioFormat.mp3,
      sizeBytes: size,
      sourceUrl: sourceUrl,
    );

    await _upsert(track);
    return track;
  }

  Future<void> updateTrack(
    LibraryTrack track, {
    String? title,
    String? artist,
    int? durationMs,
    String? contentUri,
    String? artworkPath,
    String? publicLocation,
    String? thumbnailUrl,
  }) async {
    final updated = track.copyWith(
      title: title,
      artist: artist,
      durationMs: durationMs,
      contentUri: contentUri,
      artworkPath: artworkPath,
      publicLocation: publicLocation,
      thumbnailUrl: thumbnailUrl,
    );
    await _upsert(updated);
  }

  String previewFileName(LibraryTrack track, String title) =>
      suggestedFileName(title, track.format.extension);

  /// Renames the canonical file, migrates the metadata key, updates embedded
  /// title/artist tags (best effort), and preserves artwork/contentUri.
  ///
  /// A name collision with a different track appends " (2)" and is reported
  /// through [RenameOutcome.collided].
  Future<RenameOutcome> renameTrack(
    LibraryTrack track, {
    required String title,
    String? artist,
  }) async {
    final directory = _directory;
    if (directory == null) {
      throw StateError('LibraryStore.load() must run before renameTrack().');
    }
    final index = _tracks.indexWhere((item) => item.id == track.id);
    if (index < 0) {
      throw StateError('That track is no longer in the library.');
    }

    final cleanTitle = title.trim().isEmpty ? track.title : title.trim();
    final cleanArtist = (artist?.trim().isNotEmpty ?? false)
        ? artist!.trim()
        : track.artist;
    final base = sanitizeFileName(cleanTitle, fallback: 'sonora_audio');
    final extension = _extensionOf(track.fileName).ifEmpty(
      track.format.extension,
    );
    var fileName = '$base.$extension';
    var collided = false;
    var counter = 2;
    while (fileName.toLowerCase() != track.fileName.toLowerCase() &&
        (File('${directory.path}/$fileName').existsSync() ||
            _tracks.any(
              (item) =>
                  item.id != track.id &&
                  item.fileName.toLowerCase() == fileName.toLowerCase(),
            ))) {
      fileName = '$base ($counter).$extension';
      counter++;
      collided = true;
    }

    final targetPath = '${directory.path}/$fileName';
    if (targetPath != track.filePath) {
      final source = File(track.filePath);
      if (!source.existsSync()) {
        throw FileSystemException('The track file is missing.', track.filePath);
      }
      await source.rename(targetPath);
    }

    final tagsUpdated = await _audioMetadata.writeTitleArtist(
      File(targetPath),
      title: cleanTitle,
      artist: cleanArtist,
    );

    var size = track.sizeBytes;
    try {
      size = await File(targetPath).length();
    } on FileSystemException {
      // Keep the last known size when the stat fails.
    }

    final updated = track.copyWith(
      id: fileName,
      fileName: fileName,
      filePath: targetPath,
      title: cleanTitle,
      artist: cleanArtist,
      sizeBytes: size,
    );

    final previous = _metadata.remove(track.fileName);
    _metadata[fileName] = <String, dynamic>{
      ...?previous,
      'title': updated.title,
      'artist': updated.artist,
      'durationMs': updated.durationMs,
      'artworkPath': updated.artworkPath,
      'addedAt': updated.addedAt.toIso8601String(),
      'sourceUrl': updated.sourceUrl,
      'contentUri': updated.contentUri,
      'publicLocation': updated.publicLocation,
    };
    _tracks[index] = updated;
    _sort();
    notifyListeners();
    await _persist();

    return RenameOutcome(
      track: updated,
      collided: collided,
      tagsUpdated: tagsUpdated,
    );
  }

  Future<void> deleteTrack(LibraryTrack track) async {
    final file = File(track.filePath);
    try {
      if (file.existsSync()) {
        await file.delete();
      }
    } on FileSystemException {
      // A missing file still gets removed from metadata.
    }
    _metadata.remove(track.fileName);
    _tracks.removeWhere((item) => item.id == track.id);
    notifyListeners();
    await _persist();
  }

  Future<void> _upsert(LibraryTrack track) async {
    final index = _tracks.indexWhere((item) => item.id == track.id);
    if (index >= 0) {
      _tracks[index] = track;
    } else {
      _tracks.insert(0, track);
    }
    _metadata[track.fileName] = <String, dynamic>{
      'title': track.title,
      'artist': track.artist,
      'durationMs': track.durationMs,
      'artworkPath': track.artworkPath,
      'addedAt': track.addedAt.toIso8601String(),
      'sourceUrl': track.sourceUrl,
      'contentUri': track.contentUri,
      'publicLocation': track.publicLocation,
      'thumbnailUrl': track.thumbnailUrl,
    };
    _sort();
    notifyListeners();
    await _persist();
  }

  Future<void> _scan() async {
    final directory = _directory;
    if (directory == null) return;

    final found = <String>{};
    final scanned = <LibraryTrack>[];
    var changed = false;

    await for (final entity in directory.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = _baseName(entity.path);
      final ext = _extensionOf(name);
      final format = audioFormatFromExtension(ext);
      if (format == null) continue;
      found.add(name);

      final meta = _metadata[name];
      if (meta == null) changed = true;
      final stat = await entity.stat();
      final addedAt = DateTime.tryParse(meta?['addedAt'] as String? ?? '') ??
          stat.modified;
      final track = LibraryTrack(
        id: name,
        filePath: entity.path,
        fileName: name,
        title: _nonEmpty(meta?['title'] as String?) ??
            _stripExtension(name).replaceAll('_', ' '),
        artist: _nonEmpty(meta?['artist'] as String?) ?? 'Unknown artist',
        durationMs: (meta?['durationMs'] as num?)?.toInt() ?? 0,
        artworkPath: _nonEmpty(meta?['artworkPath'] as String?),
        addedAt: addedAt,
        format: format,
        sizeBytes: stat.size,
        sourceUrl: _nonEmpty(meta?['sourceUrl'] as String?),
        contentUri: _nonEmpty(meta?['contentUri'] as String?),
        publicLocation: _nonEmpty(meta?['publicLocation'] as String?) ?? '',
        thumbnailUrl: _getNullableString(meta?['thumbnailUrl']),
      );
      scanned.add(track);
      _metadata[name] = <String, dynamic>{
        'title': track.title,
        'artist': track.artist,
        'durationMs': track.durationMs,
        'artworkPath': track.artworkPath,
        'addedAt': track.addedAt.toIso8601String(),
        'sourceUrl': track.sourceUrl,
        'contentUri': track.contentUri,
        'publicLocation': track.publicLocation,
        'thumbnailUrl': track.thumbnailUrl,
      };
    }

    final stale = _metadata.keys.where((name) => !found.contains(name)).toList();
    for (final name in stale) {
      _metadata.remove(name);
      changed = true;
    }

    _tracks
      ..clear()
      ..addAll(scanned);
    _sort();
    if (changed || stale.isNotEmpty) {
      await _persist();
    }
  }

  Map<String, Map<String, dynamic>> _readMetadata() {
    final raw = _prefs.getString(storageKey);
    if (raw == null || raw.isEmpty) {
      return <String, Map<String, dynamic>>{};
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final result = <String, Map<String, dynamic>>{};
        decoded.forEach((key, value) {
          if (value is Map) {
            result[key.toString()] = Map<String, dynamic>.from(value);
          }
        });
        return result;
      }
    } catch (_) {
      // Ignore corrupt metadata; files on disk still rebuild the library.
    }
    return <String, Map<String, dynamic>>{};
  }

  Future<void> _persist() async {
    await _prefs.setString(storageKey, jsonEncode(_metadata));
  }

  void _sort() {
    _tracks.sort((a, b) => b.addedAt.compareTo(a.addedAt));
  }

  String _uniqueName(String base, String extension) {
    final directory = _directory!;
    var candidate = '$base.$extension';
    var counter = 2;
    while (File('${directory.path}/$candidate').existsSync()) {
      candidate = '$base ($counter).$extension';
      counter++;
    }
    return candidate;
  }
}

String _baseName(String path) => path.split('/').last;

String _extensionOf(String name) {
  final index = name.lastIndexOf('.');
  if (index <= 0 || index == name.length - 1) return '';
  return name.substring(index + 1).toLowerCase();
}

String _stripExtension(String name) {
  final index = name.lastIndexOf('.');
  if (index <= 0) return name;
  return name.substring(0, index);
}

String? _nonEmpty(String? value) {
  if (value == null || value.trim().isEmpty) return null;
  return value;
}

String? _getNullableString(Object? value) {
  if (value is String && value.isNotEmpty) return value;
  return null;
}

extension _IfEmpty on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}
