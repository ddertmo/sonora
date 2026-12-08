import 'dart:io';
import 'dart:typed_data';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';

/// Read-only view of the tags Sonora shows in suggestions and File info.
class AudioTagInfo {
  const AudioTagInfo({
    this.title,
    this.artist,
    this.album,
    this.year,
    this.genres = const <String>[],
    this.picture,
    this.pictureMime,
    this.lyrics,
  });

  final String? title;
  final String? artist;
  final String? album;
  final int? year;
  final List<String> genres;
  final Uint8List? picture;
  final String? pictureMime;
  final String? lyrics;

  bool get hasPicture => picture != null && picture!.isNotEmpty;
}

/// Thin, failure-tolerant wrapper around `audio_metadata_reader` (MIT).
///
/// The package is pure Dart, so it works in unit tests and does not add native
/// libraries. Unsupported or damaged files degrade to "no metadata" instead of
/// breaking the rename/info flows.
class AudioMetadataService {
  static const Set<String> _writableExtensions = <String>{
    'mp3',
    'mp4',
    'm4a',
    'flac',
    'wav',
    'ape',
  };

  AudioTagInfo? read(File file, {bool getImage = false}) {
    if (!file.existsSync()) return null;
    try {
      final metadata = readMetadata(file, getImage: getImage);
      final pictures = metadata.pictures;
      final picture = getImage && pictures.isNotEmpty ? pictures.first : null;
      final year = metadata.year?.year;
      return AudioTagInfo(
        title: _clean(metadata.title),
        artist: _clean(metadata.artist),
        album: _clean(metadata.album),
        year: year != null && year > 0 ? year : null,
        genres: metadata.genres
            .map((genre) => genre.trim())
            .where((genre) => genre.isNotEmpty)
            .toList(growable: false),
        picture: picture?.bytes,
        pictureMime: picture?.mimetype,
        lyrics: _clean(metadata.lyrics),
      );
    } catch (_) {
      return null;
    }
  }

  /// Updates title/artist in place while leaving every other tag untouched.
  /// Returns false for unsupported formats or when the writer fails, so the
  /// UI can surface a non-fatal warning.
  Future<bool> writeTitleArtist(
    File file, {
    String? title,
    String? artist,
  }) async {
    if (!file.existsSync()) return false;
    final ext = _extensionOf(file.path);
    if (!_writableExtensions.contains(ext)) return false;
    final cleanTitle = title?.trim();
    final cleanArtist = artist?.trim();
    if ((cleanTitle == null || cleanTitle.isEmpty) &&
        (cleanArtist == null || cleanArtist.isEmpty)) {
      return false;
    }

    try {
      updateMetadata(file, (metadata) {
        if (cleanTitle != null && cleanTitle.isNotEmpty) {
          metadata.setTitle(cleanTitle);
        }
        if (cleanArtist != null &&
            cleanArtist.isNotEmpty &&
            cleanArtist != 'Unknown artist') {
          metadata.setArtist(cleanArtist);
        }
      });
      return true;
    } catch (_) {
      return false;
    }
  }
}

String? _clean(String? value) {
  final trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

String _extensionOf(String path) {
  final name = path.split('/').last;
  final dot = name.lastIndexOf('.');
  if (dot <= 0 || dot == name.length - 1) return '';
  return name.substring(dot + 1).toLowerCase();
}
