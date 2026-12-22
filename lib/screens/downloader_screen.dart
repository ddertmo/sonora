import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../app_scope.dart';
import '../error_mapper.dart';
import '../job_manager.dart';
import '../lyrics_service.dart';
import '../models.dart';
import '../naming.dart';
import '../theme.dart';
import '../url_validator.dart';
import '../widgets/brand.dart';
import '../widgets/job_bar.dart';
import '../widgets/sonora_modal.dart';
import 'player_screen.dart';

class DownloaderScreen extends StatefulWidget {
  const DownloaderScreen({super.key, this.initialUrl});

  /// When supplied (for example from the Home quick-fetch card) the form opens
  /// prefilled. A null/blank value means the Download tab's root link entry.
  final String? initialUrl;

  @override
  State<DownloaderScreen> createState() => _DownloaderScreenState();
}

class _DownloaderScreenState extends State<DownloaderScreen> {
  String _url = '';
  final TextEditingController _urlController = TextEditingController();
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _artistController = TextEditingController();

  bool _started = false;
  bool _nameEdited = false;
  bool _artistEdited = false;
  bool _canceling = false;
  bool _finishing = false;
  bool _fetchLyrics = true;
  AudioFormat _format = AudioFormat.mp3;
  int _bitrate = 320;
  String? _lastSuggestedName;
  JobManager? _manager;
  String? _previewStreamUrl;
  String? _previewUrl;
  bool _previewLoading = false;
  String? _previewError;

  static String _previewIdFor(String url) => 'yt-preview:$url';

  /// Resolves the direct audio stream for preview playback in parallel with
  /// the fetch/download jobs, so the song can play while it downloads.
  /// Best-effort: failures simply hide the preview button.
  void _kickPreviewStream(String url, {bool force = false}) {
    if (url.isEmpty) return;
    if (!force && _previewUrl == url && (_previewStreamUrl != null || _previewLoading)) {
      return;
    }
    setState(() {
      _previewUrl = url;
      _previewStreamUrl = null;
      _previewLoading = true;
      _previewError = null;
    });
    unawaited(() async {
      try {
        final streamUrl =
            await SonoraScope.of(context).ytdlp.getAudioStreamUrl(url);
        if (!mounted || _previewUrl != url) return;
        setState(() {
          _previewStreamUrl = streamUrl;
          _previewLoading = false;
          _previewError = null;
        });
      } catch (e) {
        if (!mounted || _previewUrl != url) return;
        setState(() {
          _previewLoading = false;
          _previewError = 'Preview not available right now.';
        });
      }
    }());
  }

  Future<void> _playPreview(VideoInfoModel? info) async {
    final streamUrl = _previewStreamUrl;
    if (streamUrl == null || _previewUrl != _url) return;
    final services = SonoraScope.of(context);
    final title = (info?.title.trim().isNotEmpty ?? false)
        ? info!.title
        : (_nameController.text.trim().isNotEmpty
            ? _nameController.text.trim()
            : 'YouTube preview');
    final artist = info?.displayArtist ??
        (_artistController.text.trim().isNotEmpty
            ? _artistController.text.trim()
            : '');
    final track = LibraryTrack(
      id: _previewIdFor(_url),
      filePath: '',
      fileName: '$artist - $title',
      title: title,
      artist: artist,
      durationMs: (info?.durationSeconds ?? 0) * 1000,
      addedAt: DateTime.fromMillisecondsSinceEpoch(0),
      format: AudioFormat.mp3,
      sizeBytes: 0,
      sourceUrl: _url,
      thumbnailUrl: info?.thumbnail,
      streamUrl: streamUrl,
    );
    await services.player.setQueue(<LibraryTrack>[track]);
    if (!mounted) return;
    final error = services.player.error;
    if (error != null) {
      showSonoraSnack(context, error, isError: true);
    } else {
      openPlayerScreen(context);
    }
  }

