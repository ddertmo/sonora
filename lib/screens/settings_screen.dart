import 'dart:async';
import 'dart:io';

import 'package:android_file_picker/android_file_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../app_scope.dart';
import '../app_update_service.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets/brand.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _started = false;
  bool _versionLoading = true;
  bool _versionUnavailable = false;
  String _version = 'Version unavailable';
  bool _updating = false;
  String? _updateMessage;
  String _installedVersion = '';
  bool _checkingAppUpdate = false;
  AppUpdateInfo? _availableUpdate;
  bool _downloadedUpdateReady = false;
  String? _appUpdateMessage;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _loadVersion();
    _loadInstalledVersion();
  }

  Future<void> _loadInstalledVersion() async {
    final label =
        await SonoraScope.of(context).appUpdates.currentVersionLabel();
    if (!mounted) return;
    setState(() => _installedVersion = label);
  }

  Future<void> _checkAppUpdate() async {
    if (_checkingAppUpdate) return;
    setState(() {
      _checkingAppUpdate = true;
      _appUpdateMessage = null;
    });
    try {
      final services = SonoraScope.of(context);
      final info = await services.appUpdates.checkForUpdate();
      if (!mounted) return;
      if (info == null) {
        setState(() {
          _availableUpdate = null;
          _downloadedUpdateReady = false;
          _appUpdateMessage = 'You are up to date.';
        });
        return;
      }
      // On restart, a verified file for this version skips the download.
      final downloaded =
          await services.appUpdates.verifiedDownloadedUpdate(info);
      if (!mounted) return;
      setState(() {
        _availableUpdate = info;
        _downloadedUpdateReady = downloaded != null;
        _appUpdateMessage = downloaded != null
            ? 'Update downloaded. Ready to install.'
            : 'Update available: version ${info.versionName} '
                '(${info.sizeLabel}).';
      });
      await _presentUpdateFlow(info, downloadedFile: downloaded);
    } on AppUpdateException catch (error) {
      if (!mounted) return;
      setState(() => _appUpdateMessage = error.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _appUpdateMessage =
          'Could not check for updates. Check your connection and try again.');
    } finally {
      if (mounted) setState(() => _checkingAppUpdate = false);
    }
  }

  /// Reopens the flow from the Settings card (also after the popup was
  /// dismissed), reusing a verified download when one is ready.
  Future<void> _openUpdatePopup() async {
    final info = _availableUpdate;
    if (info == null) return;
    final services = SonoraScope.of(context);
    File? downloaded;
    if (_downloadedUpdateReady) {
      downloaded = await services.appUpdates.verifiedDownloadedUpdate(info);
    }
    if (!mounted) return;
    setState(() => _downloadedUpdateReady = downloaded != null);
    await _presentUpdateFlow(info, downloadedFile: downloaded);
  }

  Future<void> _presentUpdateFlow(
    AppUpdateInfo info, {
    File? downloadedFile,
  }) async {
    if (downloadedFile != null) {
      await _showInstallPopup(info, downloadedFile);
      return;
    }
    final file = await _showDownloadPopup(info);
    if (!mounted || file == null) return;
    setState(() => _downloadedUpdateReady = true);
    await _showInstallPopup(info, file);
  }

  /// Shows "What's changed" with a Download button; returns the verified
  /// file on success. Progress and errors live inside the dialog.
  Future<File?> _showDownloadPopup(AppUpdateInfo info) {
    final services = SonoraScope.of(context);
    var downloading = false;
    double? progress;
    String? error;

    return showDialog<File?>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Update available'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                _updateChangesContent(info),
                if (downloading) ...<Widget>[
                  const SizedBox(height: 14),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(value: progress),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    progress == null
                        ? 'Downloading update…'
                        : 'Downloading update… ${(progress! * 100).round()}%',
                    style: const TextStyle(
                      color: SonoraColors.muted,
                      fontSize: 11.5,
                    ),
                  ),
                ],
                if (error != null) ...<Widget>[
                  const SizedBox(height: 12),
                  Text(
                    error!,
                    style: const TextStyle(
                      color: SonoraColors.danger,
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: downloading ? null : () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              onPressed: downloading
                  ? null
                  : () async {
                      setState(() {
                        downloading = true;
                        progress = null;
                        error = null;
                      });
                      try {
                        final file = await services.appUpdates.downloadUpdate(
                          info,
                          onProgress: (value) =>
                              setState(() => progress = value),
                        );
                        if (context.mounted) Navigator.of(context).pop(file);
                      } on AppUpdateException catch (failure) {
                        setState(() {
                          downloading = false;
                          error = failure.message;
                        });
                      } catch (_) {
                        setState(() {
                          downloading = false;
                          error = 'Download failed. Please try again.';
                        });
                      }
                    },
              icon: const Icon(Icons.download_rounded, size: 18),
              label: Text(downloading ? 'Downloading…' : 'Download'),
            ),
          ],
        ),
      ),
    );
  }

  /// Shows the same changes/date content with an Install button. Failures
  /// stay in the dialog with a visible error and an "Install again" button
  /// that reuses the file (never re-downloads).
  Future<void> _showInstallPopup(AppUpdateInfo info, File file) {
    final services = SonoraScope.of(context);
    var busy = false;
    String? error;

    return showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Ready to install'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                _updateChangesContent(info),
                const SizedBox(height: 12),
                const Text(
                  'The update is downloaded and verified. Tap Install to open '
                  'the system installer.',
                  style: TextStyle(color: SonoraColors.muted, fontSize: 11.5),
                ),
                if (error != null) ...<Widget>[
                  const SizedBox(height: 12),
                  Text(
                    error!,
                    style: const TextStyle(
                      color: SonoraColors.danger,
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Close'),
            ),
            FilledButton.icon(
              onPressed: busy
                  ? null
                  : () async {
                      setState(() {
                        busy = true;
                        error = null;
                      });
                      final opened = await services.appUpdates.installUpdate(file);
                      if (!context.mounted) return;
                      if (opened) {
                        Navigator.of(context).pop();
                        if (mounted) {
                          setState(() => _appUpdateMessage =
                              'Installer opened. Tap Install to finish updating.');
                        }
                      } else {
                        setState(() {
                          busy = false;
                          error = 'Could not open the installer. '
                              'Tap Install again to retry.';
                        });
                      }
                    },
              icon: const Icon(Icons.system_update_rounded, size: 18),
              label: Text(
                busy ? 'Opening…' : (error != null ? 'Install again' : 'Install'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Shared "what changed" content for both the download and install popups.
  Widget _updateChangesContent(AppUpdateInfo info) {
    final changes = info.changes.isEmpty
        ? const <String>['Bug fixes and improvements.']
        : info.changes;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          'Version ${info.versionName}'
          '${info.sizeLabel.isNotEmpty ? ' · ${info.sizeLabel}' : ''}',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        if (info.publishedAt != null) ...<Widget>[
          const SizedBox(height: 4),
          Text(
            'Released ${_formatReleaseDate(info.publishedAt!)}',
            style: const TextStyle(
              color: SonoraColors.muted,
              fontSize: 11.5,
            ),
          ),
        ],
        const SizedBox(height: 12),
        const Text(
          'What\'s changed',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        ...changes.map(
          (change) => Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text('•  '),
                Expanded(
                  child: Text(change, style: const TextStyle(fontSize: 12.5)),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  String _formatReleaseDate(DateTime publishedAt) {
    final local = publishedAt.toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${local.year.toString().padLeft(4, '0')}-${two(local.month)}-'
        '${two(local.day)} ${two(local.hour)}:${two(local.minute)}';
  }

  Future<void> _loadVersion() async {
    if (!mounted) return;
    final services = SonoraScope.of(context);
    setState(() {
      _versionLoading = true;
      _versionUnavailable = false;
      _version = 'Checking…';
    });
    try {
      final version = await services.ytdlp
          .getVersion()
          .timeout(const Duration(seconds: 5));
      if (!mounted) return;
      final unavailable =
          version.trim().isEmpty || version == 'Unavailable';
      setState(() {
        _version = unavailable ? 'Version unavailable' : version;
        _versionUnavailable = unavailable;
        _versionLoading = false;
      });
    } on TimeoutException {
      if (!mounted) return;
      setState(() {
        _version = 'Version unavailable';
        _versionUnavailable = true;
        _versionLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _version = 'Version unavailable';
        _versionUnavailable = true;
        _versionLoading = false;
      });
    }
  }

  Future<void> _updateEngine() async {
    if (_updating || _versionLoading) return;
    final services = SonoraScope.of(context);
    setState(() {
      _updating = true;
      _updateMessage = null;
    });
    try {
      final version = await services.ytdlp.updateEngine();
      if (!mounted) return;
      final unavailable = version.trim().isEmpty || version == 'Unavailable';
      setState(() {
        _version = unavailable ? 'Version unavailable' : version;
        _versionUnavailable = unavailable;
        _updateMessage = unavailable
            ? 'The engine update finished, but the version could not be read.'
            : 'Engine updated. Installed version: $version';
      });
    } on SonoraException catch (error) {
      if (!mounted) return;
      setState(() => _updateMessage = error.message);
    } catch (_) {
      if (!mounted) return;
      services.diagnostics.add(
        channel: 'sonora/ytdlp',
        method: 'updateEngine',
        code: 'YTDLP_UPDATE',
        message: 'Engine update failed unexpectedly.',
      );
      setState(() {
        _updateMessage =
            'The engine update failed. Details are in Settings → Diagnostics.';
      });
    } finally {
      if (mounted) setState(() => _updating = false);
    }
  }

  Future<void> _copyDiagnostics() async {
    final diagnostics = SonoraScope.of(context).diagnostics;
    await Clipboard.setData(ClipboardData(text: diagnostics.asText()));
    if (!mounted) return;
    showSonoraSnack(context, 'Diagnostics copied.');
  }

  Future<void> _chooseCustomFolder() async {
    final services = SonoraScope.of(context);
    try {
      // file_picker 13.4.1: pickDirectory() returns the SAF tree URI and the
      // Android implementation takes a persisted read/write grant when
      // lifetime + readWrite + persistGrant are requested.
      final uri = await FilePicker.pickDirectory(
        dialogTitle: 'Choose where Sonora saves music',
        androidOptions: const FilePickerAndroidOptions(
          safOptions: AndroidSAFOptions(
            grant: AndroidSAFGrant.lifetime,
            accessMode: AndroidSAFAccessMode.readWrite,
            persistGrant: true,
          ),
        ),
      );
      if (!mounted || uri == null) return;
      final uriString = uri.toString();
      final name = customFolderNameFromUri(uriString);
      await services.settings.setCustomFolder(uri: uriString, name: name);
      if (!mounted) return;
      showSonoraSnack(
        context,
        name.isEmpty ? 'Custom folder selected.' : 'Saving to “$name”.',
      );
    } on PlatformException catch (error) {
      if (!mounted) return;
      services.diagnostics.add(
        channel: 'file_picker',
        method: 'pickDirectory',
        code: error.code,
        message: error.message ?? 'The folder picker failed.',
        details: error.details?.toString(),
      );
      showSonoraSnack(
        context,
        'Could not open the folder picker. Details are in Diagnostics.',
        isError: true,
      );
    } catch (error) {
      if (!mounted) return;
      services.diagnostics.add(
        channel: 'file_picker',
        method: 'pickDirectory',
        code: 'PICKER_ERROR',
        message: error.toString(),
      );
      showSonoraSnack(
        context,
        'Could not open the folder picker. Details are in Diagnostics.',
        isError: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final services = SonoraScope.of(context);
    final settings = services.settings;
    final library = services.library;
    final diagnostics = services.diagnostics;

    return SafeArea(
      bottom: false,
      child: ListenableBuilder(
        listenable: Listenable.merge(<Listenable>[settings, library, diagnostics]),
        builder: (context, _) {
          final value = settings.value;
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
            children: <Widget>[
              Text(
                'Settings',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 2),
              const Text(
                'Defaults, storage, engine, and diagnostics.',
                style: TextStyle(color: SonoraColors.muted, fontSize: 12.5),
              ),
              const SizedBox(height: 20),
              const SectionHeader(title: 'Playback defaults'),
              SurfaceCard(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Column(
                  children: <Widget>[
                    _DropdownRow<AudioFormat>(
                      icon: Icons.audiotrack_rounded,
                      title: 'Default format',
                      subtitle: 'Used by the downloader and converter',
                      value: value.defaultFormat,
                      items: AudioFormat.values
                          .map(
                            (format) => DropdownMenuItem<AudioFormat>(
                              value: format,
                              child: Text(format.label),
                            ),
                          )
                          .toList(growable: false),
                      onChanged: (format) {
                        if (format != null) settings.setDefaultFormat(format);
                      },
                    ),
                    const Divider(height: 1),
                    _DropdownRow<int>(
                      icon: Icons.graphic_eq_rounded,
                      title: 'Default bitrate',
                      subtitle: value.defaultFormat.usesBitrate
                          ? 'For ${value.defaultFormat.label}'
                          : 'Not used by ${value.defaultFormat.label}',
                      value: value.defaultBitrate,
                      items: supportedBitrates
                          .map(
                            (bitrate) => DropdownMenuItem<int>(
                              value: bitrate,
                              child: Text('${bitrate}k'),
                            ),
                          )
                          .toList(growable: false),
                      onChanged: value.defaultFormat.usesBitrate
                          ? (bitrate) {
                              if (bitrate != null) {
                                settings.setDefaultBitrate(bitrate);
                              }
                            }
                          : null,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              const SectionHeader(
                title: 'Where to save music',
                subtitle: 'The Sonora library always keeps a copy',
              ),
              SurfaceCard(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Column(
                  children: <Widget>[
                    _DestinationTile(
                      title: SaveDestination.phoneMusic.title,
                      subtitle: SaveDestination.phoneMusic.description,
                      selected:
                          value.saveDestination == SaveDestination.phoneMusic,
                      badge: 'DEFAULT',
                      onTap: () => settings
                          .setSaveDestination(SaveDestination.phoneMusic),
                    ),
                    const Divider(height: 1),
                    _DestinationTile(
                      title: SaveDestination.downloads.title,
                      subtitle: SaveDestination.downloads.description,
                      selected:
                          value.saveDestination == SaveDestination.downloads,
                      onTap: () =>
                          settings.setSaveDestination(SaveDestination.downloads),
                    ),
                    const Divider(height: 1),
                    _DestinationTile(
                      title: SaveDestination.customFolder.title,
                      subtitle: value.customFolderUri.isEmpty
                          ? 'Not chosen'
                          : value.customFolderName.isEmpty
                              ? value.customFolderUri
                              : value.customFolderName,
                      selected:
                          value.saveDestination == SaveDestination.customFolder,
                      actionLabel:
                          value.customFolderUri.isEmpty ? 'Choose' : 'Change',
                      onAction: _chooseCustomFolder,
                      onTap: () {
                        if (value.customFolderUri.isEmpty) {
                          _chooseCustomFolder();
                        } else {
                          settings.setSaveDestination(
                            SaveDestination.customFolder,
                          );
                        }
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              const SectionHeader(title: 'Sonora library'),
              SurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        const Expanded(
                          child: Text(
                            'Save location',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        IconButton(
                          onPressed: () {
                            // Open the chosen save folder in the system Files app.
                            final dest = value.saveDestination;
                            final uriStr = switch (dest) {
                              SaveDestination.phoneMusic =>
                                  'file:///storage/emulated/0/Music/Sonora',
                              SaveDestination.downloads =>
                                  'file:///storage/emulated/0/Download/Sonora',
                              SaveDestination.customFolder =>
                                  value.customFolderUri.isNotEmpty
                                      ? value.customFolderUri
                                      : null,
                              SaveDestination.appOnly => null,
                            };
                            if (uriStr != null && uriStr.isNotEmpty) {
                              SonoraScope.of(context).diagnostics.add(
                                channel: 'settings',
                                method: 'openFolder',
                                code: 'OPEN_FOLDER',
                                message: 'Open save folder: $uriStr',
                              );
                            }
                          },
                          icon: const Icon(Icons.open_in_new_rounded, size: 20),
                          tooltip: 'Open in Files',
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    SelectableText(
                      switch (value.saveDestination) {
                        SaveDestination.phoneMusic =>
                            'Phone Music folder — Music/Sonora',
                        SaveDestination.downloads =>
                            'Downloads folder — Download/Sonora',
                        SaveDestination.customFolder =>
                            value.customFolderName.isNotEmpty
                                ? 'Custom folder — ${value.customFolderName}'
                                : 'Custom folder — ${value.customFolderUri}',
                        SaveDestination.appOnly => 'Sonora library (app-only)',
                      },
                      style: const TextStyle(
                        color: SonoraColors.muted,
                        fontSize: 10.5,
                        fontFamily: 'monospace',
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: <Widget>[
                        Text(
                          '${library.tracks.length} tracks',
                          style: const TextStyle(
                            color: SonoraColors.yellow,
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          formatBytes(library.storageBytes),
                          style: const TextStyle(
                            color: SonoraColors.muted,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              const SectionHeader(title: 'App'),
              SurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        const Icon(
                          Icons.system_update_rounded,
                          color: SonoraColors.yellow,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              const Text(
                                'Sonora version',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                              Text(
                                _installedVersion.isEmpty
                                    ? 'Installed updates download here'
                                    : 'Installed: $_installedVersion',
                                style: const TextStyle(
                                  color: SonoraColors.muted,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (_checkingAppUpdate)
                          const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        else if (_availableUpdate != null)
                          Text(
                            'v${_availableUpdate!.versionName} available',
                            style: const TextStyle(
                              color: SonoraColors.yellow,
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                            ),
                          ),
                      ],
                    ),
                    if (_appUpdateMessage != null) ...<Widget>[
                      const SizedBox(height: 10),
                      Text(
                        _appUpdateMessage!,
                        style: const TextStyle(
                          color: SonoraColors.muted,
                          fontSize: 11.5,
                          height: 1.35,
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[
                        OutlinedButton.icon(
                          onPressed:
                              _checkingAppUpdate ? null : _checkAppUpdate,
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                          label: Text(
                            _checkingAppUpdate
                                ? 'Checking…'
                                : 'Check for updates',
                          ),
                        ),
                        if (_availableUpdate != null)
                          FilledButton.icon(
                            onPressed:
                                _checkingAppUpdate ? null : _openUpdatePopup,
                            icon: const Icon(Icons.download_rounded, size: 18),
                            label: Text(_downloadedUpdateReady
                                ? 'Install update'
                                : 'Download update'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              const SectionHeader(title: 'Engine'),
              SurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        const Icon(
                          Icons.terminal_rounded,
                          color: SonoraColors.yellow,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                'yt-dlp version',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                              Text(
                                'Read independently of engine startup',
                                style: TextStyle(
                                  color: SonoraColors.muted,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (_versionLoading)
                          const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        else
                          Text(
                            _version,
                            style: TextStyle(
                              color: _versionUnavailable
                                  ? SonoraColors.orange
                                  : SonoraColors.yellow,
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                            ),
                          ),
                      ],
                    ),
                    if (_versionUnavailable && !_versionLoading) ...<Widget>[
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: FilledButton.icon(
                          onPressed: _loadVersion,
                          icon: const Icon(Icons.refresh_rounded, size: 17),
                          label: const Text('Retry check'),
                        ),
                      ),
                    ],
                    if (_updating || _versionLoading) ...<Widget>[
                      const SizedBox(height: 12),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: const LinearProgressIndicator(minHeight: 6),
                      ),
                    ],
                    if (_updateMessage != null) ...<Widget>[
                      const SizedBox(height: 10),
                      Text(
                        _updateMessage!,
                        style: const TextStyle(
                          color: SonoraColors.muted,
                          fontSize: 11.5,
                          height: 1.35,
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: (_updating || _versionLoading)
                          ? null
                          : _updateEngine,
                      icon: const Icon(Icons.system_update_rounded, size: 18),
                      label: Text(
                        _updating
                            ? 'Updating…'
                            : _versionLoading
                                ? 'Checking version…'
                                : 'Update engine',
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              const SectionHeader(title: 'Diagnostics'),
              SurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        const Icon(
                          Icons.bug_report_outlined,
                          color: SonoraColors.yellow,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '${diagnostics.entries.length} recorded',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        IconButton(
                          onPressed: diagnostics.isEmpty ? null : _copyDiagnostics,
                          icon: const Icon(Icons.copy_rounded, size: 17),
                          tooltip: 'Copy diagnostics',
                          visualDensity: VisualDensity.compact,
                        ),
                        IconButton(
                          onPressed: diagnostics.isEmpty
                              ? null
                              : () {
                                  diagnostics.clear();
                                  showSonoraSnack(context, 'Diagnostics cleared.');
                                },
                          icon: const Icon(Icons.delete_outline_rounded, size: 18),
                          tooltip: 'Clear diagnostics',
                          visualDensity: VisualDensity.compact,
                        ),
                      ],
                    ),
                    if (diagnostics.isEmpty)
                      const Padding(
                        padding: EdgeInsets.only(top: 6),
                        child: Text(
                          'No errors recorded. Friendly messages are shown in the app; '
                          'technical details land here.',
                          style: TextStyle(
                            color: SonoraColors.muted,
                            fontSize: 11.5,
                            height: 1.35,
                          ),
                        ),
                      )
                    else
                      SizedBox(
                        height: 230,
                        child: ListView.separated(
                          padding: const EdgeInsets.only(top: 8),
                          itemCount: diagnostics.entries.length,
                          separatorBuilder: (_, _) => const Divider(height: 12),
                          itemBuilder: (context, index) {
                            final entry = diagnostics.entries[index];
                            return _DiagnosticTile(entry: entry);
                          },
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              const SectionHeader(title: 'Appearance'),
              const SurfaceCard(
                child: Row(
                  children: <Widget>[
                    Icon(Icons.dark_mode_rounded, color: SonoraColors.yellow),
                    SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            'Dark theme',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            'Sonora is designed dark, always.',
                            style: TextStyle(
                              color: SonoraColors.muted,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.lock_outline_rounded,
                      size: 16,
                      color: SonoraColors.muted,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              const SectionHeader(title: 'About'),
              SurfaceCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: <Widget>[
                    ListTile(
                      leading: const Icon(Icons.description_outlined),
                      title: const Text('Open source licenses'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () {
                        showLicensePage(
                          context: context,
                          applicationName: 'Sonora',
                          applicationVersion: '1.0.0',
                          applicationLegalese: 'Paste. Download. Listen.',
                        );
                      },
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.privacy_tip_outlined),
                      title: const Text('Privacy'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => _showPrivacy(context),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.info_outline_rounded),
                      title: const Text('About Sonora'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () {
                        showAboutDialog(
                          context: context,
                          applicationName: 'Sonora',
                          applicationVersion: '1.0.0',
                          applicationLegalese: 'Paste. Download. Listen.',
                          children: const <Widget>[
                            Text(
                              'An on-device audio downloader and converter. '
                              'Downloads are powered by yt-dlp and FFmpeg. '
                              'Nothing is uploaded to a Sonora server.',
                            ),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              const Center(
                child: Text(
                  'Sonora 1.0.0 · built for local audio',
                  style: TextStyle(color: SonoraColors.muted, fontSize: 10.5),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showPrivacy(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Privacy'),
        content: const SingleChildScrollView(
          child: Text(
            'Sonora runs entirely on your device.\n\n'
            '• Links you paste are sent directly to YouTube or the media host by the '
            'embedded yt-dlp engine. There is no Sonora server.\n'
            '• Downloaded and converted audio stays in the app library, plus a copy '
            'in the destination you choose in Settings (or no extra copy for '
            '“Sonora library only”).\n'
            '• No account, analytics, ads, or telemetry are used.\n'
            '• Diagnostics stay on-device and can be copied or cleared at any time. '
            'They include error codes and sanitized host names, not full URLs.\n\n'
            'Only download content you have the right to use.',
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}

class _DestinationTile extends StatelessWidget {
  const _DestinationTile({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
    this.badge,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;
  final String? badge;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        child: Row(
          children: <Widget>[
            Icon(
              selected
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_unchecked_rounded,
              color: selected ? SonoraColors.yellow : SonoraColors.muted,
              size: 20,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Flexible(
                        child: Text(
                          title,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      if (badge != null) ...<Widget>[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: SonoraColors.yellow.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            badge!,
                            style: const TextStyle(
                              color: SonoraColors.yellow,
                              fontSize: 8.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: SonoraColors.muted,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
            if (actionLabel != null && onAction != null)
              TextButton(
                onPressed: onAction,
                child: Text(actionLabel!),
              ),
          ],
        ),
      ),
    );
  }
}

class _DropdownRow<T> extends StatelessWidget {
  const _DropdownRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final T value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: <Widget>[
          Icon(icon, color: SonoraColors.muted, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                Text(
                  subtitle,
                  style: const TextStyle(
                    color: SonoraColors.muted,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          DropdownButtonHideUnderline(
            child: DropdownButton<T>(
              value: value,
              items: items,
              onChanged: onChanged,
              dropdownColor: SonoraColors.surfaceAlt,
              borderRadius: BorderRadius.circular(14),
              style: const TextStyle(
                color: SonoraColors.text,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DiagnosticTile extends StatelessWidget {
  const _DiagnosticTile({required this.entry});

  final DiagnosticEntry entry;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                '${entry.channel}/${entry.method}',
                style: const TextStyle(
                  color: SonoraColors.yellow,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (entry.code != null)
              Text(
                entry.code!,
                style: const TextStyle(
                  color: SonoraColors.danger,
                  fontSize: 10,
                  fontFamily: 'monospace',
                ),
              ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          entry.displayTime,
          style: const TextStyle(color: SonoraColors.muted, fontSize: 9.5),
        ),
        const SizedBox(height: 3),
        Text(
          entry.message,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 11),
        ),
        if (entry.details != null)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              entry.details!,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: SonoraColors.muted,
                fontSize: 9.5,
                fontFamily: 'monospace',
                height: 1.35,
              ),
            ),
          ),
      ],
    );
  }
}
