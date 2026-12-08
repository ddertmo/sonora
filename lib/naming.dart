import 'models.dart';

/// Media extensions that make a URL path segment safe to use as a fallback
/// title. YouTube links (`youtu.be/<id>`, `/shorts/<id>`) never match, so a
/// video id can never leak into a file name.
const Set<String> _directMediaExtensions = <String>{
  '.mp3',
  '.m4a',
  '.wav',
  '.flac',
  '.aac',
  '.opus',
  '.ogg',
  '.mp4',
  '.mkv',
  '.webm',
  '.mov',
  '.avi',
  '.3gp',
};

/// Turns a picked file name into a readable suggested song title.
///
/// Only the file name is used (never cache directories), the extension is
/// stripped, underscores become spaces, and whitespace is collapsed.
String cleanSuggestedName(String rawName) {
  var base = rawName.trim().split(RegExp(r'[/\\]')).last.trim();
  final dot = base.lastIndexOf('.');
  if (dot > 0 && dot < base.length - 1) {
    base = base.substring(0, dot);
  }
  base = base
      .replaceAll('_', ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return base;
}

/// Returns a fallback title from a direct-media URL, or an empty string for
/// pages and YouTube links. Callers must still let the user confirm the name.
String suggestDirectMediaName(String rawUrl) {
  final uri = Uri.tryParse(rawUrl.trim());
  if (uri == null || uri.host.isEmpty) return '';
  final segments = uri.pathSegments.where((segment) => segment.isNotEmpty);
  if (segments.isEmpty) return '';
  final last = segments.last;
  final dot = last.lastIndexOf('.');
  if (dot <= 0 || dot == last.length - 1) return '';
  final extension = last.substring(dot).toLowerCase();
  if (!_directMediaExtensions.contains(extension)) return '';
  return cleanSuggestedName(last);
}

/// Human-readable file name shown in rename confirmation copy.
String suggestedFileName(String title, String extension) {
  final clean = sanitizeFileName(title.trim().isEmpty ? 'Sonora audio' : title);
  final ext = extension.toLowerCase().replaceFirst('.', '');
  return ext.isEmpty ? clean : '$clean.$ext';
}
