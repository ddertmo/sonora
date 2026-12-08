import 'dart:async';
import 'dart:io';

import 'package:flutter_lyric/flutter_lyric.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../audio_metadata_service.dart';
import '../lyrics_service.dart';
import '../models.dart';
import '../player_service.dart';
import '../theme.dart';
import '../widgets/brand.dart';
import '../widgets/seek_bar.dart';
import '../widgets/track_actions.dart';

/// Opens the full player with a short upward slide.
void openPlayerScreen(BuildContext context) {
  Navigator.of(context).push(
    PageRouteBuilder<void>(
      pageBuilder: (_, _, _) => const PlayerScreen(),
      transitionDuration: const Duration(milliseconds: 320),
      reverseTransitionDuration: const Duration(milliseconds: 240),
      transitionsBuilder: (_, animation, _, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 1),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        );
      },
    ),
  );
}

final LyricPreset _sonoraLyricPreset = LyricPresets.aurora.copyWith(
  highlight: const LyricHighlight.solid(SonoraColors.yellow, tailFadeWidth: 22),
  activeTextStyle: const TextStyle(
    fontSize: 27,
    color: Colors.white,
    fontWeight: FontWeight.w700,
    height: 1.35,
  ),
  textStyle: const TextStyle(
    fontSize: 21,
    color: Color(0x99FFFFFF),
    height: 1.4,
  ),
  lineSpacing: 24,
);

