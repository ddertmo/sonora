import 'package:flutter/services.dart';

class MappedError {
  const MappedError({
    required this.title,
    required this.message,
    required this.diagnostics,
    this.canceled = false,
  });

  final String title;
  final String message;
  final String diagnostics;
  final bool canceled;
}

/// Converts low-level engine/platform failures into user-facing copy while
/// retaining a sanitized diagnostic trail for Settings.
MappedError mapError({
  String? code,
  String? message,
  String? details,
  String? stderrTail,
  String? context,
}) {
  final combined = <String?>[message, details, stderrTail]
      .whereType<String>()
      .join('\n')
      .toLowerCase();

  final diagnostics = _buildDiagnostics(
    code: code,
    message: message,
    details: details,
    stderrTail: stderrTail,
    context: context,
  );

  if (code == 'CANCELED') {
    return MappedError(
      title: 'Canceled',
      message: 'The operation was canceled.',
      diagnostics: diagnostics,
      canceled: true,
    );
  }

  if (code == 'BUSY') {
    return MappedError(
      title: 'Already running',
      message: 'Wait for the current operation to finish before starting another.',
      diagnostics: diagnostics,
    );
  }

  if (code == 'NO_AUDIO' || _looksLikeNoAudio(combined)) {
    return MappedError(
      title: 'No audio track',
      message: 'This file has no audio track. Pick a video or audio file that contains sound.',
      diagnostics: diagnostics,
    );
  }

  if (code == 'YTDLP_INIT') {
    return MappedError(
      title: 'Couldn\'t start the download engine',
      message: 'Please restart the app — details are in Settings → Diagnostics.',
      diagnostics: diagnostics,
    );
  }

  if (code == 'YTDLP_UPDATE') {
    return MappedError(
      title: 'Update failed',
      message: 'The download engine could not be updated. Check your connection and try again.',
      diagnostics: diagnostics,
    );
  }

  if (code == 'ENGINE_UNAVAILABLE') {
    return MappedError(
      title: 'Not available here',
      message: 'Downloads need the Android app. This build cannot reach the native engine.',
      diagnostics: diagnostics,
    );
  }

  if (code == 'MEDIASTORE_PERMISSION') {
    return MappedError(
      title: 'Storage permission needed',
      message: 'Allow storage access so Sonora can save a copy of this track to the folder you chose.',
      diagnostics: diagnostics,
    );
  }

  if (code == 'MEDIASTORE_ERROR') {
    return MappedError(
      title: 'Could not save a copy',
      message: 'The track is safe in Sonora\'s library, but Android did not let Sonora save a copy to the folder you chose.',
      diagnostics: diagnostics,
    );
  }

  if (code == 'FFPROBE_ERROR') {
    return MappedError(
      title: 'Unreadable media',
      message: 'Sonora could not read this file. It may be damaged or use an unsupported codec.',
      diagnostics: diagnostics,
    );
  }

  if (code == 'FILE_PICK_ERROR') {
    return MappedError(
      title: 'Could not open file',
      message: 'The file picker could not return that file. Try choosing it again.',
      diagnostics: diagnostics,
    );
  }

  if (code == 'YTDLP_ERROR') {
    if (combined.contains('unsupported url') || combined.contains('no suitable extractor')) {
      return MappedError(
        title: 'Link not supported',
        message: 'The engine does not recognize this link. Try a YouTube video or a direct media URL.',
        diagnostics: diagnostics,
      );
    }
    if (combined.contains('private video') ||
        combined.contains('video unavailable') ||
        combined.contains('this video is unavailable') ||
        combined.contains('removed by the uploader')) {
      return MappedError(
        title: 'Video unavailable',
        message: 'This video is private, removed, or unavailable in your region.',
        diagnostics: diagnostics,
      );
    }
    if (combined.contains('age-restricted') ||
        combined.contains('age restricted') ||
        combined.contains('sign in to confirm')) {
      return MappedError(
        title: 'Sign-in required',
        message: 'YouTube is asking for sign-in or age verification for this video.',
        diagnostics: diagnostics,
      );
    }
    if (combined.contains('http error 403') || combined.contains('forbidden')) {
      return MappedError(
        title: 'YouTube blocked the request',
        message: 'Update the engine in Settings, then try again.',
        diagnostics: diagnostics,
      );
    }
    if (combined.contains('timed out') ||
        combined.contains('network is unreachable') ||
        combined.contains('temporary failure in name resolution') ||
        combined.contains('connection')) {
      return MappedError(
        title: 'Network problem',
        message: 'Sonora could not reach the server. Check your connection and try again.',
        diagnostics: diagnostics,
      );
    }
    return MappedError(
      title: 'Download failed',
      message: 'Sonora could not process this link. Check that it is public and try again.',
      diagnostics: diagnostics,
    );
  }

  if (code == '1' || code == 'FFMPEG_ERROR') {
    if (_looksLikeNoAudio(combined)) {
      return MappedError(
        title: 'No audio track',
        message: 'This file has no audio track. Pick a video or audio file that contains sound.',
        diagnostics: diagnostics,
      );
    }
    if (_looksLikeMissingInput(combined)) {
      return MappedError(
        title: 'File missing',
        message: 'The selected file is no longer available. Pick it again.',
        diagnostics: diagnostics,
      );
    }
    if (_looksLikeStorageFull(combined)) {
      return MappedError(
        title: 'Storage full',
        message: 'Sonora could not write the converted file. Free up space and try again.',
        diagnostics: diagnostics,
      );
    }
    if (_looksLikePermissionDenied(combined)) {
      return MappedError(
        title: 'Permission denied',
        message: 'Sonora could not read or write this file. Check storage access and try again.',
        diagnostics: diagnostics,
      );
    }
    if (_looksLikeUnsupported(combined)) {
      return MappedError(
        title: 'Unsupported file',
        message: 'This file\'s audio or video format is not supported. Try a different file.',
        diagnostics: diagnostics,
      );
    }
    return MappedError(
      title: 'Conversion failed',
      message: 'The file may be unsupported, damaged, or empty. Try another file or format.',
      diagnostics: diagnostics,
    );
  }

  return MappedError(
    title: 'Something went wrong',
    message: 'Sonora hit an unexpected problem. Details were saved in Settings > Diagnostics.',
    diagnostics: diagnostics,
  );
}