  @override
  void dispose() {
    _manager?.removeListener(_onManagerChanged);
    _urlController.dispose();
    _nameController.dispose();
    _artistController.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final services = SonoraScope.of(context);
    _url = (widget.initialUrl ?? '').trim();
    _urlController.text = _url;
    final settings = services.settings.value;
    _format = settings.defaultFormat;
    _bitrate = settings.defaultBitrate;

    final manager = services.jobManager;
    _manager = manager;
    manager.addListener(_onManagerChanged);
    _syncSuggested();

    // Returning to this URL uses the cached preview; only fetch when missing.
    if (_url.isNotEmpty && manager.previewFor(_url) == null) {
      manager.enqueueFetch(_url);
    }
    if (_url.isNotEmpty) _kickPreviewStream(_url);
  }

  void _onManagerChanged() {
    if (!mounted) return;
    _syncSuggested();
  }

  void _syncSuggested() {
    final manager = _manager;
    if (manager == null || _url.isEmpty) return;
    final info = manager.previewFor(_url);
    final suggested = info?.title ?? suggestDirectMediaName(_url);
    if (suggested.isEmpty || suggested == _lastSuggestedName) return;
    _lastSuggestedName = suggested;
    if (!_nameEdited) {
      _nameController.text = suggested;
    }
    if (!_artistEdited) {
      final artist = info?.displayArtist ?? '';
      if (artist.isNotEmpty &&
          artist != 'Unknown artist' &&
          artist != _artistController.text) {
        _artistController.text = artist;
      }
    }
  }

  Future<void> _openUrl() async {
    final validation = validateMediaUrl(_urlController.text.trim());
    if (!validation.isValid) {
      showSonoraSnack(
        context,
        validation.error ?? 'That link is not valid.',
        isError: true,
      );
      return;
    }
    final url = validation.normalizedUrl ?? _urlController.text.trim();
    setState(() {
      _url = url;
      _nameEdited = false;
      _artistEdited = false;
      _lastSuggestedName = null;
    });
    _manager?.enqueueFetch(url);
    _kickPreviewStream(url);
  }