class PlayerScreen extends StatefulWidget {
  const PlayerScreen({super.key});

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  PlayerService? _player;
  String? _trackId;
  Future<AudioTagInfo?>? _artworkFuture;
  Future<LyricsResult?>? _lyricsFuture;
  bool _showLyrics = false;
  bool _spotifyMode = false;
  bool _queueExpanded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final player = SonoraScope.of(context).player;
    if (_player == player) return;
    _player?.removeListener(_onPlayerChanged);
    _player = player;
    player.addListener(_onPlayerChanged);
    _onPlayerChanged();
  }

  @override
  void dispose() {
    _player?.removeListener(_onPlayerChanged);
    super.dispose();
  }

  void _onPlayerChanged() {
    final track = _player?.currentTrack;
    if (track?.id == _trackId) return;
    _trackId = track?.id;
    _showLyrics = false;
    _lyricsFuture = null;
    _artworkFuture = track == null ? null : _loadArtwork(track);
    if (mounted) setState(() {});
  }

  Future<AudioTagInfo?> _loadArtwork(LibraryTrack track) async {
    final services = SonoraScope.of(context);
    try {
      return services.audioMetadata.read(File(track.filePath), getImage: true);
    } catch (_) {
      return null;
    }
  }

  Future<LyricsResult?> _fetchLyrics(LibraryTrack track, {bool force = false}) {
    return SonoraScope.of(context)
        .lyrics
        .fetchLyrics(track, forceRefresh: force);
  }

  void _toggleLyrics(LibraryTrack track) {
    setState(() {
      _showLyrics = !_showLyrics;
      if (_showLyrics) {
        _lyricsFuture ??= _fetchLyrics(track);
      }
    });
  }

  void _retryLyrics(LibraryTrack track) {
    setState(() => _lyricsFuture = _fetchLyrics(track, force: true));
  }

  @override
  Widget build(BuildContext context) {
    final services = SonoraScope.of(context);
    final player = services.player;
    return Scaffold(
      backgroundColor: SonoraColors.background,
      body: ListenableBuilder(
        listenable: player,
        builder: (context, _) {
          final track = player.currentTrack;
          if (track == null) return _nothingPlaying(context);
          return SafeArea(
            child: Column(
              children: <Widget>[
                _TopBar(
                  onMore: () => showTrackActions(
                    context,
                    track,
                    queue: player.queueTracks,
                    index: player.currentIndex,
                    allowPlay: false,
                  ),
                ),
                if (_spotifyMode)
                  Expanded(
                    child: _spotifyView(context, track, player),
                  )
                else
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
                      child: Column(
                        children: <Widget>[
                          _artwork(track),
                          const SizedBox(height: 22),
                          Text(
                            track.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                              height: 1.2,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            track.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: SonoraColors.muted,
                              fontSize: 16,
                            ),
                          ),
                          const SizedBox(height: 14),
                          SeekBar(
                            player: player,
                            fallbackDurationMs: track.durationMs,
                            compact: false,
                          ),
                          const SizedBox(height: 4),
                          _controls(player),
                          const SizedBox(height: 8),
                          Row(
                            children: <Widget>[
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: () => _toggleLyrics(track),
                                  icon: Icon(
                                    _showLyrics
                                        ? Icons.album_outlined
                                        : Icons.lyrics_outlined,
                                    size: 18,
                                  ),
                                  label: Text(_showLyrics ? 'Artwork' : 'Lyrics'),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: () => setState(() {
                                    _spotifyMode = !_spotifyMode;
                                    if (_spotifyMode && !_showLyrics) {
                                      _toggleLyrics(track);
                                    }
                                  }),
                                  icon: Icon(
                                    _spotifyMode
                                        ? Icons.fullscreen_exit_rounded
                                        : Icons.fullscreen_rounded,
                                    size: 18,
                                  ),
                                  label: Text(
                                    _spotifyMode ? 'Normal view' : 'Full screen',
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 20),
                          _queue(player, track),
                          const SizedBox(height: 18),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _spotifyView(BuildContext context, LibraryTrack track, PlayerService player) {
    return Stack(
      children: <Widget>[
        // Full-screen artwork background.
        Positioned.fill(
          child: _coverImage(track, TrackArtwork(track: track, size: double.infinity, radius: 0)),
        ),
        // Darkened backdrop so lyrics are readable.
        Positioned.fill(
          child: Container(
            color: Colors.black.withValues(alpha: 0.45),
          ),
        ),
        Column(
          children: <Widget>[
            const SizedBox(height: 16),
            Row(
              children: <Widget>[
                IconButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 30),
                  tooltip: 'Close player',
                ),
                const Expanded(
                  child: Center(
                    child: Text(
                      'Playing from your library',
                      style: TextStyle(
                        color: SonoraColors.muted,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => showTrackActions(
                    context,
                    track,
                    queue: player.queueTracks,
                    index: player.currentIndex,
                    allowPlay: false,
                  ),
                  icon: const Icon(Icons.more_vert_rounded),
                  tooltip: 'Track actions',
                ),
              ],
            ),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  if (_showLyrics) ...<Widget>[
                    Container(
                      margin: const EdgeInsets.symmetric(horizontal: 32),
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: FutureBuilder<LyricsResult?>(
                        future: _lyricsFuture,
                        builder: (context, snapshot) {
                          if (snapshot.connectionState == ConnectionState.waiting) {
                            return Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: <Widget>[
                                SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                ),
                                SizedBox(height: 12),
                                Text(
                                  'Finding lyrics…',
                                  style: TextStyle(color: SonoraColors.muted),
                                ),
                              ],
                            );
                          }
                          final result = snapshot.data;
                          if (result == null || !result.hasLyrics) {
                            return Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: <Widget>[
                                Icon(
                                  Icons.lyrics_outlined,
                                  color: SonoraColors.muted,
                                  size: 36,
                                ),
                                SizedBox(height: 10),
                                Text('No lyrics found for this song'),
                                SizedBox(height: 10),
                                OutlinedButton(
                                  onPressed: () => _retryLyrics(track),
                                  child: Text('Retry'),
                                ),
                              ],
                            );
                          }
                          return _LyricsPanel(
                            result: result,
                            player: player,
                          );
                        },
                      ),
                    ),
                  ] else ...<Widget>[
                    Text(
                      track.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w700,
                        height: 1.25,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      track.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 17,
                        color: Colors.white70,
                      ),
                    ),
                  ],
                  const SizedBox(height: 26),
                  SeekBar(
                    player: player,
                    fallbackDurationMs: track.durationMs,
                    compact: false,
                  ),
                  const SizedBox(height: 12),
                  _controls(player),
                  const SizedBox(height: 12),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => setState(() {
                            _spotifyMode = !_spotifyMode;
                          }),
                          icon: const Icon(
                            Icons.fullscreen_exit_rounded,
                            size: 18,
                          ),
                          label: const Text('Normal view'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  _queue(player, track),
                  const SizedBox(height: 18),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _nothingPlaying(BuildContext context) {
    return SafeArea(
      child: Column(
        children: <Widget>[
          Align(
            alignment: Alignment.centerLeft,
            child: IconButton(
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 30),
              tooltip: 'Close player',
            ),
          ),
          const Expanded(
            child: Center(
              child: EmptyState(
                icon: Icons.music_off_rounded,
                title: 'Nothing playing',
                message: 'Pick a song from your library to start playback.',
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 24),
            child: FilledButton(
              onPressed: () => Navigator.of(context).maybePop(),
              child: const Text('Back'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _artwork(LibraryTrack track) {
    final fallback = TrackArtwork(track: track, size: 300, radius: 20);
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      child: _showLyrics
          ? _lyricsArea(track)
          : GestureDetector(
              key: ValueKey<String>('artwork-${track.id}'),
              onTap: () => _toggleLyrics(track),
              child: _coverImage(track, fallback),
            ),
    );
  }

  Widget _coverImage(LibraryTrack track, Widget fallback) {
    // 1. Saved thumbnail file (downloaded YouTube cover art).
    final artworkPath = track.artworkPath;
    if (artworkPath != null && artworkPath.isNotEmpty && File(artworkPath).existsSync()) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Image.file(
          File(artworkPath),
          width: 300,
          height: 300,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => _networkOrFallback(track, fallback),
        ),
      );
    }
    // 2. YouTube thumbnail URL (network image).
    final thumbnailUrl = track.thumbnailUrl;
    if (thumbnailUrl != null && thumbnailUrl.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Image.network(
          thumbnailUrl,
          width: 300,
          height: 300,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => fallback,
        ),
      );
    }
    // 3. Embedded artwork from audio metadata.
    return FutureBuilder<AudioTagInfo?>(
      future: _artworkFuture,
      builder: (context, snapshot) {
        final picture = snapshot.data?.picture;
        if (picture == null || picture.isEmpty) return fallback;
        return ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: Image.memory(
            picture,
            width: 300,
            height: 300,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => _networkOrFallback(track, fallback),
          ),
        );
      },
    );
  }

  Widget _networkOrFallback(LibraryTrack track, Widget fallback) {
    final thumbnailUrl = track.thumbnailUrl;
    if (thumbnailUrl != null && thumbnailUrl.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Image.network(
          thumbnailUrl,
          width: 300,
          height: 300,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => fallback,
        ),
      );
    }
    return fallback;
  }

  Widget _lyricsArea(LibraryTrack track) {
    return SizedBox(
      height: 340,
      width: double.infinity,
      child: FutureBuilder<LyricsResult?>(
        future: _lyricsFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(height: 12),
                Text(
                  'Finding lyrics…',
                  style: TextStyle(color: SonoraColors.muted),
                ),
              ],
            );
          }
          final result = snapshot.data;
          if (result == null || !result.hasLyrics) {
            return Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                const Icon(
                  Icons.lyrics_outlined,
                  color: SonoraColors.muted,
                  size: 36,
                ),
                const SizedBox(height: 10),
                const Text('No lyrics found for this song'),
                const SizedBox(height: 10),
                OutlinedButton(
                  onPressed: () => _retryLyrics(track),
                  child: const Text('Retry'),
                ),
              ],
            );
          }
          return _LyricsPanel(
            key: ValueKey<String>(
              '${track.id}-${result.source}-${result.durationSeconds}-'
              '${result.synced?.length ?? 0}-${result.plain?.length ?? 0}',
            ),
            result: result,
            player: SonoraScope.of(context).player,
          );
        },
      ),
    );
  }

  Widget _controls(PlayerService player) {
    final repeatActive = player.repeatMode != LoopMode.off;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        IconButton(
          onPressed: player.toggleShuffle,
          icon: const Icon(Icons.shuffle_rounded),
          color: player.shuffleEnabled
              ? SonoraColors.yellow
              : SonoraColors.muted,
          tooltip: player.shuffleEnabled ? 'Shuffle on' : 'Shuffle off',
        ),
        const SizedBox(width: 10),
        IconButton(
          onPressed: player.hasPrevious ? player.previous : null,
          iconSize: 34,
          icon: const Icon(Icons.skip_previous_rounded),
          tooltip: 'Previous',
        ),
        const SizedBox(width: 10),
        StreamBuilder<PlayerState>(
          stream: player.playerStateStream,
          builder: (context, snapshot) {
            final playing = snapshot.data?.playing ?? player.isPlaying;
            return IconButton.filled(
              onPressed: player.togglePlayPause,
              iconSize: 42,
              style: IconButton.styleFrom(
                backgroundColor: SonoraColors.yellow,
                foregroundColor: SonoraColors.background,
                fixedSize: const Size(74, 74),
              ),
              icon: Icon(
                playing
                    ? Icons.pause_rounded
                    : Icons.play_arrow_rounded,
              ),
              tooltip: playing ? 'Pause' : 'Play',
            );
          },
        ),
        const SizedBox(width: 10),
        IconButton(
          onPressed: player.hasNext ? player.next : null,
          iconSize: 34,
          icon: const Icon(Icons.skip_next_rounded),
          tooltip: 'Next',
        ),
        const SizedBox(width: 10),
        IconButton(
          onPressed: player.cycleRepeatMode,
          icon: Icon(
            player.repeatMode == LoopMode.one
                ? Icons.repeat_one_rounded
                : Icons.repeat_rounded,
          ),
          color: repeatActive ? SonoraColors.yellow : SonoraColors.muted,
          tooltip: switch (player.repeatMode) {
            LoopMode.off => 'Repeat off',
            LoopMode.all => 'Repeat all',
            LoopMode.one => 'Repeat one',
          },
        ),
      ],
    );
  }

  Widget _queue(PlayerService player, LibraryTrack current) {
    final tracks = player.queueTracks;
    return Column(
      children: <Widget>[
        InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(() => _queueExpanded = !_queueExpanded),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            child: Row(
              children: <Widget>[
                const Icon(
                  Icons.queue_music_rounded,
                  size: 20,
                  color: SonoraColors.yellow,
                ),
                const SizedBox(width: 8),
                Text(
                  'Up next',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(width: 6),
                Text(
                  '${tracks.length}',
                  style: const TextStyle(
                    color: SonoraColors.muted,
                    fontSize: 12,
                  ),
                ),
                const Spacer(),
                Icon(
                  _queueExpanded
                      ? Icons.expand_less_rounded
                      : Icons.expand_more_rounded,
                  color: SonoraColors.muted,
                ),
              ],
            ),
          ),
        ),
        if (_queueExpanded)
          ...tracks.asMap().entries.map((entry) {
            final index = entry.key;
            final track = entry.value;
            final isCurrent = track.id == current.id;
            return ListTile(
              dense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 6),
              leading: SizedBox(
                width: 22,
                child: isCurrent
                    ? const Icon(
                        Icons.graphic_eq_rounded,
                        color: SonoraColors.yellow,
                        size: 18,
                      )
                    : Text(
                        '${index + 1}',
                        style: const TextStyle(
                          color: SonoraColors.muted,
                          fontSize: 12,
                        ),
                      ),
              ),
              title: Text(
                track.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w500,
                  color: isCurrent ? SonoraColors.yellow : SonoraColors.text,
                  fontSize: 13.5,
                ),
              ),
              subtitle: Text(
                track.artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: SonoraColors.muted,
                  fontSize: 11,
                ),
              ),
              onTap: () => player.seekToIndex(index),
            );
          }),
      ],
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.onMore});

  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 30),
          tooltip: 'Close player',
        ),
        const Expanded(
          child: Center(
            child: Text(
              'Playing from your library',
              style: TextStyle(
                color: SonoraColors.muted,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        IconButton(
          onPressed: onMore,
          icon: const Icon(Icons.more_vert_rounded),
          tooltip: 'Track actions',
        ),
      ],
    );
  }
}

