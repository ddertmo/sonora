import 'package:material_ui/material_ui.dart';

import '../next_post_preview.dart';
import '../theme.dart';
import 'brand.dart';

/// Schedule card for the next post preview. The floating message and this card
/// show the same alert text and posting status.
class NextPostPreviewCard extends StatelessWidget {
  const NextPostPreviewCard({
    super.key,
    required this.preview,
    required this.now,
    this.showAlert = false,
    this.onChange,
    this.onRegenerate,
    this.onKeep,
    this.onDismiss,
  });

  final NextPostPreview preview;
  final DateTime now;
  final bool showAlert;
  final VoidCallback? onChange;
  final VoidCallback? onRegenerate;
  final VoidCallback? onKeep;
  final VoidCallback? onDismiss;

  Future<void> _handleRegenerate(BuildContext context) async {
    if (!preview.ownerScheduled) {
      onRegenerate?.call();
      return;
    }
    // true = Regenerate, false = Keep, null = Cancel.
    final choice = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Regenerate next post?'),
        content: const Text(
          'This will replace your scheduled draft with a new random gallery. Proceed?',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Regenerate'),
          ),
        ],
      ),
    );
    if (!context.mounted) return;
    if (choice == true) {
      onRegenerate?.call();
    } else if (choice == false) {
      onKeep?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(
                Icons.schedule_rounded,
                color: SonoraColors.yellow,
                size: 18,
              ),
              const SizedBox(width: 8),
              Text('Next post', style: theme.textTheme.titleMedium),
            ],
          ),
          if (showAlert) ...<Widget>[
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    nextPostAlertText(preview),
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
                TextButton(
                  onPressed: onDismiss,
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  child: const Text('Dismiss'),
                ),
              ],
            ),
          ],
          if (shouldShowPostingStatus(now, preview)) ...<Widget>[
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                const Icon(
                  Icons.send_rounded,
                  color: SonoraColors.yellow,
                  size: 16,
                ),
                const SizedBox(width: 6),
                Text(
                  postingStatusText(preview),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: SonoraColors.yellow,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              OutlinedButton(
                onPressed: onChange,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                ),
                child: const Text('Change'),
              ),
              OutlinedButton(
                onPressed: () => _handleRegenerate(context),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                ),
                child: const Text('Regenerate'),
              ),
              TextButton(
                onPressed: onKeep,
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                ),
                child: const Text('Keep'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
