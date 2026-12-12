import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../audius_service.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets/brand.dart';

/// Audius-powered discovery: search public Audius tracks, stream a preview
/// in the player, or download publicly downloadable tracks into the library.
class DiscoverScreen extends StatefulWidget {
  const DiscoverScreen({super.key});

  @override
  State<DiscoverScreen> createState() => _DiscoverScreenState();
}

class _DiscoverScreenState extends State<DiscoverScreen> {
  final TextEditingController _searchController = TextEditingController();
  List<AudiusTrack> _results = const <AudiusTrack>[];
  bool _loading = false;
  bool _searched = false;
  String? _error;
  String? _busyId;
  final Map<String, double?> _downloadProgress = <String, double?>{};

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final query = _searchController.text.trim();
    if (query.isEmpty) {
      showSonoraSnack(
        context,
        'Type a song or artist to search Audius.',
        isError: true,
      );
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await SonoraScope.of(context).audius.search(query);
      if (!mounted) return;
      setState(() {
        _results = results;
        _searched = true;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error is AudiusException
            ? error.message
            : 'Search failed. Check your connection and try again.';
        _searched = true;
        _results = const <AudiusTrack>[];
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _play(AudiusTrack track) async {
    if (_busyId != null || !track.canStream) return;
    setState(() => _busyId = track.id);
    try {
      final services = SonoraScope.of(context);
      final streamUrl = await services.audius.resolveStreamUrl(track);
      if (!mounted) return;
      await services.player.setQueue(<LibraryTrack>[
        track.previewTrack(streamUrl),
      ]);
    } catch (error) {
      if (!mounted) return;
      showSonoraSnack(
        context,
        error is AudiusException
            ? error.message
            : 'Could not play this preview.',
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _download(AudiusTrack track) async {
    if (_busyId != null || !track.canDownload) return;
    setState(() {
      _busyId = track.id;
      _downloadProgress[track.id] = null;
    });
    try {
      final services = SonoraScope.of(context);
      final file = await services.audius.download(
        track,
        onProgress: (progress) {
          if (mounted) {
            setState(() => _downloadProgress[track.id] = progress);
          }
        },
      );
      await services.library.importFile(
        file,
        title: track.title,
        artist: track.artist,
        durationMs: track.durationMs,
        sourceUrl: track.permalink.startsWith('/')
            ? 'https://audius.co${track.permalink}'
            : track.permalink,
        preferredName: '${track.artist} - ${track.title}',
      );
      try {
        await file.delete();
      } catch (_) {
        // Temp cleanup is best-effort; the library copy already exists.
      }
      if (!mounted) return;
      showSonoraSnack(context, 'Downloaded to your library.');
    } catch (error) {
      if (!mounted) return;
      showSonoraSnack(
        context,
        error is AudiusException
            ? error.message
            : 'Download failed. Please try again.',
        isError: true,
      );
    } finally {
      if (mounted) {
        setState(() {
          _busyId = null;
          _downloadProgress.remove(track.id);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Discover',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 2),
                const Text(
                  'Search Audius — stream a preview or download to your library.',
                  style: TextStyle(color: SonoraColors.muted, fontSize: 12),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 10),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _search(),
                    decoration: const InputDecoration(
                      hintText: 'Song or artist on Audius',
                      prefixIcon: Icon(Icons.search_rounded),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _loading ? null : _search,
                  child: const Text('Search'),
                ),
              ],
            ),
          ),
          Expanded(child: _buildBody()),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return ListView(
        children: <Widget>[
          EmptyState(
            icon: Icons.cloud_off_outlined,
            title: 'Search failed',
            message: _error!,
          ),
        ],
      );
    }
    if (!_searched) {
      return const ListView(
        children: <Widget>[
          EmptyState(
            icon: Icons.explore_outlined,
            title: 'Find new music',
            message:
                'Search Audius above. Public tracks can be streamed here, '
                'and downloadable ones are saved to your library.',
          ),
        ],
      );
    }
    if (_results.isEmpty) {
      return const ListView(
        children: <Widget>[
          EmptyState(
            icon: Icons.search_off_rounded,
            title: 'No results',
            message: 'Audius returned no public tracks for that search.',
          ),
        ],
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      itemCount: _results.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) => _trackCard(_results[index]),
    );
  }

  Widget _trackCard(AudiusTrack track) {
    final busy = _busyId == track.id;
    final progress = _downloadProgress[track.id];
    final downloading = _downloadProgress.containsKey(track.id);
    return SurfaceCard(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(width: 52, height: 52, child: _artwork(track)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      track.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: SonoraColors.muted,
                        fontSize: 12.5,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: <Widget>[
                        Text(
                          track.durationLabel,
                          style: const TextStyle(
                            color: SonoraColors.muted,
                            fontSize: 11.5,
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (track.canStream) const _Badge(label: 'Stream'),
                        if (track.canDownload) ...<Widget>[
                          const SizedBox(width: 6),
                          const _Badge(label: 'Download'),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              if (track.canStream)
                IconButton(
                  tooltip: 'Play preview',
                  onPressed: busy ? null : () => unawaited(_play(track)),
                  icon: busy && !downloading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.play_circle_outline),
                ),
              if (track.canDownload)
                IconButton(
                  tooltip: 'Download to library',
                  onPressed: busy ? null : () => unawaited(_download(track)),
                  icon: downloading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.download_outlined),
                ),
            ],
          ),
          if (downloading) ...<Widget>[
            const SizedBox(height: 10),
            LinearProgressIndicator(value: progress),
            const SizedBox(height: 4),
            Text(
              progress == null
                  ? 'Downloading…'
                  : 'Downloading… ${(progress * 100).round()}%',
              style: const TextStyle(color: SonoraColors.muted, fontSize: 11.5),
            ),
          ],
        ],
      ),
    );
  }

  Widget _artwork(AudiusTrack track) {
    const fallback = ColoredBox(
      color: SonoraColors.surfaceAlt,
      child: Icon(Icons.music_note_rounded, color: SonoraColors.muted),
    );
    final url = track.artworkUrl;
    if (url == null || url.isEmpty) return fallback;
    return Image.network(
      url,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => fallback,
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: SonoraColors.yellow.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: SonoraColors.yellow,
          fontSize: 10,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}
