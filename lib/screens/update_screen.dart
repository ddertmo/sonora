import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../app_update_service.dart';
import '../theme.dart';
import '../widgets/brand.dart';

/// Full-screen update page. The caller resolves the latest metadata and any
/// already-verified download before pushing, so this page never re-hashes a
/// large APK in [initState] and never re-downloads a verified file.
class UpdateScreen extends StatefulWidget {
  const UpdateScreen({
    super.key,
    required this.latestInfo,
    required this.installedVersionLabel,
    required this.currentVersionCode,
    this.downloadedFile,
    this.initialError,
  });

  final AppUpdateInfo? latestInfo;
  final String installedVersionLabel;
  final int currentVersionCode;
  final File? downloadedFile;
  final String? initialError;

  @override
  State<UpdateScreen> createState() => _UpdateScreenState();
}

class _UpdateScreenState extends State<UpdateScreen> {
  AppUpdateInfo? _latestInfo;
  bool _downloading = false;
  double? _progress;
  String? _downloadError;
  File? _downloadedFile;
  bool _installing = false;
  bool _installerOpened = false;
  String? _installError;
  bool _checking = false;
  String? _checkError;

  @override
  void initState() {
    super.initState();
    _latestInfo = widget.latestInfo;
    _downloadedFile = widget.downloadedFile;
    _checkError = widget.initialError;
  }

  bool get _hasUpdate =>
      _latestInfo != null &&
      _latestInfo!.versionCode > 0 &&
      _latestInfo!.versionCode > widget.currentVersionCode;

