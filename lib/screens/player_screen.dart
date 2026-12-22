import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/services.dart';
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

// Apple Music's proven preset supplies the motion the player needs while
// playing: staggered line scroll, a karaoke highlight that fills word by word,
// word lift/float and countdown dots in long gaps. Word-synced lyrics arrive
// as QRC with real per-word times; line-only synced lyrics use real line
// timestamps and simulate word pacing within each line. Plain-only lyrics
// fall back to synthesized timing so they still move. Only the look is
// overridden to Sonora's palette/white centred style.
LyricPreset _lyricPresetFor(SonoraPalette palette) =>
    LyricPresets.appleMusic.copyWith(
  highlight: LyricHighlight.solid(palette.lyricHighlight, tailFadeWidth: 22),
  wordEffects: const LyricWordEffects(
    lift: 2.5,
    floatAmplitude: 1.4,
    simulateTiming: true,
  ),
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
  textAlign: TextAlign.center,
  contentAlignment: LyricContentAlignment.center,
  activeAnchor: const LyricAnchor.fraction(0.5),
  selectionAnchor: const LyricAnchor.fraction(0.5),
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
    SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.manual,
      overlays: SystemUiOverlay.values,
    );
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

  void _setFullscreen(bool value) {
    setState(() => _spotifyMode = value);
    if (value) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } else {
      SystemChrome.setEnabledSystemUIMode(
        SystemUiMode.manual,
        overlays: SystemUiOverlay.values,
      );
    }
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
    final palette = SonoraPalette.of(context);
    return Scaffold(
      backgroundColor: palette.showBackgroundImage
          ? Colors.transparent
          : SonoraColors.background,
      body: ListenableBuilder(
        listenable: player,
        builder: (context, _) {
          final track = player.currentTrack;
          if (track == null) return _nothingPlaying(context);
          if (_spotifyMode) {
            return _fullscreenLyricsView(context, track, player);
          }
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
                                onPressed: () {
                                  if (!_showLyrics) _toggleLyrics(track);
                                  _setFullscreen(true);
                                },
                                icon: const Icon(
                                  Icons.fullscreen_rounded,
                                  size: 18,
                                ),
                                label: const Text('Full screen'),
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

  Widget _fullscreenLyricsView(BuildContext context, LibraryTrack track, PlayerService player) {
    // Full-screen lyrics view: blurred artwork background, no play button/seek/queue.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _setFullscreen(false);
      },
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          // Artwork background (blurred).
          Positioned.fill(
            child: _coverImageFill(track),
          ),
          Positioned.fill(
            child: ClipRect(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
                child: Container(
                  color: Colors.black.withValues(alpha: 0.45),
                ),
              ),
            ),
          ),
          // Content.
          SafeArea(
            child: Column(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                  child: Row(
                    children: <Widget>[
                      IconButton(
                        onPressed: () => _setFullscreen(false),
                        icon: const Icon(Icons.fullscreen_exit_rounded, size: 28),
                        tooltip: 'Exit full screen',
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
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
                  child: Column(
                    children: <Widget>[
                      Text(
                        track.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w700,
                          height: 1.2,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        track.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 15,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                    child: _fullscreenLyricsBody(track, player),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _fullscreenLyricsBody(LibraryTrack track, PlayerService player) {
    _lyricsFuture ??= _fetchLyrics(track);
    return FutureBuilder<LyricsResult?>(
      future: _lyricsFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(height: 12),
                Text('Finding lyrics…', style: TextStyle(color: SonoraColors.muted)),
              ],
            ),
          );
        }
        final result = snapshot.data;
        if (result == null || !result.hasLyrics) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(Icons.lyrics_outlined, color: SonoraColors.muted, size: 40),
                const SizedBox(height: 10),
                const Text('No lyrics/captions found',
                    style: TextStyle(color: Colors.white70)),
                const SizedBox(height: 6),
                const Text(
                  'Tried embedded lyrics and an online search.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: SonoraColors.muted, fontSize: 11.5),
                ),
                const SizedBox(height: 10),
                OutlinedButton(
                  onPressed: () => _retryLyrics(track),
                  child: const Text('Retry'),
                ),
              ],
            ),
          );
        }
        return _LyricsPanel(
          key: ValueKey<String>(
            'fs-${track.id}-${result.source}-${result.durationSeconds}-'
            '${result.synced?.length ?? 0}-${result.plain?.length ?? 0}',
          ),
          result: result,
          player: player,
          durationSeconds: track.durationMs > 0
              ? (track.durationMs / 1000).round()
              : 0,
          transparent: true,
        );
      },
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
              child: _coverImage(track, fallback, size: 300, radius: 20),
            ),
    );
  }

  Widget _coverImage(LibraryTrack track, Widget fallback, {double? size, double radius = 20}) {
    // 1. Saved thumbnail file (downloaded YouTube cover art).
    final artworkPath = track.artworkPath;
    if (artworkPath != null && artworkPath.isNotEmpty && File(artworkPath).existsSync()) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Image.file(
          File(artworkPath),
          width: size,
          height: size,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => _networkOrFallback(track, fallback, size: size, radius: radius),
        ),
      );
    }
    // 2. YouTube thumbnail URL (network image).
    final thumbnailUrl = track.thumbnailUrl;
    if (thumbnailUrl != null && thumbnailUrl.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Image.network(
          thumbnailUrl,
          width: size,
          height: size,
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
          borderRadius: BorderRadius.circular(radius),
          child: Image.memory(
            picture,
            width: size,
            height: size,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => _networkOrFallback(track, fallback, size: size, radius: radius),
          ),
        );
      },
    );
  }

  Widget _networkOrFallback(LibraryTrack track, Widget fallback, {double? size, double radius = 20}) {
    final thumbnailUrl = track.thumbnailUrl;
    if (thumbnailUrl != null && thumbnailUrl.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Image.network(
          thumbnailUrl,
          width: size,
          height: size,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => fallback,
        ),
      );
    }
    return fallback;
  }

  /// Full-bleed artwork for the fullscreen lyrics background (no border radius).
  Widget _coverImageFill(LibraryTrack track) {
    final fallback = TrackArtwork(track: track, size: double.infinity, radius: 0);
    final artworkPath = track.artworkPath;
    if (artworkPath != null && artworkPath.isNotEmpty && File(artworkPath).existsSync()) {
      return Image.file(
        File(artworkPath),
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => _networkOrFallbackFill(track, fallback),
      );
    }
    final thumbnailUrl = track.thumbnailUrl;
    if (thumbnailUrl != null && thumbnailUrl.isNotEmpty) {
      return Image.network(
        thumbnailUrl,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => fallback,
      );
    }
    return FutureBuilder<AudioTagInfo?>(
      future: _artworkFuture,
      builder: (context, snapshot) {
        final picture = snapshot.data?.picture;
        if (picture == null || picture.isEmpty) return fallback;
        return Image.memory(
          picture,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => _networkOrFallbackFill(track, fallback),
        );
      },
    );
  }

  Widget _networkOrFallbackFill(LibraryTrack track, Widget fallback) {
    final thumbnailUrl = track.thumbnailUrl;
    if (thumbnailUrl != null && thumbnailUrl.isNotEmpty) {
      return Image.network(
        thumbnailUrl,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => fallback,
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
                const Text('No lyrics/captions found'),
                const SizedBox(height: 6),
                const Text(
                  'Tried embedded lyrics and an online search.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: SonoraColors.muted, fontSize: 11.5),
                ),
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
            durationSeconds:
                track.durationMs > 0 ? (track.durationMs / 1000).round() : 0,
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
          icon: Icon(Icons.shuffle_rounded),
          color: player.shuffleEnabled
              ? context.palette.accent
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
                backgroundColor: context.palette.accent,
                foregroundColor: SonoraColors.background,
                fixedSize: const Size(74, 74),
              ),
              icon: AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                switchInCurve: Curves.easeOutBack,
                switchOutCurve: Curves.easeIn,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: ScaleTransition(scale: animation, child: child),
                ),
                child: Icon(
                  playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  key: ValueKey<bool>(playing),
                ),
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
          color: repeatActive ? context.palette.accent : SonoraColors.muted,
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
                Icon(
                  Icons.queue_music_rounded,
                  size: 20,
                  color: context.palette.accent,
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
                    ? Icon(
                        Icons.graphic_eq_rounded,
                        color: context.palette.accent,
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
                  color: isCurrent ? context.palette.accent : SonoraColors.text,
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

/// Adapts just_audio to flutter_lyric's [LyricProgressSource] so synced
/// lyrics are driven by the player's own clock instead of a polled
/// position stream. While playing, the lyric controller samples
/// [position] on every display frame; [position] itself is just_audio's
/// interpolated clock (extrapolated from the platform player), held
/// monotonic so a transient stale platform reading right after play/seek
/// cannot rewind the highlighted line and then re-advance it late.
/// [changes] republishes player events and position discontinuities
/// (seeks) so seeks while paused still land immediately.
class _PlayerLyricProgressSource implements LyricProgressSource {
  _PlayerLyricProgressSource(this._player);

  final AudioPlayer _player;
  Duration? _floor;
  AudioSource? _audioSource;
  int? _index;
  ProcessingState? _processingState;
  int _listeners = 0;

  /// Drops the monotonic floor whenever the timeline itself changes
  /// (new source/index, or entering/leaving loading), so a previous
  /// track's position can never floor the new track's lyrics.
  void _checkTimeline() {
    final state = _player.processingState;
    if (!identical(_audioSource, _player.audioSource) ||
        _index != _player.currentIndex ||
        state == ProcessingState.idle ||
        state == ProcessingState.loading ||
        _processingState == ProcessingState.idle ||
        _processingState == ProcessingState.loading) {
      _floor = null;
    }
    _audioSource = _player.audioSource;
    _index = _player.currentIndex;
    _processingState = state;
  }

  @override
  Duration get position {
    _checkTimeline();
    final held = monotonicLyricPosition(_floor, _player.position);
    _floor = held;
    return held;
  }

  @override
  bool get isAdvancing =>
      _player.playing && _player.processingState == ProcessingState.ready;

  @override
  Stream<void> get changes => _changes;

  late final Stream<void> _changes = Stream<void>.multi((events) {
    // A seek may have happened while no controller was listening.
    if (_listeners++ == 0) _floor = null;
    final updates = _player.playerEventStream.listen(
      (_) {
        _checkTimeline();
        events.add(null);
      },
      onError: events.addError,
      onDone: events.close,
    );
    final jumps = _player.positionDiscontinuityStream.listen(
      (_) {
        _floor = null;
        events.add(null);
      },
      onError: events.addError,
    );
    events.onCancel = () async {
      _listeners--;
      await Future.wait([updates.cancel(), jumps.cancel()]);
    };
  }, isBroadcast: true);
}

class _LyricsPanel extends StatefulWidget {
  const _LyricsPanel({
    super.key,
    required this.result,
    required this.player,
    required this.durationSeconds,
    this.transparent = false,
  });

  final LyricsResult result;
  final PlayerService player;
  final int durationSeconds;
  final bool transparent;

  @override
  State<_LyricsPanel> createState() => _LyricsPanelState();
}

class _LyricsPanelState extends State<_LyricsPanel> {
  LyricController? _controller;

  /// Track duration in seconds for synthesizing timing when only plain
  /// lyrics were found. Falls back to the result/player duration when the
  /// caller does not know it.
  int get _durationSeconds {
    var seconds = widget.durationSeconds;
    if (seconds <= 0) seconds = widget.result.durationSeconds;
    if (seconds <= 0) seconds = widget.player.player.duration?.inSeconds ?? 0;
    return seconds;
  }

  @override
  void initState() {
    super.initState();
    // Canonical enhanced LRC (word tags preserved, [offset:] applied). When
    // real word tags exist, convert to QRC so the view gets genuine per-word
    // timing; line-only lyrics stay plain LRC and highlight by line. When no
    // real synced source exists at all, fall back to a synthesized timing over
    // the plain lines so the lyrics still move.
    final synced = normalizeSyncedLrc(widget.result.synced);
    final totalMs = _durationSeconds > 0 ? _durationSeconds * 1000 : null;
    final qrc = qrcFromEnhancedLrc(synced, totalDurationMs: totalMs);
    var feed = qrc ?? synced;
    if (feed == null || feed.isEmpty) {
      final plain = stripPlainTimestamps(widget.result.plain) ??
          stripPlainTimestamps(widget.result.synced);
      feed = synthesizeSyncedLrc(plain, _durationSeconds);
    }
    if (feed != null && feed.isNotEmpty) {
      // Feed lyrics straight from the player's own clock via a progress
      // source: flutter_lyric then samples the (interpolated) just_audio
      // position on every display frame while playing, so a line becomes
      // active on the exact frame its timestamp is reached. The previous
      // manual wiring only updated on the ≤200ms position-stream ticks
      // (and never marked the position as advancing, so the per-frame
      // sampler stayed off), making every line land late.
      _controller =
          LyricController(
            progressSource: _PlayerLyricProgressSource(widget.player.player),
          )..load(feed);
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) {
      // No synced text and no duration to synthesize from: clean plain lyrics.
      final plain = stripPlainTimestamps(widget.result.plain) ??
          stripPlainTimestamps(widget.result.synced);
      return _plainLyrics(plain ?? '');
    }

    return LyricView(
      controller: controller,
      preset: _lyricPresetFor(SonoraPalette.of(context)),
      onLineTap: (line) => widget.player.seek(line.seekPosition),
    );
  }

  /// Selectable, timestamp-free full lyrics — reused for both inline and
  /// fullscreen (transparent) surfaces.
  Widget _plainLyrics(String text) {
    return Container(
      width: double.infinity,
      padding: widget.transparent ? EdgeInsets.zero : const EdgeInsets.all(16),
      decoration: widget.transparent
          ? null
          : BoxDecoration(
              color: SonoraColors.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: SonoraColors.border),
            ),
      child: SingleChildScrollView(
        child: SelectableText(
          text,
          style: TextStyle(
            color: widget.transparent ? Colors.white : SonoraColors.text,
            fontSize: widget.transparent ? 20 : 15,
            height: 1.6,
            fontWeight: widget.transparent ? FontWeight.w600 : FontWeight.w400,
          ),
          textAlign: widget.transparent ? TextAlign.center : TextAlign.start,
        ),
      ),
    );
  }
}
