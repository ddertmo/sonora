import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../app_scope.dart';
import '../audio_metadata_service.dart';
import '../error_mapper.dart';
import '../job_manager.dart';
import '../models.dart';
import '../naming.dart';
import '../theme.dart';
import '../widgets/brand.dart';
import '../widgets/job_bar.dart';
import '../widgets/sonora_modal.dart';

class ConverterScreen extends StatefulWidget {
  const ConverterScreen({super.key});

  @override
  State<ConverterScreen> createState() => _ConverterScreenState();
}

class _ConverterScreenState extends State<ConverterScreen> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _artistController = TextEditingController();

  PickedMediaFile? _picked;
  AudioFormat _format = AudioFormat.mp3;
  int _bitrate = 320;
  bool _started = false;
  bool _canceling = false;
  bool _nameEdited = false;
  bool _artistEdited = false;
  MappedError? _error;
  JobHandle? _lastJob;

  @override
  void dispose() {
    _nameController.dispose();
    _artistController.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final settings = SonoraScope.of(context).settings.value;
    _format = settings.defaultFormat;
    _bitrate = settings.defaultBitrate;
  }

  Future<void> _pickFile() async {
    final services = SonoraScope.of(context);
    if (services.jobManager.isBusy) return;
    try {
      final picked = await services.converter.pickFile();
      if (!mounted || picked == null) return;
      setState(() {
        _picked = picked;
        _lastJob = null;
        _error = null;
        _nameEdited = false;
        _artistEdited = false;
        _nameController.text = cleanSuggestedName(picked.name);
        _artistController.clear();
      });
      unawaited(_readEmbeddedTags(services.audioMetadata, picked));
    } on SonoraException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = mapError(
          code: error.code,
          message: error.message,
          details: error.details,
          context: 'converter.pick',
        );
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = mapError(
          code: 'FILE_PICK_ERROR',
          message: error.toString(),
          context: 'converter.pick',
        );
      });
    }
  }

  Future<void> _readEmbeddedTags(
    AudioMetadataService metadataService,
    PickedMediaFile picked,
  ) async {
    final tags = metadataService.read(
      File(picked.path),
      getImage: false,
    );
    if (!mounted || _picked?.path != picked.path) return;
    final title = tags?.title?.trim();
    final artist = tags?.artist?.trim();
    if (title != null && title.isNotEmpty && !_nameEdited) {
      setState(() => _nameController.text = title);
    }
    if (artist != null && artist.isNotEmpty && !_artistEdited) {
      setState(() => _artistController.text = artist);
    }
  }

  Future<void> _convert() async {
    final picked = _picked;
    if (picked == null) return;
    final services = SonoraScope.of(context);
    final manager = services.jobManager;
    if (manager.isBusy) return;

    final job = manager.enqueueConvert(
      picked: picked,
      name: _nameController.text,
      artist: _artistController.text,
      format: _format,
      bitrate: _bitrate,
    );
    setState(() => _lastJob = job);

    final finished = await job.done;
    if (!mounted) return;
    final alert = manager.takeAlert(finished.id);
    if (alert != null) await _presentAlert(alert);
  }

  Future<void> _presentAlert(PendingJobAlert alert) async {
    final services = SonoraScope.of(context);
    final manager = services.jobManager;
    if (alert.success) {
      final track = alert.job.finishedTrack;
      if (track == null) return;
      await showSonoraSuccessModal(
        context,
        track: track,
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
      title: mapped?.title ?? 'Conversion failed',
      message: mapped?.message ??
          'Sonora could not finish this conversion. Try another file.',
      details: mapped?.diagnostics,
      onRetry: () async {
        manager.retryJob(alert.job);
      },
    );
  }

  Future<void> _cancel() async {
    final manager = SonoraScope.of(context).jobManager;
    final job = manager.currentJob;
    if (job == null || _canceling) return;
    setState(() => _canceling = true);
    await manager.cancel(job.id);
    if (mounted) setState(() => _canceling = false);
  }

  Future<void> _retry(TaskRecord task) async {
    final file = File(task.source);
    if (!file.existsSync()) {
      if (!mounted) return;
      showSonoraSnack(
        context,
        'The original file is no longer available.',
        isError: true,
      );
      return;
    }
    final picked = PickedMediaFile(
      name: task.inputLabel ?? task.title,
      path: task.source,
      sizeBytes: file.lengthSync(),
      extension: _extensionOf(task.inputLabel ?? task.source),
    );
    setState(() {
      _picked = picked;
      _format = task.format;
      _bitrate = task.bitrate;
      _error = null;
      _lastJob = null;
      _nameEdited = true;
      _artistEdited = true;
      _nameController.text = task.title;
      _artistController.text = task.artist ?? '';
    });
    await _convert();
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
            message: 'Sharing a converted track failed.',
          );
      showSonoraSnack(
        context,
        'Could not share this file. Details are in Settings → Diagnostics.',
        isError: true,
      );
    }
  }

  Future<void> _removeHistory(BuildContext context, TaskRecord task) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove from history?'),
        content: Text(
          '“${task.title}” will be removed from Recent conversions. '
          'The audio file itself is not deleted.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: SonoraColors.danger,
            ),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    SonoraScope.of(context).history.removeTask(task.id);
  }

  @override
  Widget build(BuildContext context) {
    final services = SonoraScope.of(context);
    final history = services.history;
    final manager = services.jobManager;

    return SafeArea(
      bottom: false,
      child: ListenableBuilder(
        listenable: Listenable.merge(<Listenable>[
          manager,
          services.settings,
        ]),
        builder: (context, _) {
          final picked = _picked;
          final busy = manager.isBusy;
          final myJob = _lastJob?.isActive == true
              ? _lastJob
              : (manager.currentJob?.type == JobType.convert
                  ? manager.currentJob
                  : null);
          final result = _lastJob?.conversionResult;

          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
            children: <Widget>[
              Text(
                'Converter',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 2),
              const Text(
                'Pick a local audio or video file. Sonora extracts the audio track.',
                style: TextStyle(color: SonoraColors.muted, fontSize: 12.5),
              ),
              const SizedBox(height: 18),
              SurfaceCard(
                onTap: busy ? null : _pickFile,
                borderColor: picked == null
                    ? SonoraColors.border
                    : context.palette.accent.withValues(alpha: 0.4),
                child: Row(
                  children: <Widget>[
                    Container(
                      width: 50,
                      height: 50,
                      decoration: BoxDecoration(
                        color: context.palette.accent.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(
                        picked == null
                            ? Icons.upload_file_rounded
                            : Icons.audio_file_rounded,
                        color: context.palette.accent,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: picked == null
                          ? const Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  'Choose a file',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                SizedBox(height: 2),
                                Text(
                                  'MP3, M4A, WAV, FLAC, AAC, OPUS, MP4, MKV, WEBM…',
                                  style: TextStyle(
                                    color: SonoraColors.muted,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  picked.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${picked.extension.toUpperCase()} · ${picked.sizeLabel}',
                                  style: const TextStyle(
                                    color: SonoraColors.muted,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      picked == null ? 'Browse' : 'Change',
                      style: const TextStyle(
                        color: context.palette.accent,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              if (picked != null) ...<Widget>[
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
                const SectionHeader(title: 'Song artist'),
                TextField(
                  controller: _artistController,
                  enabled: !busy,
                  textInputAction: TextInputAction.done,
                  onChanged: (_) => _artistEdited = true,
                  decoration: const InputDecoration(
                    hintText: 'Artist (optional)',
                    helperText: 'Used for tags and the library entry.',
                    helperMaxLines: 2,
                  ),
                ),
              ],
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
              const SizedBox(height: 18),
              if (myJob != null) ...<Widget>[
                JobProgressCard(
                  label: myJob.phaseLabel,
                  progress: myJob.progress <= 0.001 ? null : myJob.progress,
                  canceling: _canceling,
                  onCancel: _canceling ? null : _cancel,
                ),
                const SizedBox(height: 12),
              ],
              if (_error != null) ...<Widget>[
                ErrorBanner(
                  error: _error!,
                  onDismiss: () => setState(() => _error = null),
                ),
                const SizedBox(height: 12),
              ],
              if (result != null) ...<Widget>[
                _ConversionResultCard(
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
                  onPressed: picked == null || busy ? null : _convert,
                  icon: busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.auto_fix_high_rounded, size: 20),
                  label: Text(
                    busy
                        ? 'Working…'
                        : 'Convert to ${_format.label}${_format.usesBitrate ? ' · ${_bitrate}k' : ''}',
                  ),
                ),
              ),
              const SizedBox(height: 26),
              ListenableBuilder(
                listenable: history,
                builder: (context, _) {
                  final conversions =
                      history.conversions.take(8).toList(growable: false);
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const SectionHeader(
                        title: 'Recent conversions',
                        subtitle: 'Each retry is linked to its previous attempt',
                      ),
                      if (conversions.isEmpty)
                        const SurfaceCard(
                          child: EmptyState(
                            icon: Icons.history_rounded,
                            title: 'No conversions yet',
                            message:
                                'Your conversion attempts will show up here.',
                          ),
                        )
                      else
                        ...conversions.map(
                          (task) => Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: _HistoryRow(
                              task: task,
                              onRetry: task.status == TaskStatus.failed
                                  ? () => _retry(task)
                                  : null,
                              onRemove: () => _removeHistory(context, task),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({required this.task, this.onRetry, this.onRemove});

  final TaskRecord task;
  final VoidCallback? onRetry;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final bitrate = task.format.usesBitrate ? ' · ${task.bitrate}k' : '';
    final icon = switch (task.status) {
      TaskStatus.completed => Icons.check_circle_outline_rounded,
      TaskStatus.failed => Icons.error_outline_rounded,
      TaskStatus.canceled => Icons.stop_circle_outlined,
      TaskStatus.running => Icons.sync_rounded,
      TaskStatus.queued => Icons.schedule_rounded,
    };
    final color = switch (task.status) {
      TaskStatus.completed => SonoraColors.success,
      TaskStatus.failed => SonoraColors.danger,
      TaskStatus.running => context.palette.accent,
      _ => SonoraColors.muted,
    };
    return SurfaceCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: <Widget>[
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  task.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 12.5,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${task.format.label}$bitrate · attempt ${task.attempt} · ${relativeTime(task.updatedAt)}',
                  style: const TextStyle(
                    color: SonoraColors.muted,
                    fontSize: 10.5,
                  ),
                ),
                if (task.status == TaskStatus.failed &&
                    task.errorMessage != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      task.errorMessage!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: SonoraColors.danger,
                        fontSize: 10.5,
                      ),
                    ),
                  ),
                if (task.status == TaskStatus.running)
                  Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: task.progress.clamp(0.0, 1.0).toDouble(),
                        minHeight: 4,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (onRetry != null)
            IconButton(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              tooltip: 'Retry',
              color: context.palette.accent,
              visualDensity: VisualDensity.compact,
            )
          else ...<Widget>[
            StatusPill(status: task.status),
            if (onRemove != null)
              IconButton(
                onPressed: onRemove,
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                color: SonoraColors.danger,
                visualDensity: VisualDensity.compact,
                tooltip: 'Remove from history',
              ),
          ],
        ],
      ),
    );
  }
}

class _ConversionResultCard extends StatelessWidget {
  const _ConversionResultCard({
    required this.result,
    required this.onPlay,
    required this.onShare,
  });

  final ConversionResult result;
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
              style: const TextStyle(color: context.palette.secondaryAccent, fontSize: 11),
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

String _extensionOf(String name) {
  final index = name.lastIndexOf('.');
  if (index <= 0 || index == name.length - 1) return 'audio';
  return name.substring(index + 1).toLowerCase();
}