class _LyricsPanel extends StatefulWidget {
  const _LyricsPanel({
    super.key,
    required this.result,
    required this.player,
  });

  final LyricsResult result;
  final PlayerService player;

  @override
  State<_LyricsPanel> createState() => _LyricsPanelState();
}

class _LyricsPanelState extends State<_LyricsPanel> {
  LyricController? _controller;
  StreamSubscription<Duration>? _positionSubscription;

  @override
  void initState() {
    super.initState();
    final synced = widget.result.synced;
    if (synced != null && synced.trim().isNotEmpty) {
      final controller = LyricController()..load(synced);
      controller.setPosition(widget.player.player.position);
      _controller = controller;
      _positionSubscription =
          widget.player.positionStream.listen(controller.setPosition);
    }
  }

  @override
  void dispose() {
    _positionSubscription?.cancel();
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller != null) {
      return LyricView(
        controller: controller,
        preset: _sonoraLyricPreset,
        onLineTap: (line) => widget.player.seek(line.seekPosition),
      );
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: SonoraColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: SonoraColors.border),
      ),
      child: SingleChildScrollView(
        child: SelectableText(
          widget.result.plain ?? '',
          style: const TextStyle(
            color: SonoraColors.text,
            fontSize: 15,
            height: 1.6,
          ),
        ),
      ),
    );
  }
}
