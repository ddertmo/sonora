import 'models.dart';

/// Builds FFmpeg arguments as a list. No shell string is ever constructed, so
/// spaces and quotes in file names and metadata are safe.
List<String> buildFfmpegArgs({
  required String inputPath,
  required String outputPath,
  required AudioFormat format,
  required int bitrateKbps,
  String? title,
  String? artist,
}) {
  final bitrate = bitrateKbps > 0 ? bitrateKbps : format.defaultBitrate;
  final args = <String>[
    '-hide_banner',
    '-nostdin',
    '-y',
    '-i',
    inputPath,
    '-map',
    '0:a:0',
    '-vn',
    '-sn',
    '-dn',
  ];

  switch (format) {
    case AudioFormat.mp3:
      args.addAll(<String>[
        '-c:a',
        'libmp3lame',
        '-b:a',
        '${bitrate}k',
        '-id3v2_version',
        '3',
      ]);
    case AudioFormat.m4a:
      args.addAll(<String>[
        '-c:a',
        'aac',
        '-b:a',
        '${bitrate}k',
        '-movflags',
        '+faststart',
      ]);
    case AudioFormat.aac:
      args.addAll(<String>[
        '-c:a',
        'aac',
        '-b:a',
        '${bitrate}k',
        '-f',
        'adts',
      ]);
    case AudioFormat.opus:
      args.addAll(<String>[
        '-c:a',
        'libopus',
        '-b:a',
        '${bitrate}k',
        '-vbr',
        'on',
      ]);
    case AudioFormat.wav:
      args.addAll(<String>['-c:a', 'pcm_s16le']);
    case AudioFormat.flac:
      args.addAll(<String>['-c:a', 'flac', '-compression_level', '5']);
  }

  final cleanTitle = title?.trim();
  if (cleanTitle != null && cleanTitle.isNotEmpty) {
    args.addAll(<String>['-metadata', 'title=$cleanTitle']);
  }
  final cleanArtist = artist?.trim();
  if (cleanArtist != null && cleanArtist.isNotEmpty) {
    args.addAll(<String>['-metadata', 'artist=$cleanArtist']);
  }
  args.addAll(<String>['-metadata', 'encoded_by=Sonora']);

  args.add(outputPath);
  return args;
}

String outputExtensionFor(AudioFormat format) => format.extension;

String mimeTypeFor(AudioFormat format) => format.mimeType;
