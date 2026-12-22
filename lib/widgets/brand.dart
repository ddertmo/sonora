import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../error_mapper.dart';
import '../models.dart';
import '../theme.dart';

class SonoraLogo extends StatelessWidget {
  const SonoraLogo({super.key, this.size = 48});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: context.palette.gradient,
        borderRadius: BorderRadius.circular(size * 0.28),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: context.palette.secondaryAccent.withValues(alpha: 0.28),
            blurRadius: size * 0.45,
            offset: Offset(0, size * 0.12),
          ),
        ],
      ),
      child: Icon(
        Icons.music_note_rounded,
        color: SonoraColors.background,
        size: size * 0.58,
      ),
    );
  }
}

class GradientText extends StatelessWidget {
  const GradientText(this.text, {super.key, this.style});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final effective = (style ?? Theme.of(context).textTheme.headlineSmall!)
        .copyWith(color: Colors.white);
    return ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (bounds) =>
          context.palette.gradient.createShader(bounds),
      child: Text(text, style: effective),
    );
  }
}

class SurfaceCard extends StatelessWidget {
  const SurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.color = SonoraColors.surface,
    this.borderColor = SonoraColors.border,
    this.radius = 20,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color color;
  final Color borderColor;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: BorderSide(color: borderColor),
    );
    final content = Padding(padding: padding, child: child);
    return Material(
      color: color,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: onTap == null
          ? content
          : InkWell(onTap: onTap, child: content),
    );
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      subtitle!,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    required this.icon,
    required this.value,
    required this.label,
  });

  final IconData icon;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        decoration: BoxDecoration(
          color: SonoraColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: SonoraColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Icon(icon, size: 18, color: context.palette.accent),
            const SizedBox(height: 8),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 18,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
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
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
      child: Column(
        children: <Widget>[
          Container(
            width: 62,
            height: 62,
            decoration: BoxDecoration(
              color: SonoraColors.surfaceAlt,
              shape: BoxShape.circle,
              border: Border.all(color: SonoraColors.border),
            ),
            child: Icon(icon, color: context.palette.accent, size: 28),
          ),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (action != null) ...<Widget>[
            const SizedBox(height: 14),
            action!,
          ],
        ],
      ),
    );
  }
}

class ErrorBanner extends StatelessWidget {
  const ErrorBanner({super.key, required this.error, this.onDismiss});