  Future<void> _download() async {
    final info = _latestInfo;
    if (info == null || _downloading || _downloadedFile != null) return;
    setState(() {
      _downloading = true;
      _progress = null;
      _downloadError = null;
    });
    try {
      final file = await SonoraScope.of(context).appUpdates.downloadUpdate(
            info,
            onProgress: (value) {
              if (!mounted) return;
              setState(() => _progress = value);
            },
          );
      if (!mounted) return;
      setState(() {
        _downloadedFile = file;
        _downloading = false;
      });
    } on AppUpdateException catch (failure) {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _downloadError = failure.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _downloadError = 'Download failed. Please try again.';
      });
    }
  }

  Future<void> _install() async {
    final file = _downloadedFile;
    if (file == null || _installing) return;
    setState(() {
      _installing = true;
      _installError = null;
      _installerOpened = false;
    });
    final opened = await SonoraScope.of(context).appUpdates.installUpdate(file);
    if (!mounted) return;
    if (opened) {
      setState(() {
        _installing = false;
        _checkError = null;
        _installerOpened = true;
      });
    } else {
      setState(() {
        _installing = false;
        _installError =
            'Could not open the installer. Tap Install again to retry.';
      });
    }
  }

  Future<void> _retryCheck() async {
    if (_checking) return;
    setState(() {
      _checking = true;
      _checkError = null;
    });
    try {
      final updates = SonoraScope.of(context).appUpdates;
      final info = await updates.fetchLatestUpdate();
      final downloaded = info.versionCode > 0 &&
              info.versionCode > widget.currentVersionCode
          ? await updates.verifiedDownloadedUpdate(info)
          : null;
      if (!mounted) return;
      setState(() {
        _latestInfo = info;
        _downloadedFile = downloaded;
        _checking = false;
      });
    } on AppUpdateException catch (failure) {
      if (!mounted) return;
      setState(() {
        _checking = false;
        _checkError = failure.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _checking = false;
        _checkError =
            'Could not check for updates. Check your connection and try again.';
      });
    }
  }

  String _latestVersionLabel(AppUpdateInfo? info) {
    if (info == null) return '—';
    final name = info.versionName.trim();
    final base = name.isEmpty ? '${info.versionCode}' : '$name (${info.versionCode})';
    return info.sizeLabel.isEmpty ? base : '$base · ${info.sizeLabel}';
  }

  String _formatReleaseDate(DateTime publishedAt) {
    final local = publishedAt.toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${local.year.toString().padLeft(4, '0')}-${two(local.month)}-'
        '${two(local.day)} ${two(local.hour)}:${two(local.minute)}';
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: Text(
              label,
              style: const TextStyle(color: SonoraColors.muted, fontSize: 12.5),
            ),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              value,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _changeRows(AppUpdateInfo info) {
    // Defence in depth: even a directly-constructed info must never render the
    // generic placeholder or console noise from an old release.
    final changes = cleanUpdateChanges(info.changes);
    return <Widget>[
      ...changes.map(
        (change) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text('•  ', style: TextStyle(fontSize: 13, height: 1.35)),
              Expanded(
                child: Text(
                  change,
                  style: const TextStyle(fontSize: 13, height: 1.35),
                ),
              ),
            ],
          ),
        ),
      ),
    ];
  }

  Widget? _primaryAction() {
    if (_checking) {
      return SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          onPressed: null,
          icon: Icon(Icons.hourglass_empty_rounded, size: 18),
          label: Text('Checking…'),
        ),
      );
    }
    if (_checkError != null || _latestInfo == null) {
      return SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          onPressed: _retryCheck,
          icon: const Icon(Icons.refresh_rounded, size: 18),
          label: const Text('Check again'),
        ),
      );
    }
    if (!_hasUpdate) return null;
    if (_downloadedFile == null) {
      return SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          onPressed: _downloading ? null : _download,
          icon: const Icon(Icons.download_rounded, size: 18),
          label: Text(_downloading ? 'Downloading…' : 'Download'),
        ),
      );
    }
    final label = _installing
        ? 'Opening…'
        : (_installError != null ? 'Install again' : 'Install');
    return SizedBox(
      width: double.infinity,
      child: FilledButton.icon(
        onPressed: _installing ? null : _install,
        icon: const Icon(Icons.system_update_rounded, size: 18),
        label: Text(label),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final publishedAt = _latestInfo?.publishedAt;
    final errorMessage = _checkError ?? _downloadError ?? _installError;
    final headline = _checkError != null
        ? 'Couldn\'t check for updates'
        : (_hasUpdate ? 'Update available' : 'You\'re up to date');
    final primaryAction = _primaryAction();
    final changeRows =
        _latestInfo == null ? <Widget>[] : _changeRows(_latestInfo!);

    return PopScope(
      canPop: !_downloading && !_installing,
      child: Scaffold(
        appBar: AppBar(title: const Text('Update')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
            children: <Widget>[
              const Center(child: SonoraLogo(size: 72)),
              const SizedBox(height: 12),
              const Center(
                child: Text(
                  'Sonora',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                ),
              ),
              const SizedBox(height: 2),
              const Center(
                child: Text(
                  'Paste. Download. Listen.',
                  style: TextStyle(color: SonoraColors.muted, fontSize: 12),
                ),
              ),
              const SizedBox(height: 24),
              Text(headline, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              SurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    _infoRow(
                      'Installed version',
                      widget.installedVersionLabel.trim().isEmpty
                          ? '—'
                          : widget.installedVersionLabel,
                    ),
                    _infoRow('Latest version', _latestVersionLabel(_latestInfo)),
                    if (publishedAt != null)
                      _infoRow('Release date', _formatReleaseDate(publishedAt)),
                  ],
                ),
              ),
              if (changeRows.isNotEmpty) ...<Widget>[
                const SizedBox(height: 20),
                const SectionHeader(title: 'What\'s changed'),
                ...changeRows,
              ] else if (_hasUpdate) ...<Widget>[
                const SizedBox(height: 16),
                const Text(
                  'No details were included with this update.',
                  style: TextStyle(
                    color: SonoraColors.muted,
                    fontSize: 13,
                    height: 1.35,
                  ),
                ),
              ],
              if (errorMessage != null) ...<Widget>[
                const SizedBox(height: 16),
                Text(
                  errorMessage,
                  style: const TextStyle(
                    color: SonoraColors.danger,
                    fontSize: 12.5,
                    height: 1.35,
                  ),
                ),
              ],
              if (_installerOpened) ...<Widget>[
                const SizedBox(height: 12),
                const Text(
                  'Installer opened. Finish the update in the system installer.',
                  style: TextStyle(
                    color: SonoraColors.success,
                    fontSize: 12,
                    height: 1.35,
                  ),
                ),
              ],
              if (_downloading) ...<Widget>[
                const SizedBox(height: 16),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(value: _progress),
                ),
                const SizedBox(height: 4),
                Text(
                  _progress == null
                      ? 'Downloading update…'
                      : 'Downloading update… ${(_progress! * 100).round()}%',
                  style: const TextStyle(
                    color: SonoraColors.muted,
                    fontSize: 11.5,
                  ),
                ),
              ],
              if (_downloadedFile != null && _hasUpdate) ...<Widget>[
                const SizedBox(height: 12),
                const Row(
                  children: <Widget>[
                    Icon(Icons.verified_rounded, color: SonoraColors.success, size: 16),
                    SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Downloaded and verified',
                        style: TextStyle(color: SonoraColors.success, fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ],
              if (primaryAction != null) ...<Widget>[
                const SizedBox(height: 20),
                primaryAction,
              ],
            ],
          ),
        ),
      ),
    );
  }
}