  Future<void> _pasteUrl() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim();
    if (text == null || text.isEmpty) {
      if (!mounted) return;
      showSonoraSnack(context, 'Clipboard is empty.', isError: true);
      return;
    }
    _urlController.text = text;
  }

  Future<void> _startDownload() async {
    final manager = _manager;
    if (manager == null || manager.isBusy || _url.isEmpty) return;
    final job = manager.enqueueDownload(
      url: _url,
      name: _nameController.text,
      artist: _artistController.text,
      format: _format,
      bitrate: _bitrate,
    );

    final finished = await job.done;
    if (!mounted) return;
    // Hand a playing preview over to the downloaded file mid-song.
    final finishedTrack = finished.finishedTrack;
    if (finishedTrack != null) {
      unawaited(
        SonoraScope.of(context).player.replaceTrackKeepingPosition(
              _previewIdFor(_url),
              finishedTrack,
            ),
      );
    }
    // The file is saved, but lyrics are looked up after the job completes.
    // Show the finishing step so this wait does not look frozen to the user.
    setState(() => _finishing = true);
    // Look up lyrics before consuming the alert so the automatic lookup also
    // runs when the global shell grabs the completion alert first.
    final lyrics = await _prefetchLyricsIfRequested(finished.finishedTrack);
    if (!mounted) return;
    setState(() => _finishing = false);
    final alert = manager.takeAlert(finished.id);
    if (alert == null) return;
    await _presentAlert(alert, lyrics: lyrics);
  }

  /// Returns the lookup result so the success modal can say when nothing was
  /// found. Best-effort: failures degrade to null and never block the UI.
  Future<LyricsResult?> _prefetchLyricsIfRequested(LibraryTrack? track) async {
    if (!_fetchLyrics || track == null) return null;
    try {
      return await SonoraScope.of(context).lyrics.fetchLyrics(track);
    } catch (_) {
      // Best-effort only.
      return null;
    }
  }

  Future<void> _presentAlert(
    PendingJobAlert alert, {
    LyricsResult? lyrics,
  }) async {
    final services = SonoraScope.of(context);
    final manager = services.jobManager;
    if (alert.success) {
      final track = alert.job.finishedTrack;
      if (track == null) return;
      final missingLyrics =
          _fetchLyrics && (lyrics == null || !lyrics.hasLyrics);
      await showSonoraSuccessModal(
        context,
        track: track,
        footnote: missingLyrics ? 'No lyrics/captions found' : null,
        onPlay: () {
          unawaited(services.player.setQueue(<LibraryTrack>[track]));
        },
        onShare: () => _share(track),
      );
      return;
    }
    final mapped = alert.mappedError;
    await showSonoraErrorModal(
      context,
      title: mapped?.title ?? 'Download failed',
      message: mapped?.message ??
          'Sonora could not finish this download. Check the link and try again.',
      details: mapped?.diagnostics,
      onRetry: () async {
        manager.retryJob(alert.job);
      },
    );
  }

  Future<void> _cancel() async {
    final manager = _manager;
    if (manager == null || _canceling) return;
    final job = _activeJobForUrl(manager);
    if (job == null) return;
    setState(() => _canceling = true);
    await manager.cancel(job.id);
    if (mounted) setState(() => _canceling = false);
  }

  JobHandle? _activeJobForUrl(JobManager manager) {
    for (final job in manager.activeJobs) {
      if (job.url == _url && job.type != JobType.fetch) return job;
    }
    return null;
  }

  Future<void> _share(LibraryTrack track) async {
    try {
      await SharePlus.instance.share(
        ShareParams(
          files: <XFile>[XFile(track.filePath)],
          text: '${track.title} — ${track.artist}',
          subject: track.title,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      SonoraScope.of(context).diagnostics.add(
            channel: 'share_plus',
            method: 'share',
            code: 'SHARE_ERROR',
            message: 'Sharing a downloaded track failed.',
          );
      showSonoraSnack(
        context,
        'Could not share this file. Details are in Settings → Diagnostics.',
        isError: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final services = SonoraScope.of(context);
    final manager = services.jobManager;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Download audio'),
        automaticallyImplyLeading: false,
        leading: Navigator.of(context).canPop()
            ? IconButton(
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.arrow_back_rounded),
              )
            : null,
      ),
      body: SafeArea(
        top: false,
        child: ListenableBuilder(
          listenable: Listenable.merge(<Listenable>[
            manager,
            services.settings,
          ]),
          builder: (context, _) {
            if (_url.isEmpty) return _buildLinkEntry(manager);
            final info = manager.previewFor(_url);
            final fetchJob = manager.latestJobFor(_url, JobType.fetch);
            final downloadJob = manager.latestJobFor(_url, JobType.download);
            final result = downloadJob?.downloadResult;
            final fetching = fetchJob?.isActive ?? false;
            final fetchError = fetchJob?.status == JobStatus.failed
                ? fetchJob?.mappedError
                : null;
            final busy = manager.isBusy;
            final myJob = _activeJobForUrl(manager);

            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
              children: <Widget>[
                SurfaceCard(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Row(
                    children: <Widget>[
                      const Icon(
                        Icons.link_rounded,
                        color: SonoraColors.yellow,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _url,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                _buildPreview(info, fetching, fetchError),
                if (_url.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: (_previewStreamUrl != null && _previewUrl == _url && !_previewLoading)
                          ? () => _playPreview(info)
                          : (_previewLoading ? null : () => _kickPreviewStream(_url, force: true)),
                      icon: _previewLoading
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Icon(
                              (_previewStreamUrl != null && _previewUrl == _url)
                                  ? Icons.play_arrow_rounded
                                  : Icons.refresh_rounded,
                              size: 20,
                            ),
                      label: Text(
                        _previewLoading
                            ? 'Preparing preview…'
                            : (_previewStreamUrl != null && _previewUrl == _url)
                                ? 'Play preview in app'
                                : (_previewError ?? 'Tap to prepare preview'),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                const SectionHeader(title: 'Song name'),
                TextField(
                  controller: _nameController,
                  enabled: !busy,
                  textInputAction: TextInputAction.next,
                  onChanged: (_) => _nameEdited = true,
                  decoration: const InputDecoration(
                    hintText: 'Song title',
                    helperText: 'This name is used for the file and its tags.',
                    helperMaxLines: 2,
                  ),
                ),
                const SizedBox(height: 14),
                const SectionHeader(title: 'Artist'),
                TextField(
                  controller: _artistController,
                  enabled: !busy,
                  textInputAction: TextInputAction.done,
                  onChanged: (_) => _artistEdited = true,
                  decoration: const InputDecoration(
                    hintText: 'Artist',
                    helperText: 'Used for tags and the library entry.',
                    helperMaxLines: 2,
                  ),
                ),
                const SizedBox(height: 20),
                const SectionHeader(title: 'Audio format'),
                FormatSelector(
                  selected: _format,
                  enabled: !busy,
                  onSelected: (format) => setState(() => _format = format),
                ),
                const SizedBox(height: 18),
                const SectionHeader(title: 'Bitrate (kbps)'),
                BitrateSelector(
                  format: _format,
                  selected: _bitrate,
                  enabled: !busy,
                  onSelected: (bitrate) => setState(() => _bitrate = bitrate),
                ),
                const SizedBox(height: 14),
                SurfaceCard(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  child: SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    value: _fetchLyrics,
                    onChanged: busy
                        ? null
                        : (value) => setState(() => _fetchLyrics = value),
                    title: const Text('Download lyrics when available'),
                    subtitle: const Text(
                      'Looks up lyrics after the download: the file’s own '
                      'lyrics first, then an online search by song name and '
                      'artist. Some songs have none.',
                      style: TextStyle(color: SonoraColors.muted, fontSize: 11.5),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                if (myJob != null) ...<Widget>[
                  JobProgressCard(
                    label: myJob.phaseLabel,
                    progress: myJob.type == JobType.fetch ||
                            myJob.progress <= 0.001
                        ? null
                        : myJob.progress,
                    canceling: _canceling,
                    onCancel: _canceling ? null : _cancel,
                    steps: myJob.type == JobType.download ? downloadSteps : null,
                    currentStep: myJob.currentStep,
                  ),
                  const SizedBox(height: 12),
                ],
                if (_finishing) ...<Widget>[
                  const JobProgressCard(
                    label: 'Adding lyrics, cover & tags…',
                    progress: 0.97,
                    steps: downloadSteps,
                    currentStep: 4,
                  ),
                  const SizedBox(height: 12),
                ],
                if (result != null) ...<Widget>[
                  _ResultSummary(
                    result: result,
                    onPlay: () {
                      unawaited(
                        services.player.setQueue(<LibraryTrack>[result.track]),
                      );
                    },
                    onShare: () => _share(result.track),
                  ),
                  const SizedBox(height: 12),
                ],
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: busy ? null : _startDownload,
                    icon: busy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.download_rounded, size: 20),
                    label: Text(
                      busy
                          ? 'Working…'
                          : 'Download as ${_format.label} · ${_format.usesBitrate ? '${_bitrate}k' : 'lossless'}',
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  '${saveDestinationFooter(
                    services.settings.value.saveDestination,
                    customFolderName:
                        services.settings.value.customFolderName,
                  )} '
                  'You can confirm the song name before it saves.',
                  style: const TextStyle(
                    color: SonoraColors.muted,
                    fontSize: 11,
                    height: 1.4,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildLinkEntry(JobManager manager) {
    final busy = manager.isBusy;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
      children: <Widget>[
        const SectionHeader(
          title: 'Paste a link',
          subtitle: 'YouTube videos, Shorts, or a direct audio/video URL',
        ),
        TextField(
          controller: _urlController,
          keyboardType: TextInputType.url,
          textInputAction: TextInputAction.go,
          onSubmitted: (_) => _openUrl(),
          decoration: InputDecoration(
            hintText: 'https://youtube.com/watch?v=…',
            prefixIcon: const Icon(Icons.link_rounded),
            suffixIcon: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                IconButton(
                  onPressed: _pasteUrl,
                  icon: const Icon(Icons.content_paste_rounded, size: 19),
                  tooltip: 'Paste',
                ),
                IconButton(
                  onPressed: _urlController.clear,
                  icon: const Icon(Icons.close_rounded, size: 18),
                  tooltip: 'Clear',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: busy ? null : _openUrl,
            icon: const Icon(Icons.arrow_forward_rounded, size: 20),
            label: Text(busy ? 'Working on another job…' : 'Fetch video'),
          ),
        ),
        const SizedBox(height: 22),
        const SurfaceCard(
          child: EmptyState(
            icon: Icons.download_rounded,
            title: 'Ready when you are',
            message:
                'Paste a link above to name the song and choose a format before downloading.',
          ),
        ),
      ],
    );
  }

  Widget _buildPreview(
    VideoInfoModel? info,
    bool fetching,
    MappedError? fetchError,
  ) {
    if (fetching && info == null) {
      return const SurfaceCard(
        child: Row(
          children: <Widget>[
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            SizedBox(width: 12),
            Expanded(child: Text('Fetching video details…')),
          ],
        ),
      );
    }
    if (info == null) {
      return Column(
        children: <Widget>[
          if (fetchError != null) ErrorBanner(error: fetchError),
          const SizedBox(height: 8),
          const Text(
            'Preview unavailable. You can still try the download.',
            style: TextStyle(color: SonoraColors.muted, fontSize: 11.5),
          ),
        ],
      );
    }
    return SurfaceCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              width: 126,
              height: 74,
              child: _Thumbnail(url: info.thumbnail),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  info.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                    height: 1.25,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  info.displayArtist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: SonoraColors.muted,
                    fontSize: 11.5,
                  ),
                ),
                if (info.durationSeconds > 0) ...<Widget>[
                  const SizedBox(height: 6),
                  Row(
                    children: <Widget>[
                      const Icon(
                        Icons.schedule_rounded,
                        size: 13,
                        color: SonoraColors.yellow,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        info.durationLabel,
                        style: const TextStyle(
                          color: SonoraColors.yellow,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Thumbnail extends StatelessWidget {
  const _Thumbnail({required this.url});

  final String? url;

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      decoration: const BoxDecoration(gradient: SonoraColors.accentGradient),
      child: const Icon(
        Icons.music_note_rounded,
        color: SonoraColors.background,
        size: 30,
      ),
    );
    if (url == null || url!.isEmpty) return fallback;
    return Image.network(
      url!,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => fallback,
      loadingBuilder: (context, child, progress) {
        if (progress == null) return child;
        return Container(
          color: SonoraColors.surfaceAlt,
          child: const Center(
            child: SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        );
      },
    );
  }
}

class _ResultSummary extends StatelessWidget {
  const _ResultSummary({
    required this.result,
    required this.onPlay,
    required this.onShare,
  });

  final DownloadResult result;
  final VoidCallback onPlay;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    final track = result.track;
    final location = resolvePublicLocation(track);
    return SurfaceCard(
      borderColor: SonoraColors.success.withValues(alpha: 0.45),
      color: SonoraColors.success.withValues(alpha: 0.06),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(
                Icons.check_circle_rounded,
                color: SonoraColors.success,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  location,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              StatusPill(status: TaskStatus.completed),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            track.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            '${track.format.label} · ${track.sizeLabel} · ${track.durationLabel}',
            style: const TextStyle(color: SonoraColors.muted, fontSize: 11.5),
          ),
          if (result.warnings.isNotEmpty) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              result.warnings.join(' '),
              style: const TextStyle(
                color: SonoraColors.orange,
                fontSize: 11,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              FilledButton.icon(
                onPressed: onPlay,
                icon: const Icon(Icons.play_arrow_rounded, size: 19),
                label: const Text('Play'),
              ),
              const SizedBox(width: 10),
              OutlinedButton.icon(
                onPressed: onShare,
                icon: const Icon(Icons.ios_share_rounded, size: 17),
                label: const Text('Share'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
