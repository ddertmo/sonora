import 'package:material_ui/material_ui.dart';

import '../next_post_preview.dart';
import '../post_notification_service.dart';
import '../widgets/next_post_preview_card.dart';

/// Single setting-link screen for the hourly floating post confirmation.
class PostOverlayPermissionScreen extends StatefulWidget {
  PostOverlayPermissionScreen({
    super.key,
    PostNotificationBridge? bridge,
    this.controller,
  }) : bridge = bridge ?? MethodChannelPostNotificationBridge();

  final PostNotificationBridge bridge;
  final NextPostPreviewController? controller;

  @override
  State<PostOverlayPermissionScreen> createState() =>
      _PostOverlayPermissionScreenState();
}

class _PostOverlayPermissionScreenState
    extends State<PostOverlayPermissionScreen> {
  bool? _allowed;
  bool _opening = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final allowed = await widget.bridge.canDrawOverlays();
    if (!mounted) return;
    setState(() => _allowed = allowed);
    await widget.controller?.onQueueLoad();
  }

  Future<void> _openSettings() async {
    if (_opening) return;
    setState(() => _opening = true);
    await widget.bridge.openOverlaySettings();
    if (!mounted) return;
    setState(() => _opening = false);
    await _refresh();
  }

  Future<void> _showExample() {
    return widget.bridge.showPostPublished(
      title: postPublishedTitle,
      text: postPublishedText(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Post updates')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                if (_allowed == null)
                  const CircularProgressIndicator()
                else if (_allowed == false) ...<Widget>[
                  Text(
                    'Allow Saucerer to draw over other apps?',
                    style: theme.textTheme.titleLarge,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: _opening ? null : _openSettings,
                    child: const Text('Open settings'),
                  ),
                ] else ...<Widget>[
                  Text(
                    'Floating post updates are allowed.',
                    style: theme.textTheme.titleMedium,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  TextButton(
                    onPressed: _showExample,
                    child: const Text('Show example'),
                  ),
                ],
                if (widget.controller != null) ...<Widget>[
                  const SizedBox(height: 24),
                  AnimatedBuilder(
                    animation: widget.controller!,
                    builder: (context, _) {
                      final preview = widget.controller!.preview;
                      if (preview == null) return const SizedBox.shrink();
                      return NextPostPreviewCard(
                        preview: preview,
                        now: DateTime.now(),
                        showAlert: widget.controller!.alertVisible,
                        onChange: () =>
                            widget.controller!.onChange?.call(preview),
                        onRegenerate: () =>
                            widget.controller!.onRegenerate?.call(preview),
                        onKeep: widget.controller!.keep,
                        onDismiss: widget.controller!.dismissAlert,
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
