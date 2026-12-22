import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../job_manager.dart';
import '../models.dart';
import '../services.dart';
import '../theme.dart';
import 'brand.dart';

/// Compact global strip shown above the player bar while jobs exist.
class JobBar extends StatelessWidget {
  const JobBar({super.key});

  @override
  Widget build(BuildContext context) {
    final manager = SonoraScope.of(context).jobManager;
    return ListenableBuilder(
      listenable: manager,
      builder: (context, _) {
        final job = manager.currentJob;
        final queued = manager.queuedCount;
        if (job == null && queued == 0) return const SizedBox.shrink();
        final label = job?.phaseLabel ?? 'Waiting for the current job…';
        final indeterminate = job == null || manager.currentIndeterminate;
        return Material(
          color: SonoraColors.surface,
          child: InkWell(
            onTap: () => showJobsSheet(context),
            child: Container(
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: SonoraColors.border)),
              ),
              padding: const EdgeInsets.fromLTRB(14, 9, 6, 9),
              child: Row(
                children: <Widget>[
                  SizedBox(
                    width: 26,
                    height: 26,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.4,
                      value: indeterminate ? null : job.progress.clamp(0, 1),
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 12.5,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          queued > 0
                              ? '$queued queued · tap for job details'
                              : 'Tap for job details',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: SonoraColors.muted,
                            fontSize: 10.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (job != null)
                    IconButton(
                      onPressed: () => unawaited(manager.cancel(job.id)),
                      icon: const Icon(Icons.close_rounded, size: 19),
                      color: SonoraColors.muted,
                      tooltip: 'Cancel',
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Labelled progress card used by Downloader and Converter.
class JobProgressCard extends StatelessWidget {
  const JobProgressCard({
    super.key,
    required this.label,
    this.progress,
    this.canceling = false,
    this.onCancel,
    this.steps,
    this.currentStep = -1,
  });

  final String label;
  final double? progress;
  final bool canceling;
  final VoidCallback? onCancel;

  /// Optional ordered checklist. When supplied, each step shows a check (done),
  /// spinner (current) or dim circle (pending). Index >= steps.length means
  /// every step is complete. Converters omit this and keep the compact layout.
  final List<String>? steps;
  final int currentStep;

  @override
  Widget build(BuildContext context) {
    final value = progress?.clamp(0.0, 1.0).toDouble();
    final percent = value == null ? null : (value * 100).round();
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              if (percent != null)
                Text(
                  '$percent%',
                  style: const TextStyle(
                    color: context.palette.accent,
                    fontWeight: FontWeight.w800,
                  ),
                ),
            ],
          ),
          if (steps != null) ...<Widget>[
            const SizedBox(height: 12),
            ...List<Widget>.generate(steps!.length, (index) {
              final done = index < currentStep;
              final current = index == currentStep;
              return Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: Row(
                  children: <Widget>[
                    SizedBox(
                      width: 18,
                      height: 18,
                      child: done
                          ? const Icon(
                              Icons.check_circle_rounded,
                              color: SonoraColors.success,
                              size: 18,
                            )
                          : current
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2.2),
                                )
                              : const Icon(
                                  Icons.radio_button_unchecked,
                                  color: SonoraColors.muted,
                                  size: 16,
                                ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        steps![index],
                        style: TextStyle(
                          color: done || current ? null : SonoraColors.muted,
                          fontWeight: current ? FontWeight.w700 : null,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
            const SizedBox(height: 4),
          ],
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(value: value, minHeight: 8),
          ),
          if (onCancel != null) ...<Widget>[
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: canceling ? null : onCancel,
                child: Text(canceling ? 'Canceling…' : 'Cancel'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

Future<void> showJobsSheet(BuildContext context) {
  final services = SonoraScope.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: SonoraColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetContext) => _JobsSheet(services: services),
  );
}

class _JobsSheet extends StatelessWidget {
  const _JobsSheet({required this.services});

  final SonoraServices services;

  @override
  Widget build(BuildContext context) {
    final manager = services.jobManager;
    final history = services.history;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.78,
        ),
        child: ListenableBuilder(
          listenable: Listenable.merge(<Listenable>[manager, history]),
          builder: (context, _) {
            final active = manager.activeJobs;
            final recent = history.tasks
                .where((task) => !task.isActive)
                .take(12)
                .toList(growable: false);
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 8, 4),
                  child: Row(
                    children: <Widget>[
                      const Expanded(
                        child: Text(
                          'Jobs',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 17,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close_rounded, size: 20),
                        tooltip: 'Close',
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                    children: <Widget>[
                      if (active.isNotEmpty) ...<Widget>[
                        const _SheetSectionTitle('Active'),
                        ...active.map(
                          (job) => Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: _ActiveJobRow(
                              job: job,
                              onCancel: () => unawaited(manager.cancel(job.id)),
                            ),
                          ),
                        ),
                      ],
                      const _SheetSectionTitle('Recent'),
                      if (recent.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 18),
                          child: Text(
                            'No finished jobs yet.',
                            style: TextStyle(
                              color: SonoraColors.muted,
                              fontSize: 12,
                            ),
                          ),
                        )
                      else
                        ...recent.map(
                          (task) => Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: _HistoryJobRow(
                              task: task,
                              onRetry: task.status == TaskStatus.failed ||
                                      task.status == TaskStatus.canceled
                                  ? () => _retryHistory(context, task)
                                  : null,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  void _retryHistory(BuildContext context, TaskRecord task) {
    final manager = services.jobManager;
    if (task.action == TaskAction.download) {
      manager.enqueueDownload(
        url: task.source,
        name: task.title,
        artist: task.artist ?? '',
        format: task.format,
        bitrate: task.bitrate,
      );
    } else {
      final file = File(task.source);
      if (!file.existsSync()) {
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
      manager.enqueueConvert(
        picked: picked,
        name: task.title,
        artist: task.artist ?? '',
        format: task.format,
        bitrate: task.bitrate,
      );
    }
    Navigator.of(context).pop();
  }
}

class _SheetSectionTitle extends StatelessWidget {
  const _SheetSectionTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 8),
      child: Text(
        title.toUpperCase(),
        style: const TextStyle(
          color: SonoraColors.muted,
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 1,
        ),
      ),
    );
  }
}

class _ActiveJobRow extends StatelessWidget {
  const _ActiveJobRow({required this.job, required this.onCancel});

  final JobHandle job;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final indeterminate = job.type == JobType.fetch || job.progress <= 0.001;
    return SurfaceCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: <Widget>[
          Icon(
            job.status == JobStatus.running
                ? Icons.sync_rounded
                : Icons.schedule_rounded,
            color: context.palette.accent,
            size: 19,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  job.displayTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 12.5,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  job.phaseLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: SonoraColors.muted,
                    fontSize: 10.5,
                  ),
                ),
                if (job.status == JobStatus.running)
                  Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: indeterminate ? null : job.progress.clamp(0, 1),
                        minHeight: 4,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          TextButton(
            onPressed: onCancel,
            child: Text(
              job.status == JobStatus.running ? 'Cancel' : 'Remove',
            ),
          ),
        ],
      ),
    );
  }
}

class _HistoryJobRow extends StatelessWidget {
  const _HistoryJobRow({required this.task, this.onRetry});

  final TaskRecord task;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = switch (task.status) {
      TaskStatus.completed =>
        (Icons.check_circle_outline_rounded, SonoraColors.success),
      TaskStatus.failed => (Icons.error_outline_rounded, SonoraColors.danger),
      TaskStatus.canceled => (Icons.stop_circle_outlined, SonoraColors.muted),
      TaskStatus.running => (Icons.sync_rounded, context.palette.accent),
      TaskStatus.queued => (Icons.schedule_rounded, context.palette.accent),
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
                  '${task.action == TaskAction.download ? 'Download' : 'Convert'} · ${task.format.label} · ${task.status.name}',
                  style: const TextStyle(
                    color: SonoraColors.muted,
                    fontSize: 10.5,
                  ),
                ),
              ],
            ),
          ),
          if (onRetry != null)
            IconButton(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              color: context.palette.accent,
              tooltip: 'Retry',
              visualDensity: VisualDensity.compact,
            )
          else
            StatusPill(status: task.status),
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