  final MappedError error;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      borderColor: SonoraColors.danger.withValues(alpha: 0.55),
      color: SonoraColors.danger.withValues(alpha: 0.07),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(
                error.canceled
                    ? Icons.stop_circle_outlined
                    : Icons.error_outline_rounded,
                color: error.canceled ? SonoraColors.muted : SonoraColors.danger,
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      error.title,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      error.message,
                      style: const TextStyle(
                        color: SonoraColors.muted,
                        fontSize: 12.5,
                        height: 1.35,
                      ),
                    ),
                    if (error.diagnostics.trim().isNotEmpty)
                      const Padding(
                        padding: EdgeInsets.only(top: 4),
                        child: Text(
                          'Details in Settings → Diagnostics',
                          style: TextStyle(
                            color: SonoraColors.muted,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (onDismiss != null)
                IconButton(
                  onPressed: onDismiss,
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close, size: 18),
                  color: SonoraColors.muted,
                  tooltip: 'Dismiss',
                ),
            ],
          ),
          if (error.diagnostics.trim().isNotEmpty) ...<Widget>[
            const SizedBox(height: 4),
            Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: EdgeInsets.zero,
                iconColor: SonoraColors.muted,
                collapsedIconColor: SonoraColors.muted,
                title: const Text(
                  'Diagnostics',
                  style: TextStyle(
                    fontSize: 12,
                    color: SonoraColors.muted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                children: <Widget>[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: SonoraColors.background.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: SelectableText(
                      error.diagnostics,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 10.5,
                        height: 1.4,
                        color: SonoraColors.muted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class FormatSelector extends StatelessWidget {
  const FormatSelector({
    super.key,
    required this.selected,
    required this.onSelected,
    this.enabled = true,
  });

  final AudioFormat selected;
  final ValueChanged<AudioFormat> onSelected;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: AudioFormat.values.map((format) {
        return ChoiceChip(
          label: Text(format.label),
          selected: format == selected,
          showCheckmark: false,
          onSelected: enabled ? (_) => onSelected(format) : null,
        );
      }).toList(growable: false),
    );
  }
}

class BitrateSelector extends StatelessWidget {
  const BitrateSelector({
    super.key,
    required this.format,
    required this.selected,
    required this.onSelected,
    this.enabled = true,
  });

  final AudioFormat format;
  final int selected;
  final ValueChanged<int> onSelected;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    if (!format.usesBitrate) {
      return const Text(
        'Lossless format — bitrate is not used.',
        style: TextStyle(color: SonoraColors.muted, fontSize: 12),
      );
    }
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: supportedBitrates.map((bitrate) {
        return ChoiceChip(
          label: Text('${bitrate}k'),
          selected: bitrate == selected,
          showCheckmark: false,
          onSelected: enabled ? (_) => onSelected(bitrate) : null,
        );
      }).toList(growable: false),
    );
  }
}

class OperationProgressCard extends StatelessWidget {
  const OperationProgressCard({
    super.key,
    required this.progress,
    this.onCancel,
    this.cancelLabel = 'Cancel',
    this.canceling = false,
  });

  final OperationProgress progress;
  final VoidCallback? onCancel;
  final String cancelLabel;
  final bool canceling;

  @override
  Widget build(BuildContext context) {
    final label = switch (progress.phase) {
      ProgressPhase.idle => 'Waiting',
      ProgressPhase.searching => 'Searching',
      ProgressPhase.fetching => 'Fetching info',
      ProgressPhase.downloading => 'Downloading audio',
      ProgressPhase.converting => 'Converting',
      ProgressPhase.finishing => 'Finishing touches',
      ProgressPhase.saving => 'Saving to library',
      ProgressPhase.done => 'Finished',
    };
    final eta = progress.etaSeconds;
    final detail = progress.line?.trim();
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              Text(
                '${progress.percent}%',
                style: const TextStyle(
                  color: context.palette.accent,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: progress.fraction.clamp(0.0, 1.0).toDouble(),
              minHeight: 8,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  detail == null || detail.isEmpty
                      ? (eta != null && eta > 0
                          ? 'About ${formatDuration(eta * 1000)} remaining'
                          : 'Working…')
                      : detail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: SonoraColors.muted,
                    fontSize: 11.5,
                  ),
                ),
              ),
              if (onCancel != null)
                TextButton(
                  onPressed: canceling ? null : onCancel,
                  child: Text(canceling ? 'Canceling…' : cancelLabel),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class TrackArtwork extends StatelessWidget {
  const TrackArtwork({
    super.key,
    required this.track,
    this.size = 56,
    this.radius = 12,
  });

  final LibraryTrack track;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    Widget fallback() {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(gradient: context.palette.gradient),
        child: Icon(
          Icons.music_note_rounded,
          color: SonoraColors.background,
          size: size * 0.44,
        ),
      );
    }

    Widget image;
    final artwork = track.artworkPath;
    if (artwork != null && artwork.isNotEmpty) {
      if (artwork.startsWith('http://') || artwork.startsWith('https://')) {
        image = Image.network(
          artwork,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => fallback(),
        );
      } else if (File(artwork).existsSync()) {
        image = Image.file(
          File(artwork),
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => fallback(),
        );
      } else {
        image = fallback();
      }
    } else {
      image = fallback();
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(width: size, height: size, child: image),
    );
  }
}

class StatusPill extends StatelessWidget {
  const StatusPill({super.key, required this.status});

  final TaskStatus status;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (status) {
      TaskStatus.queued => ('Queued', SonoraColors.muted),
      TaskStatus.running => ('Running', context.palette.accent),
      TaskStatus.completed => ('Done', SonoraColors.success),
      TaskStatus.failed => ('Failed', SonoraColors.danger),
      TaskStatus.canceled => ('Canceled', SonoraColors.muted),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 10,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

void showSonoraSnack(
  BuildContext context,
  String message, {
  bool isError = false,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Row(
          children: <Widget>[
            Icon(
              isError ? Icons.error_outline : Icons.check_circle_outline,
              color: isError ? SonoraColors.danger : SonoraColors.success,
              size: 18,
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(message)),
          ],
        ),
      ),
    );
}

String relativeTime(DateTime date) {
  final diff = DateTime.now().difference(date);
  if (diff.inMinutes < 1) return 'just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  if (diff.inDays < 7) return '${diff.inDays}d ago';
  return '${date.year}-${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
}
