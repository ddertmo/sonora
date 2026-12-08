import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../audio_metadata_service.dart';
import '../models.dart';
import '../theme.dart';
import 'brand.dart';

Future<void> showTrackInfoSheet(
  BuildContext context,
  LibraryTrack track,
) async {
  final services = SonoraScope.of(context);
  final tags = services.audioMetadata.read(
    File(track.filePath),
    getImage: true,
  );
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: SonoraColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetContext) => _TrackInfoSheet(track: track, tags: tags),
  );
}

class _TrackInfoSheet extends StatelessWidget {
  const _TrackInfoSheet({required this.track, this.tags});

  final LibraryTrack track;
  final AudioTagInfo? tags;

  @override
  Widget build(BuildContext context) {
    final host = Uri.tryParse(track.sourceUrl ?? '')?.host ?? '';
    final source = host.isEmpty ? 'Converted file' : host;
    final location = resolvePublicLocation(track);

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.84,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
          children: <Widget>[
            Row(
              children: <Widget>[
                const Expanded(
                  child: Text(
                    'File info',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 17,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded, size: 20),
                  tooltip: 'Close',
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                _Artwork(track: track, tags: tags),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        track.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        track.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: SonoraColors.muted,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            _InfoRow(label: 'Title', value: track.title),
            _InfoRow(label: 'Artist', value: track.artist),
            if (tags?.album != null)
              _InfoRow(label: 'Album', value: tags!.album!),
            if (tags?.year != null)
              _InfoRow(label: 'Year', value: '${tags!.year}'),
            if (tags != null && tags!.genres.isNotEmpty)
              _InfoRow(label: 'Genre', value: tags!.genres.join(', ')),
            _InfoRow(label: 'File name', value: track.fileName),
            _InfoRow(label: 'Format', value: track.format.label),
            _InfoRow(label: 'Size', value: track.sizeLabel),
            _InfoRow(label: 'Duration', value: track.durationLabel),
            _InfoRow(label: 'Added', value: _dateLabel(track.addedAt)),
            _InfoRow(label: 'Source', value: source),
            _InfoRow(label: 'Location', value: location),
            const SizedBox(height: 8),
            Text(
              track.filePath,
              style: const TextStyle(
                color: SonoraColors.muted,
                fontSize: 10.5,
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Artwork extends StatelessWidget {
  const _Artwork({required this.track, this.tags});

  final LibraryTrack track;
  final AudioTagInfo? tags;

  @override
  Widget build(BuildContext context) {
    final bytes = tags?.picture;
    if (bytes != null && bytes.isNotEmpty && bytes.length <= 8 * 1024 * 1024) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Image.memory(
          bytes,
          width: 74,
          height: 74,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) =>
              TrackArtwork(track: track, size: 74, radius: 14),
        ),
      );
    }
    return TrackArtwork(track: track, size: 74, radius: 14);
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 82,
            child: Text(
              label,
              style: const TextStyle(
                color: SonoraColors.muted,
                fontSize: 11.5,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 12.5, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}

String _dateLabel(DateTime date) {
  String two(int value) => value.toString().padLeft(2, '0');
  return '${date.year}-${two(date.month)}-${two(date.day)}';
}
