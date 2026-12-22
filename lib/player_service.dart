import 'dart:async';
import 'dart:io';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';

import 'models.dart';

class PlayerService extends ChangeNotifier {
  PlayerService() {
    _indexSubscription = player.currentIndexStream.listen((index) {
      if (index == null) return;
      if (index == _currentIndex) return;
      _currentIndex = index;
      notifyListeners();
    });
    _stateSubscription = player.playerStateStream.listen((_) {
      notifyListeners();
    });
    // A QS/notification play goes through audio_service ->
    // just_audio_background, which calls the native ExoPlayer directly and
    // skips the frontend AudioPlayer.play() that normally requests audio
    // focus. Re-activate the session on every not-playing -> playing
    // transition (any origin) so resuming from the media tile is audible.
    _playingSubscription = player.playingStream.listen((playing) {
      if (playing && !_wasPlaying) unawaited(_reactivateAudioSession());
      _wasPlaying = playing;
    });
  }

  final AudioPlayer player = AudioPlayer();
  final List<LibraryTrack> _queue = <LibraryTrack>[];
  StreamSubscription<int?>? _indexSubscription;
  StreamSubscription<PlayerState>? _stateSubscription;
  StreamSubscription<bool>? _playingSubscription;
  bool _wasPlaying = false;

  int _currentIndex = -1;
  bool _loading = false;
  String? _error;

  List<LibraryTrack> get queue => List<LibraryTrack>.unmodifiable(_queue);

  /// Explicit alias used by the full player screen.
  List<LibraryTrack> get queueTracks => queue;

  int get currentIndex => _currentIndex;
  bool get isLoading => _loading;
  String? get error => _error;

  bool get shuffleEnabled => player.shuffleModeEnabled;
  Stream<bool> get shuffleModeStream => player.shuffleModeEnabledStream;

  LoopMode get repeatMode => player.loopMode;
  Stream<LoopMode> get repeatModeStream => player.loopModeStream;

  LibraryTrack? get currentTrack {
    if (_currentIndex < 0 || _currentIndex >= _queue.length) return null;
    return _queue[_currentIndex];
  }

  bool get isPlaying => player.playing;
  bool get hasNext => player.hasNext;
  bool get hasPrevious => player.hasPrevious;

  Stream<Duration> get positionStream => player.positionStream;
  Stream<Duration?> get durationStream => player.durationStream;
  Stream<PlayerState> get playerStateStream => player.playerStateStream;