MappedError mapPlatformException(
  PlatformException error, {
  String? context,
  String? stderrTail,
}) {
  return mapError(
    code: error.code,
    message: error.message,
    details: error.details?.toString(),
    stderrTail: stderrTail,
    context: context,
  );
}

String sanitizeDiagnosticText(String input) {
  var text = input.replaceAllMapped(
    RegExp(r'https?://[^\s]+'),
    (match) {
      final uri = Uri.tryParse(match.group(0) ?? '');
      final host = uri?.host ?? '';
      return host.isEmpty ? '[url]' : 'https://$host';
    },
  );
  text = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (text.length > 2000) {
    text = '${text.substring(0, 2000)}…';
  }
  return text;
}

String _buildDiagnostics({
  String? code,
  String? message,
  String? details,
  String? stderrTail,
  String? context,
}) {
  final parts = <String>[];
  if (context != null && context.trim().isNotEmpty) {
    parts.add('context=${sanitizeDiagnosticText(context)}');
  }
  if (code != null && code.trim().isNotEmpty) {
    parts.add('code=$code');
  }
  if (message != null && message.trim().isNotEmpty) {
    parts.add('message=${sanitizeDiagnosticText(message)}');
  }
  if (details != null && details.trim().isNotEmpty) {
    parts.add('details=${sanitizeDiagnosticText(details)}');
  }
  if (stderrTail != null && stderrTail.trim().isNotEmpty) {
    parts.add('stderr=${sanitizeDiagnosticText(stderrTail)}');
  }
  return parts.join('\n');
}

bool _looksLikeNoAudio(String text) {
  if (text.isEmpty) return false;
  return text.contains('matches no streams') ||
      text.contains('does not contain any stream') ||
      text.contains('output file is empty') ||
      text.contains('no audio stream') ||
      text.contains('audio: 0kb') ||
      text.contains('stream map') && text.contains('matches no streams');
}

bool _looksLikeMissingInput(String text) {
  if (text.isEmpty) return false;
  return text.contains('no such file or directory') ||
      text.contains('file not found') ||
      text.contains('cannot open') ||
      text.contains('could not open') ||
      text.contains('error opening input') ||
      text.contains('unable to open');
}

bool _looksLikeStorageFull(String text) {
  if (text.isEmpty) return false;
  return text.contains('no space left on device') ||
      text.contains('disk full') ||
      text.contains('not enough space') ||
      text.contains('enospc');
}

bool _looksLikePermissionDenied(String text) {
  if (text.isEmpty) return false;
  return text.contains('permission denied') ||
      text.contains('operation not permitted') ||
      text.contains('access is denied') ||
      text.contains('eacces');
}

bool _looksLikeUnsupported(String text) {
  if (text.isEmpty) return false;
  // Reserve this for genuine unsupported-format/codec evidence. Generic
  // FFmpeg failures such as "Invalid data found when processing input"
  // fall through to the plain "Conversion failed" mapping below.
  return text.contains('unsupported') ||
      text.contains('unknown encoder') ||
      text.contains('unknown decoder') ||
      text.contains('could not find codec') ||
      text.contains('decoder not found') ||
      text.contains('encoder not found') ||
      text.contains('codec not supported');
}
