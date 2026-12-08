import 'models.dart';

const Set<String> _directMediaExtensions = <String>{
  '.mp3',
  '.m4a',
  '.wav',
  '.flac',
  '.aac',
  '.opus',
  '.mp4',
  '.mkv',
  '.webm',
  '.mov',
  '.avi',
};

UrlValidation validateMediaUrl(String raw) {
  final input = raw.trim();
  if (input.isEmpty) {
    return const UrlValidation(
      isValid: false,
      error: 'Paste a link to get started.',
    );
  }

  final uri = Uri.tryParse(input);
  if (uri == null || !uri.hasScheme) {
    return const UrlValidation(
      isValid: false,
      error: 'Links must start with http:// or https://',
    );
  }

  final scheme = uri.scheme.toLowerCase();
  if (scheme != 'http' && scheme != 'https') {
    return const UrlValidation(
      isValid: false,
      error: 'Only http and https links are supported.',
    );
  }

  if (uri.host.isEmpty) {
    return const UrlValidation(
      isValid: false,
      error: 'That link does not have a valid host.',
    );
  }

  final host = _normalizedHost(uri.host);
  final path = uri.path.toLowerCase();

  if (host == 'youtu.be') {
    if (_firstPathSegment(uri.path).isEmpty) {
      return const UrlValidation(
        isValid: false,
        error: 'That youtu.be link is missing a video id.',
      );
    }
    return UrlValidation(
      isValid: true,
      kind: UrlKind.youtuBe,
      normalizedUrl: input,
    );
  }

  if (_isYoutubeHost(host)) {
    if (path == '/watch' || path == '/watch/') {
      final videoId = uri.queryParameters['v']?.trim() ?? '';
      if (videoId.isEmpty) {
        return const UrlValidation(
          isValid: false,
          error: 'That YouTube link is missing a video id.',
        );
      }
      return UrlValidation(
        isValid: true,
        kind: UrlKind.youtubeVideo,
        normalizedUrl: input,
      );
    }

    if (path.startsWith('/shorts/') ||
        path.startsWith('/live/') ||
        path.startsWith('/embed/') ||
        path.startsWith('/v/')) {
      if (_firstPathSegment(uri.path).isEmpty) {
        return const UrlValidation(
          isValid: false,
          error: 'That YouTube link is missing a video id.',
        );
      }
      return UrlValidation(
        isValid: true,
        kind: UrlKind.youtubeShorts,
        normalizedUrl: input,
      );
    }

    if (path == '/' || path.isEmpty) {
      return const UrlValidation(
        isValid: false,
        error: 'Paste a link to a specific video, not the YouTube homepage.',
      );
    }
  }

  if (_directMediaExtensions.any(path.endsWith)) {
    return UrlValidation(
      isValid: true,
      kind: UrlKind.directMedia,
      normalizedUrl: input,
    );
  }

  return UrlValidation(
    isValid: true,
    kind: UrlKind.otherWeb,
    normalizedUrl: input,
  );
}

String _normalizedHost(String host) {
  var value = host.toLowerCase();
  while (value.startsWith('www.') ||
      value.startsWith('m.') ||
      value.startsWith('music.')) {
    if (value.startsWith('www.')) {
      value = value.substring(4);
    } else if (value.startsWith('m.')) {
      value = value.substring(2);
    } else if (value.startsWith('music.')) {
      value = value.substring(6);
    }
  }
  return value;
}

bool _isYoutubeHost(String host) =>
    host == 'youtube.com' ||
    host == 'youtube-nocookie.com' ||
    host.endsWith('.youtube.com');

String _firstPathSegment(String path) {
  final segments = path.split('/').where((segment) => segment.isNotEmpty);
  return segments.isEmpty ? '' : segments.first;
}