  Future<void> setQueue(
    List<LibraryTrack> tracks, {
    int initialIndex = 0,
    bool autoplay = true,
  }) async {
    if (tracks.isEmpty) {
      await clear();
      return;
    }

    final requested = tracks[initialIndex.clamp(0, tracks.length - 1)];
    final playable = tracks.where(_isPlayable).toList(growable: false);
    if (playable.isEmpty) {
      _error = 'These files are no longer on disk.';
      notifyListeners();
      return;
    }

    var startIndex = playable.indexWhere((track) => track.id == requested.id);
    if (startIndex < 0) startIndex = 0;

    _loading = true;
    _error = null;
    notifyListeners();
    try {
      _queue
        ..clear()
        ..addAll(playable);
      _currentIndex = startIndex;
      final sources = playable.map(_audioSource).toList(growable: false);
      await player.setAudioSources(
        sources,
        initialIndex: startIndex,
        initialPosition: Duration.zero,
      );
      if (autoplay) {
        // just_audio's play() future only completes when playback pauses or
        // ends; awaiting it here would leave the queue permanently "loading".
        unawaited(player.play());
      }
    } catch (error) {
      _error = 'Could not play this track: $error';
      _queue.clear();
      _currentIndex = -1;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  /// Library files play from disk; online previews (Audius) carry a
  /// transient [LibraryTrack.streamUrl] and play from the network.
  bool _isPlayable(LibraryTrack track) {
    if (track.streamUrl != null && track.streamUrl!.isNotEmpty) return true;
    return File(track.filePath).existsSync();
  }

  AudioSource _audioSource(LibraryTrack track) {
    final streamUrl = track.streamUrl;
    if (streamUrl != null && streamUrl.isNotEmpty) {
      return AudioSource.uri(Uri.parse(streamUrl), tag: _mediaItem(track));
    }
    return AudioSource.file(track.filePath, tag: _mediaItem(track));
  }

  MediaItem _mediaItem(LibraryTrack track) {
    final artUri = _artUri(track);
    return MediaItem(
      id: track.id,
      album: 'Sonora',
      title: track.title,
      artist: track.artist,
      duration: track.durationMs > 0 ? Duration(milliseconds: track.durationMs) : null,
      artUri: artUri,
    );
  }

  Uri? _artUri(LibraryTrack track) {
    final artworkPath = track.artworkPath;
    if (artworkPath != null && artworkPath.isNotEmpty) {
      final file = File(artworkPath);
      if (file.existsSync()) return Uri.file(file.path);
    }
    final thumbnail = track.thumbnailUrl;
    if (thumbnail != null && thumbnail.isNotEmpty) {
      final uri = Uri.tryParse(thumbnail);
      if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https')) {
        return uri;
      }
    }
    return null;
  }

  Future<void> togglePlayPause() async {
    if (player.playing) {
      await player.pause();
    } else {
      if (_queue.isEmpty) return;
      await player.play();
    }
  }

  Future<void> play() async {
    if (_queue.isNotEmpty) await player.play();
  }

  Future<void> pause() => player.pause();

  /// just_audio only requests Android audio focus from its frontend play()
  /// (via AudioSession.setActive); the native player ignores focus itself.
  /// The notification/QS play path bypasses that frontend call, so re-request
  /// focus here. setActive(true) is idempotent, so in-app play is unaffected.
  Future<void> _reactivateAudioSession() async {
    try {
      final session = await AudioSession.instance;
      await session.setActive(true);
    } catch (_) {
      // No audio session on this platform (e.g. desktop tests): ignore.
    }
  }

  Future<void> next() async {
    if (!player.hasNext) return;
    await player.seekToNext();
    await player.play();
  }

  Future<void> previous() async {
    if (!player.hasPrevious) return;
    await player.seekToPrevious();
    await player.play();
  }

  Future<void> seek(Duration position) => player.seek(position);

  /// Jumps to a queue entry and resumes playback. Used by the Up next list.
  Future<void> seekToIndex(int index) async {
    if (index < 0 || index >= _queue.length) return;
    await player.seek(Duration.zero, index: index);
    _currentIndex = index;
    notifyListeners();
    await player.play();
  }

  Future<void> setShuffleEnabled(bool enabled) async {
    await player.setShuffleModeEnabled(enabled);
    notifyListeners();
  }

  Future<void> toggleShuffle() => setShuffleEnabled(!shuffleEnabled);

  /// Cycles off -> all -> one, matching the three-state repeat button.
  Future<void> cycleRepeatMode() async {
    await player.setLoopMode(nextRepeatMode(repeatMode));
    notifyListeners();
  }

  /// Keeps the queue in sync after a library rename. A renamed current track
  /// has a new file path, so playback is stopped rather than pointing at a
  /// stale source; non-current entries are simply replaced.
  Future<void> syncLibraryTrack(String oldId, LibraryTrack updated) async {
    final index = _queue.indexWhere((track) => track.id == oldId);
    if (index < 0) return;
    final wasCurrent = _currentIndex == index;
    _queue[index] = updated;
    if (wasCurrent) {
      await clear();
    } else {
      notifyListeners();
    }
  }

  /// Swaps [oldId] for [updated] keeping the playback position and play
  /// state, for handing a streaming preview over to its downloaded file.
  /// Non-current tracks simply update in place.
  Future<void> replaceTrackKeepingPosition(
    String oldId,
    LibraryTrack updated,
  ) async {
    final index = _queue.indexWhere((track) => track.id == oldId);
    if (index < 0) return;
    final wasCurrent = _currentIndex == index;
    _queue[index] = updated;
    if (!wasCurrent) {
      notifyListeners();
      return;
    }
    if (!_isPlayable(updated)) {
      await clear();
      return;
    }
    final position = player.position;
    final wasPlaying = player.playing;
    final playable = _queue.where(_isPlayable).toList(growable: false);
    final newIndex = playable.indexWhere((track) => track.id == updated.id);
    if (newIndex < 0) {
      await clear();
      return;
    }
    try {
      await player.setAudioSources(
        playable.map(_audioSource).toList(growable: false),
        initialIndex: newIndex,
        initialPosition: position,
      );
      _currentIndex = newIndex;
      if (wasPlaying) unawaited(player.play());
    } catch (error) {
      _error = 'Could not continue playback: $error';
    }
    notifyListeners();
  }

  Future<void> clear() async {
    _queue.clear();
    _currentIndex = -1;
    _error = null;
    await player.stop();
    notifyListeners();
  }

  @override
  void dispose() {
    _indexSubscription?.cancel();
    _stateSubscription?.cancel();
    _playingSubscription?.cancel();
    player.dispose();
    super.dispose();
  }
}

/// Pure repeat-button state machine, kept outside [PlayerService] so it is
/// unit-testable without a platform player.
LoopMode nextRepeatMode(LoopMode current) => switch (current) {
      LoopMode.off => LoopMode.all,
      LoopMode.all => LoopMode.one,
      LoopMode.one => LoopMode.off,
    };

bool toggledShuffle(bool current) => !current;

/// Monotonic hold for lyric positions: players can briefly report an older
/// position right after play/seek (the extrapolated clock runs ahead of the
/// platform clock), which would make synced lyrics jump backwards and then
/// re-advance late. Holding the last shown position until the player clock
/// catches up keeps lyric lines moving forward at their exact timestamps
/// with no drift. Pure helper so the rule is unit-testable.
Duration monotonicLyricPosition(Duration? last, Duration current) =>
    (last == null || current > last) ? current : last;
