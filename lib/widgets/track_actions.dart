import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../app_scope.dart';
import '../models.dart';
import '../naming.dart';
import '../theme.dart';
import '../widgets/brand.dart';
import '../widgets/sonora_modal.dart';
import '../widgets/track_info_sheet.dart';

enum TrackAction { play, share, rename, info, delete }

/// One shared track menu for Library and the full player screen.
///
/// [queue]/[index] let "Play" start the surrounding list. When they are absent
/// the track plays on its own. Callers that open a full-screen player can use
/// [onPlay] to keep their own navigation behavior.
Future<void> showTrackActions(
  BuildContext context,
  LibraryTrack track, {
  List<LibraryTrack>? queue,
  int? index,
  bool allowPlay = true,
  bool allowDelete = true,
  VoidCallback? onPlay,
}) async {
  final action = await showModalBottomSheet<TrackAction>(
    context: context,
    backgroundColor: SonoraColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetContext) {
      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 42,
                height: 4,
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: SonoraColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              if (allowPlay)
                ListTile(
                  leading: const Icon(Icons.play_arrow_rounded),
                  title: const Text('Play'),
                  onTap: () =>
                      Navigator.of(sheetContext).pop(TrackAction.play),
                ),
              ListTile(
                leading: const Icon(Icons.ios_share_rounded),
                title: const Text('Share'),
                onTap: () => Navigator.of(sheetContext).pop(TrackAction.share),
              ),
              ListTile(
                leading: const Icon(Icons.edit_rounded),
                title: const Text('Rename'),
                onTap: () => Navigator.of(sheetContext).pop(TrackAction.rename),
              ),
              ListTile(
                leading: const Icon(Icons.info_outline_rounded),
                title: const Text('File info'),
                onTap: () => Navigator.of(sheetContext).pop(TrackAction.info),
              ),
              if (allowDelete)
                ListTile(
                  leading: const Icon(
                    Icons.delete_outline_rounded,
                    color: SonoraColors.danger,
                  ),
                  title: const Text(
                    'Delete',
                    style: TextStyle(color: SonoraColors.danger),
                  ),
                  onTap: () =>
                      Navigator.of(sheetContext).pop(TrackAction.delete),
                ),
            ],
          ),
        ),
      );
    },
  );
  if (action == null || !context.mounted) return;
  switch (action) {
    case TrackAction.play:
      if (onPlay != null) {
        onPlay();
      } else if (queue != null && index != null) {
        unawaited(
          SonoraScope.of(context).player.setQueue(
                queue,
                initialIndex: index,
              ),
        );
      } else {
        unawaited(
          SonoraScope.of(context).player.setQueue(<LibraryTrack>[track]),
        );
      }
    case TrackAction.share:
      await shareTrack(context, track);
    case TrackAction.rename:
      await renameTrack(context, track);
    case TrackAction.info:
      await showTrackInfoSheet(context, track);
    case TrackAction.delete:
      await deleteTrack(context, track);
  }
}

Future<void> shareTrack(BuildContext context, LibraryTrack track) async {
  try {
    await SharePlus.instance.share(
      ShareParams(
        files: <XFile>[XFile(track.filePath)],
        text: '${track.title} — ${track.artist}',
        subject: track.title,
      ),
    );
  } catch (_) {
    if (!context.mounted) return;
    SonoraScope.of(context).diagnostics.add(
          channel: 'share_plus',
          method: 'share',
          code: 'SHARE_ERROR',
          message: 'Sharing a library track failed.',
        );
    showSonoraSnack(
      context,
      'Could not share this file. Details are in Settings → Diagnostics.',
      isError: true,
    );
  }
}

Future<void> deleteTrack(BuildContext context, LibraryTrack track) async {
  final services = SonoraScope.of(context);
  final confirmed = await showSonoraConfirmModal(
    context,
    title: 'Delete track?',
    message:
        '“${track.title}” will be deleted from your library and '
        'the downloaded audio file will be removed from your device. '
        'This cannot be undone.',
    confirmLabel: 'Delete',
    cancelLabel: 'Keep',
  );
  if (!confirmed || !context.mounted) return;
  if (services.player.currentTrack?.id == track.id) {
    await services.player.clear();
  }
  await services.library.deleteTrack(track);
  if (!context.mounted) return;
  showSonoraSnack(context, 'Deleted “${track.title}”.');
}

Future<void> renameTrack(BuildContext context, LibraryTrack track) async {
  final services = SonoraScope.of(context);
  String? embeddedTitle;
  try {
    embeddedTitle =
        services.audioMetadata.read(File(track.filePath), getImage: false)?.title;
  } catch (_) {
    embeddedTitle = null;
  }
  if (!context.mounted) return;

  final newTitle = await showDialog<String>(
    context: context,
    builder: (_) => _RenameDialog(
      track: track,
      suggestedName: embeddedTitle,
    ),
  );
  if (newTitle == null || newTitle.trim().isEmpty || !context.mounted) return;

  try {
    final outcome = await services.library.renameTrack(
      track,
      title: newTitle.trim(),
      artist: track.artist,
    );
    if (!context.mounted) return;
    await services.player.syncLibraryTrack(track.id, outcome.track);
    if (!context.mounted) return;

    var mediaRenamed = true;
    final uri = outcome.track.contentUri;
    if (uri != null && uri.isNotEmpty) {
      mediaRenamed = await services.ytdlp.renameMedia(
        uri: uri,
        displayName: outcome.track.fileName,
      );
    }
    if (!context.mounted) return;

    final warnings = <String>[];
    if (outcome.collided) {
      warnings.add(
        'Another song already used that name, so it was saved as '
        '“${outcome.track.fileName}”.',
      );
    }
    if (!outcome.tagsUpdated) {
      warnings.add(
        'The file name changed, but its embedded title tag could not be updated.',
      );
    }
    if (!mediaRenamed) {
      warnings.add('The public copy may keep its old name.');
    }
    showSonoraSnack(
      context,
      warnings.isEmpty
          ? 'Renamed to “${outcome.track.title}”.'
          : warnings.join(' '),
      isError: warnings.isNotEmpty,
    );
  } catch (_) {
    if (!context.mounted) return;
    showSonoraSnack(
      context,
      'Could not rename that track. Its file may be missing.',
      isError: true,
    );
  }
}

class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.track, this.suggestedName});

  final LibraryTrack track;
  final String? suggestedName;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.track.title,
  )..selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.track.title.length,
    );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final suggested = widget.suggestedName?.trim();
    final dot = widget.track.fileName.lastIndexOf('.');
    final extension = dot > 0 && dot < widget.track.fileName.length - 1
        ? widget.track.fileName.substring(dot + 1)
        : widget.track.format.extension;
    final preview = suggestedFileName(_controller.text, extension);
    return AlertDialog(
      title: const Text('Rename song'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            if (suggested != null && suggested.isNotEmpty) ...<Widget>[
              Text(
                'Suggested name: $suggested',
                style: const TextStyle(
                  color: SonoraColors.muted,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 10),
            ],
            TextField(
              controller: _controller,
              autofocus: true,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(hintText: 'Song name'),
            ),
            const SizedBox(height: 8),
            Text(
              'Will save as $preview — also updates any saved public copy '
              "and the song's embedded title tag.",
              style: const TextStyle(
                color: SonoraColors.muted,
                fontSize: 11,
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _controller.text.trim().isEmpty
              ? null
              : () => Navigator.of(context).pop(_controller.text.trim()),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
