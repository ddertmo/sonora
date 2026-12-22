import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../app_scope.dart';
import '../models.dart';
import '../theme.dart';
import '../url_validator.dart';
import '../widgets/brand.dart';
import 'downloader_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.onOpenConverter,
    required this.onOpenLibrary,
  });

  final VoidCallback onOpenConverter;
  final VoidCallback onOpenLibrary;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final TextEditingController _urlController = TextEditingController();

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim();
    if (text == null || text.isEmpty) {
      if (!mounted) return;
      showSonoraSnack(context, 'Clipboard is empty.', isError: true);
      return;
    }
    _urlController.text = text;
    setState(() {});
  }

  void _submit([String? value]) {
    final raw = (value ?? _urlController.text).trim();
    final validation = validateMediaUrl(raw);
    if (!validation.isValid) {
      showSonoraSnack(
        context,
        validation.error ?? 'That link is not valid.',
        isError: true,
      );
      return;
    }
    final url = validation.normalizedUrl ?? raw;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DownloaderScreen(initialUrl: url),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final services = SonoraScope.of(context);
    final library = services.library;
    final history = services.history;
    final manager = services.jobManager;

    return SafeArea(
      bottom: false,
      child: ListenableBuilder(
        listenable: Listenable.merge(<Listenable>[library, history, manager]),
        builder: (context, _) {
          final recent = library.tracks.take(8).toList(growable: false);
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
            children: <Widget>[
              Row(
                children: <Widget>[
                  const SonoraLogo(size: 46),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        GradientText(
                          'Sonora',
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                        const Text(
                          'Paste. Download. Listen.',
                          style: TextStyle(
                            color: SonoraColors.muted,
                            fontSize: 12.5,
                            letterSpacing: 0.2,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: widget.onOpenLibrary,
                    icon: const Icon(Icons.library_music_outlined),
                    tooltip: 'Library',
                    color: SonoraColors.muted,
                  ),
                ],
              ),
              const SizedBox(height: 22),
              _UrlHeroCard(
                controller: _urlController,
                onPaste: _paste,
                onClear: () {
                  _urlController.clear();
                  setState(() {});
                },
                onSubmit: _submit,
                enabled: !manager.isBusy,
              ),
              const SizedBox(height: 18),
              Row(
                children: <Widget>[
                  StatTile(
                    icon: Icons.graphic_eq_rounded,
                    value: '${library.tracks.length}',
                    label: 'Tracks',
                  ),
                  const SizedBox(width: 8),
                  StatTile(
                    icon: Icons.sd_storage_outlined,
                    value: formatBytes(library.storageBytes),
                    label: 'Storage',
                  ),
                  const SizedBox(width: 8),
                  StatTile(
                    icon: Icons.download_done_rounded,
                    value: '${history.completedDownloadCount}',
                    label: 'Downloads',
                  ),
                ],
              ),
              const SizedBox(height: 24),
              SectionHeader(
                title: 'Recently added',
                subtitle: 'Files in your Sonora library',
                trailing: TextButton(
                  onPressed: widget.onOpenLibrary,
                  child: const Text('See all'),
                ),
              ),
              if (recent.isEmpty)
                const SurfaceCard(
                  child: EmptyState(
                    icon: Icons.music_off_rounded,
                    title: 'Nothing here yet',
                    message:
                        'Paste a link above or convert a local file to start your library.',
                  ),
                )
              else
                SizedBox(
                  height: 186,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: recent.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 10),
                    itemBuilder: (context, index) {
                      final track = recent[index];
                      return SizedBox(
                        width: 150,
                        child: SurfaceCard(
                          padding: const EdgeInsets.all(10),
                          onTap: () {
                            services.player.setQueue(
                              recent,
                              initialIndex: index,
                            );
                          },
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Center(
                                child: TrackArtwork(
                                  track: track,
                                  size: 126,
                                  radius: 14,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                track.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12.5,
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
                      );
                    },
                  ),
                ),
              const SizedBox(height: 24),
              SectionHeader(
                title: 'Quick converter',
                subtitle: 'Turn any audio or video file into your format',
              ),
              SurfaceCard(
                onTap: widget.onOpenConverter,
                child: Row(
                  children: <Widget>[
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        gradient: context.palette.gradient,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(
                        Icons.swap_horiz_rounded,
                        color: SonoraColors.background,
                      ),
                    ),
                    const SizedBox(width: 14),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            'Convert a local file',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'MP3 · M4A · WAV · FLAC · AAC · OPUS',
                            style: TextStyle(
                              color: SonoraColors.muted,
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.arrow_forward_ios_rounded,
                      size: 16,
                      color: SonoraColors.muted,
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _UrlHeroCard extends StatelessWidget {
  const _UrlHeroCard({
    required this.controller,
    required this.onPaste,
    required this.onClear,
    required this.onSubmit,
    this.enabled = true,
  });

  final TextEditingController controller;
  final VoidCallback onPaste;
  final VoidCallback onClear;
  final ValueChanged<String?> onSubmit;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: context.palette.accent.withValues(alpha: 0.22)),
        gradient: const LinearGradient(
          colors: <Color>[Color(0xFF1C1A12), Color(0xFF15151D)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: context.palette.secondaryAccent.withValues(alpha: 0.08),
            blurRadius: 28,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: context.palette.accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.auto_awesome_rounded,
                  color: context.palette.accent,
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              const Text(
                'START A DOWNLOAD',
                style: TextStyle(
                  color: context.palette.accent,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.2,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Paste a link. Get clean audio.',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                ),
          ),
          const SizedBox(height: 4),
          const Text(
            'YouTube videos, Shorts, and direct audio or video URLs.',
            style: TextStyle(color: SonoraColors.muted, fontSize: 12),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: controller,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.go,
            onSubmitted: onSubmit,
            onChanged: (_) {},
            decoration: InputDecoration(
              hintText: 'https://youtube.com/watch?v=…',
              prefixIcon: const Icon(Icons.link_rounded),
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  IconButton(
                    onPressed: onPaste,
                    icon: const Icon(Icons.content_paste_rounded, size: 19),
                    tooltip: 'Paste',
                  ),
                  IconButton(
                    onPressed: onClear,
                    icon: const Icon(Icons.close_rounded, size: 18),
                    tooltip: 'Clear',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: enabled ? () => onSubmit(controller.text) : null,
              icon: const Icon(Icons.arrow_forward_rounded, size: 20),
              label: Text(enabled ? 'Fetch video' : 'Working on another job…'),
            ),
          ),
        ],
      ),
    );
  }
}
