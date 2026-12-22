import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../models.dart';
import '../theme.dart';
import 'brand.dart';

/// Prevents two listeners (a screen and the global shell) from opening the same
/// completion modal at the same time.
class SonoraModalGate {
  SonoraModalGate._();

  static int _open = 0;

  static bool get isShowing => _open > 0;

  static void _begin() => _open++;

  static void _end() {
    if (_open > 0) _open--;
  }
}

Future<void> showSonoraErrorModal(
  BuildContext context, {
  String? title,
  required String message,
  String? details,
  Future<void> Function()? onRetry,
  String primaryActionLabel = 'Retry',
  Future<void> Function()? onPrimary,
  String onPrimaryLabel = 'Continue',
}) async {
  SonoraModalGate._begin();
  try {
    await showDialog<void>(
      context: context,
      useRootNavigator: true,
      builder: (dialogContext) {
        return _ModalFrame(
          accent: SonoraColors.danger,
          icon: Icons.error_outline_rounded,
          title: title ?? 'Something went wrong',
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                message,
                style: const TextStyle(
                  color: SonoraColors.muted,
                  fontSize: 13,
                  height: 1.45,
                ),
              ),
              if (details != null && details.trim().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Theme(
                    data: Theme.of(dialogContext).copyWith(
                      dividerColor: Colors.transparent,
                    ),
                    child: ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      childrenPadding: EdgeInsets.zero,
                      iconColor: SonoraColors.muted,
                      collapsedIconColor: SonoraColors.muted,
                      title: const Text(
                        'Details',
                        style: TextStyle(
                          color: SonoraColors.muted,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      children: <Widget>[
                        Container(
                          width: double.infinity,
                          constraints: const BoxConstraints(maxHeight: 180),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: SonoraColors.background.withValues(
                              alpha: 0.75,
                            ),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: SingleChildScrollView(
                            child: SelectableText(
                              details,
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 10.5,
                                height: 1.4,
                                color: SonoraColors.muted,
                              ),
                            ),
                          ),
                        ),
                        Align(
                          alignment: Alignment.centerRight,
                          child: _CopyDetailsButton(text: details),
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: <Widget>[
                  TextButton(
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    child: const Text('Dismiss'),
                  ),
                  if (onPrimary != null) ...<Widget>[
                    const SizedBox(width: 6),
                    OutlinedButton(
                      onPressed: () {
                        Navigator.of(dialogContext).pop();
                        unawaited(onPrimary());
                      },
                      child: Text(onPrimaryLabel),
                    ),
                  ],
                  if (onRetry != null) ...<Widget>[
                    const SizedBox(width: 6),
                    FilledButton(
                      onPressed: () {
                        Navigator.of(dialogContext).pop();
                        unawaited(onRetry());
                      },
                      child: Text(primaryActionLabel),
                    ),
                  ],
                ],
              ),
            ],
          ),
        );
      },
    );
  } finally {
    SonoraModalGate._end();
  }
}

Future<void> showSonoraSuccessModal(
  BuildContext context, {
  required LibraryTrack track,
  String? title,
  String? subtitle,
  String? footnote,
  VoidCallback? onPlay,
  Future<void> Function()? onShare,
}) async {
  SonoraModalGate._begin();
  try {
    await showDialog<void>(
      context: context,
      useRootNavigator: true,
      builder: (dialogContext) {
        final location = resolvePublicLocation(track);
        final note = footnote?.trim();
        return _ModalFrame(
          accent: SonoraColors.success,
          icon: Icons.check_circle_rounded,
          title: title ?? 'Saved',
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  TrackArtwork(track: track, size: 64, radius: 14),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          track.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          track.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: SonoraColors.muted,
                            fontSize: 11.5,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          subtitle ?? location,
                          style: const TextStyle(
                            color: SonoraColors.success,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (note != null && note.isNotEmpty) ...<Widget>[
                          const SizedBox(height: 4),
                          Text(
                            note,
                            style: const TextStyle(
                              color: SonoraColors.muted,
                              fontSize: 11.5,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: <Widget>[
                  if (onPlay != null)
                    FilledButton.icon(
                      onPressed: () {
                        Navigator.of(dialogContext).pop();
                        onPlay();
                      },
                      icon: const Icon(Icons.play_arrow_rounded, size: 19),
                      label: const Text('Play'),
                    ),
                  if (onPlay != null && onShare != null)
                    const SizedBox(width: 8),
                  if (onShare != null)
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(dialogContext).pop();
                        unawaited(onShare());
                      },
                      icon: const Icon(Icons.ios_share_rounded, size: 17),
                      label: const Text('Share'),
                    ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    child: const Text('Done'),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  } finally {
    SonoraModalGate._end();
  }
}

Future<bool> showSonoraConfirmModal(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Delete',
  String cancelLabel = 'Keep',
  bool destructive = true,
}) async {
  SonoraModalGate._begin();
  try {
    final result = await showDialog<bool>(
      context: context,
      useRootNavigator: true,
      builder: (dialogContext) {
        return _ModalFrame(
          accent: destructive ? SonoraColors.danger : context.palette.accent,
          icon: destructive
              ? Icons.delete_outline_rounded
              : Icons.help_outline_rounded,
          title: title,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                message,
                style: const TextStyle(
                  color: SonoraColors.muted,
                  fontSize: 13,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: <Widget>[
                  TextButton(
                    onPressed: () => Navigator.of(dialogContext).pop(false),
                    child: Text(cancelLabel),
                  ),
                  const SizedBox(width: 6),
                  FilledButton(
                    onPressed: () => Navigator.of(dialogContext).pop(true),
                    style: destructive
                        ? FilledButton.styleFrom(
                            backgroundColor: SonoraColors.danger,
                            foregroundColor: Colors.white,
                          )
                        : null,
                    child: Text(confirmLabel),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
    return result ?? false;
  } finally {
    SonoraModalGate._end();
  }
}

class _ModalFrame extends StatelessWidget {
  const _ModalFrame({
    required this.accent,
    required this.icon,
    required this.title,
    required this.child,
  });

  final Color accent;
  final IconData icon;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.sizeOf(context);
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: Container(
        constraints: BoxConstraints(maxWidth: 460, maxHeight: media.height * 0.84),
        decoration: BoxDecoration(
          color: SonoraColors.surface,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: accent.withValues(alpha: 0.4)),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(icon, color: accent, size: 21),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              // Give any inner ListTile a Material ancestor so its ink splash
              // is not hidden by the decorated dialog container.
              Material(type: MaterialType.transparency, child: child),
            ],
          ),
        ),
      ),
    );
  }
}

class _CopyDetailsButton extends StatefulWidget {
  const _CopyDetailsButton({required this.text});

  final String text;

  @override
  State<_CopyDetailsButton> createState() => _CopyDetailsButtonState();
}

class _CopyDetailsButtonState extends State<_CopyDetailsButton> {
  bool _copied = false;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.text));
    if (!mounted) return;
    setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      onPressed: _copy,
      icon: Icon(
        _copied ? Icons.check_rounded : Icons.copy_rounded,
        size: 16,
      ),
      label: Text(_copied ? 'Copied' : 'Copy'),
    );
  }
}
