import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../theme.dart';
import '../widgets/brand.dart';
import '../widgets/seek_bar.dart';
import 'player_screen.dart';

class PlayerBar extends StatefulWidget {
  const PlayerBar({super.key});

  @override
  State<PlayerBar> createState() => _PlayerBarState();
}

class _PlayerBarState extends State<PlayerBar> {
  @override
  Widget build(BuildContext context) {
    final services = SonoraScope.of(context);
    final player = services.player;
    return ListenableBuilder(
      listenable: player,
      builder: (context, _) {
        final track = player.currentTrack;
        if (track == null) return const SizedBox.shrink();

        return Container(
      decoration: BoxDecoration(
        color: SonoraColors.surfaceAlt,
        border: const Border(top: BorderSide(color: SonoraColors.border)),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.28),
            blurRadius: 18,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(14, 8, 10, 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => openPlayerScreen(context),
            child: Row(
              children: <Widget>[
                TrackArtwork(track: track, size: 42, radius: 10),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                      Text(
                        track.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: SonoraColors.muted,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: player.hasPrevious ? player.previous : null,
                  icon: const Icon(Icons.skip_previous_rounded),
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Previous',
                ),
                StreamBuilder<PlayerState>(
                  stream: player.playerStateStream,
                  builder: (context, snapshot) {
                    final playing = snapshot.data?.playing ?? player.isPlaying;
                    return IconButton(
                      onPressed: player.togglePlayPause,
                      icon: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 200),
                        switchInCurve: Curves.easeOutBack,
                        switchOutCurve: Curves.easeIn,
                        transitionBuilder: (child, animation) => FadeTransition(
                          opacity: animation,
                          child: ScaleTransition(scale: animation, child: child),
                        ),
                        child: Icon(
                          playing
                              ? Icons.pause_circle_filled_rounded
                              : Icons.play_circle_fill_rounded,
                          key: ValueKey<bool>(playing),
                          color: context.palette.accent,
                          size: 36,
                        ),
                      ),
                      visualDensity: VisualDensity.compact,
                      tooltip: playing ? 'Pause' : 'Play',
                    );
                  },
                ),
                IconButton(
                  onPressed: player.hasNext ? player.next : null,
                  icon: const Icon(Icons.skip_next_rounded),
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Next',
                ),
              ],
            ),
          ),
          SeekBar(player: player, fallbackDurationMs: track.durationMs),
        ],
      ),
        );
      },
    );
  }
}
