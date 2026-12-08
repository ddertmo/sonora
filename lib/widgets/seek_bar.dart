import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../player_service.dart';
import '../theme.dart';

/// Shared position slider used by the compact [PlayerBar] and the full player.
///
/// Drag state stays local so dragging never fights incoming position updates.
class SeekBar extends StatefulWidget {
  const SeekBar({
    super.key,
    required this.player,
    required this.fallbackDurationMs,
    this.compact = true,
  });

  final PlayerService player;
  final int fallbackDurationMs;
  final bool compact;

  @override
  State<SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<SeekBar> {
  double? _dragValue;

  @override
  Widget build(BuildContext context) {
    final player = widget.player;
    return StreamBuilder<Duration?>(
      stream: player.durationStream,
      initialData: Duration(milliseconds: widget.fallbackDurationMs),
      builder: (context, durationSnapshot) {
        final duration = durationSnapshot.data ??
            Duration(milliseconds: widget.fallbackDurationMs);
        final max =
            duration.inMilliseconds < 1 ? 1.0 : duration.inMilliseconds.toDouble();
        return StreamBuilder<Duration>(
          stream: player.positionStream,
          builder: (context, positionSnapshot) {
            final position = positionSnapshot.data ?? Duration.zero;
            final value =
                (_dragValue ?? position.inMilliseconds.toDouble())
                    .clamp(0.0, max)
                    .toDouble();
            return Column(
              children: <Widget>[
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: widget.compact ? 2 : 3,
                    thumbShape: RoundSliderThumbShape(
                      enabledThumbRadius: widget.compact ? 5 : 7,
                    ),
                    overlayShape: RoundSliderOverlayShape(
                      overlayRadius: widget.compact ? 12 : 18,
                    ),
                  ),
                  child: Slider(
                    value: value,
                    max: max,
                    onChanged: (next) {
                      setState(() => _dragValue = next);
                    },
                    onChangeEnd: (next) {
                      player.seek(Duration(milliseconds: next.round()));
                      setState(() => _dragValue = null);
                    },
                  ),
                ),
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: widget.compact ? 12 : 2,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: <Widget>[
                      Text(
                        formatDuration(
                          _dragValue?.round() ?? position.inMilliseconds,
                        ),
                        style: TextStyle(
                          color: SonoraColors.muted,
                          fontSize: widget.compact ? 10 : 12,
                        ),
                      ),
                      Text(
                        formatDuration(duration.inMilliseconds),
                        style: TextStyle(
                          color: SonoraColors.muted,
                          fontSize: widget.compact ? 10 : 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
