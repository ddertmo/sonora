import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets/brand.dart';
import '../widgets/track_actions.dart';
import 'player_screen.dart';

enum _LibrarySort { recent, title, size }

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  final TextEditingController _searchController = TextEditingController();
  _LibrarySort _sort = _LibrarySort.recent;
  String _query = '';
  bool _scanning = false;

  Future<void> _rescan() async {
    if (_scanning) return;
    setState(() => _scanning = true);
    final messenger = ScaffoldMessenger.of(context);
    final services = SonoraScope.of(context);
    try {
      final folders = <Directory>[
        Directory('/storage/emulated/0/Music/Sonora'),
        Directory('/storage/emulated/0/Download/Sonora'),
        Directory('/storage/emulated/0/Downloads/Sonora'),
      ];
      final count = await services.library.importFromFolders(folders);
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            count == 0
                ? 'No new music files found in Sonora folders.'
                : 'Imported $count ${count == 1 ? 'track' : 'tracks'} from device.',
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not scan for music files.')),
      );
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<LibraryTrack> _visibleTracks(List<LibraryTrack> source) {
    final query = _query.trim().toLowerCase();
    final filtered = source.where((track) {
      if (query.isEmpty) return true;
      return track.title.toLowerCase().contains(query) ||
          track.artist.toLowerCase().contains(query) ||
          track.fileName.toLowerCase().contains(query);
    }).toList(growable: false);

    final sorted = List<LibraryTrack>.of(filtered);
    switch (_sort) {
      case _LibrarySort.recent:
        sorted.sort((a, b) => b.addedAt.compareTo(a.addedAt));
        break;
      case _LibrarySort.title:
        sorted.sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        );
        break;
      case _LibrarySort.size:
        sorted.sort((a, b) => b.sizeBytes.compareTo(a.sizeBytes));
        break;
    }
    return sorted;
  }

  @override
  Widget build(BuildContext context) {
    final services = SonoraScope.of(context);
    final library = services.library;
    final player = services.player;

    return SafeArea(
      bottom: false,
      child: ListenableBuilder(
        listenable: Listenable.merge(<Listenable>[library, player]),
        builder: (context, _) {
          final tracks = _visibleTracks(library.tracks);
          final currentId = player.currentTrack?.id;
          return Column(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 12, 0),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              Text(
                                'Library',
                                style: Theme.of(context).textTheme.headlineSmall,
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: context.palette.accent
                                      .withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(
                                  '${library.tracks.length}',
                                  style: TextStyle(
                                    color: context.palette.accent,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${formatBytes(library.storageBytes)} stored on this device',
                            style: const TextStyle(
                              color: SonoraColors.muted,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: _scanning ? null : _rescan,
                      icon: _scanning
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.refresh_rounded),
                      tooltip: 'Scan for existing music files',
                    ),
                    PopupMenuButton<_LibrarySort>(
                      initialValue: _sort,
                      onSelected: (sort) => setState(() => _sort = sort),
                      icon: const Icon(Icons.sort_rounded),
                      tooltip: 'Sort',
                      itemBuilder: (context) => const <PopupMenuEntry<_LibrarySort>>[
                        PopupMenuItem<_LibrarySort>(
                          value: _LibrarySort.recent,
                          child: Text('Most recent'),
                        ),
                        PopupMenuItem<_LibrarySort>(
                          value: _LibrarySort.title,
                          child: Text('Title A–Z'),
                        ),
                        PopupMenuItem<_LibrarySort>(
                          value: _LibrarySort.size,
                          child: Text('Largest first'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 10),
                child: TextField(
                  controller: _searchController,
                  onChanged: (value) => setState(() => _query = value),
                  decoration: InputDecoration(
                    hintText: 'Search title or artist',
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _query = '');
                            },
                            icon: const Icon(Icons.close_rounded, size: 18),
                          ),
                    isDense: true,
                  ),
                ),
              ),
              Expanded(
                child: tracks.isEmpty
                    ? ListView(
                        children: <Widget>[
                          EmptyState(
                            icon: _query.isEmpty
                                ? Icons.library_music_outlined
                                : Icons.search_off_rounded,
                            title: _query.isEmpty
                                ? 'Your library is empty'
                                : 'No matches',
                            message: _query.isEmpty
                                ? 'Download a link, convert a file, or tap scan to find existing Sonora music on this device.'
                                : 'Try a different title or artist.',
                          ),
                        ],
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                        itemCount: tracks.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final track = tracks[index];
                          final isCurrent = track.id == currentId;
                          return GestureDetector(
                            onLongPress: () => showTrackActions(
                              context,
                              track,
                              queue: tracks,
                              index: index,
                            ),
                            child: SurfaceCard(
                            padding: EdgeInsets.all(10),
                            borderColor: isCurrent
                                ? context.palette.accent.withValues(alpha: 0.55)
                                : SonoraColors.border,
                            onTap: () {
                              unawaited(
                                player.setQueue(tracks, initialIndex: index),
                              );
                              openPlayerScreen(context);
                            },
                            child: Row(
                              children: <Widget>[
                                TrackArtwork(track: track, size: 52),
                                const SizedBox(width: 11),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Text(
                                        track.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 13,
                                          color: isCurrent
                                              ? context.palette.accent
                                              : SonoraColors.text,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        track.artist,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: SonoraColors.muted,
                                          fontSize: 11.5,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        '${track.format.label} · ${track.durationLabel} · ${track.sizeLabel}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: SonoraColors.muted,
                                          fontSize: 10.5,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  onPressed: () {
                                    player.setQueue(
                                      tracks,
                                      initialIndex: index,
                                    );
                                  },
                                  icon: Icon(
                                    isCurrent && player.isPlaying
                                        ? Icons.graphic_eq_rounded
                                        : Icons.play_arrow_rounded,
                                    color: context.palette.accent,
                                  ),
                                  visualDensity: VisualDensity.compact,
                                  tooltip: 'Play',
                                ),
                                IconButton(
                                  onPressed: () => _deleteTrack(context, track),
                                  icon: const Icon(
                                    Icons.delete_outline_rounded,
                                    size: 19,
                                  ),
                                  color: SonoraColors.danger,
                                  visualDensity: VisualDensity.compact,
                                  tooltip: 'Delete',
                                ),
                              ],
                            ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _deleteTrack(BuildContext context, LibraryTrack track) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete track?'),
        content: Text(
          '“${track.title}” will be deleted from your library and '
          'the audio file will be removed from your device. '
          'This cannot be undone.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: SonoraColors.danger,
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await deleteTrack(context, track);
  }
}

