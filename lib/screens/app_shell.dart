import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../app_scope.dart';
import '../app_update_service.dart';
import '../job_manager.dart';
import '../models.dart';
import '../screens/converter_screen.dart';
import '../screens/discover_screen.dart';
import '../screens/downloader_screen.dart';
import '../screens/home_screen.dart';
import '../screens/library_screen.dart';
import '../screens/settings_screen.dart';
import '../screens/update_screen.dart';
import '../theme.dart';
import '../widgets/brand.dart';
import '../widgets/job_bar.dart';
import '../widgets/sonora_modal.dart';
import 'player_bar.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WidgetsBindingObserver {
  int _index = 0;
  JobManager? _jobs;
  bool _presentingAlert = false;
  bool _autoUpdateChecked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_autoUpdateChecked) {
      _autoUpdateChecked = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _maybeAutoOpenUpdatePage();
      });
    }
    final jobs = SonoraScope.of(context).jobManager;
    if (_jobs == jobs) return;
    _jobs?.removeListener(_onJobsChanged);
    _jobs = jobs;
    jobs.addListener(_onJobsChanged);
    _onJobsChanged();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _jobs?.removeListener(_onJobsChanged);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _onJobsChanged();
  }

  /// Silent launch check: opens the full-screen Update page once for a newer
  /// version that was never auto-shown. Any failure is swallowed so a bad
  /// connection never interrupts startup.
  Future<void> _maybeAutoOpenUpdatePage() async {
    try {
      final updates = SonoraScope.of(context).appUpdates;
      final latest = await updates.fetchLatestUpdate();
      final current = await updates.currentVersionCode();
      final lastShown = await updates.lastAutoShownVersionCode();
      if (!shouldOpenUpdatePage(
        manual: false,
        latestVersionCode: latest.versionCode,
        currentVersionCode: current,
        lastAutoShownVersionCode: lastShown,
      )) {
        return;
      }
      if (!mounted) return;
      // Mark before pushing: if the user leaves the app on this page, the
      // next launch must not open the same version again.
      await updates.markUpdateAutoShown(latest.versionCode);
      final downloaded = await updates.verifiedDownloadedUpdate(latest);
      final installedLabel = await updates.currentVersionLabel();
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => UpdateScreen(
            latestInfo: latest,
            installedVersionLabel: installedLabel,
            currentVersionCode: current,
            downloadedFile: downloaded,
          ),
        ),
      );
    } catch (_) {
      // Deliberately silent — no dialog, snackbar, or interrupted launch.
    }
  }

  void _select(int index) {
    if (_index == index) return;
    setState(() => _index = index);
  }

  void _onJobsChanged() {
    final jobs = _jobs;
    if (!mounted || jobs == null || !jobs.hasPendingAlerts || _presentingAlert) {
      return;
    }
    _presentingAlert = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        await _presentPendingAlerts();
      } finally {
        _presentingAlert = false;
      }
    });
  }

  Future<void> _presentPendingAlerts() async {
    while (mounted) {
      final jobs = _jobs;
      if (jobs == null) return;
      if (SonoraModalGate.isShowing) {
        // Another modal is open; do not claim the alert yet.
        Timer(const Duration(milliseconds: 350), _onJobsChanged);
        return;
      }
      final alert = jobs.takeNextAlert();
      if (alert == null) return;
      await _showAlert(alert);
    }
  }

  Future<void> _showAlert(PendingJobAlert alert) async {
    if (!mounted) return;
    final services = SonoraScope.of(context);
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
      title: mapped?.title ?? 'Something went wrong',
      message: mapped?.message ??
          'Sonora could not finish that task. Please try again.',
      details: mapped?.diagnostics,
      onRetry: () async {
        services.jobManager.retryJob(alert.job);
      },
    );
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
            message: 'Sharing a finished track failed.',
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
    final palette = SonoraPalette.of(context);
    return PopScope(
      canPop: _index == 0,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _index != 0) {
          _select(0);
        }
      },
      child: Scaffold(
        backgroundColor: palette.showBackgroundImage
            ? Colors.transparent
            : SonoraColors.background,
        body: Column(
          children: <Widget>[
            Expanded(
              child: IndexedStack(
                index: _index,
                children: <Widget>[
                  HomeScreen(
                    onOpenConverter: () => _select(3),
                    onOpenLibrary: () => _select(4),
                  ),
                  const DownloaderScreen(),
                  const DiscoverScreen(),
                  const ConverterScreen(),
                  const LibraryScreen(),
                  const SettingsScreen(),
                ],
              ),
            ),
            const JobBar(),
            ListenableBuilder(
              listenable: services.player,
              builder: (context, _) {
                if (services.player.currentTrack == null) {
                  return const SizedBox.shrink();
                }
                return const PlayerBar();
              },
            ),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _index,
          onDestinationSelected: _select,
          destinations: const <NavigationDestination>[
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home_rounded),
              label: 'Home',
            ),
            NavigationDestination(
              icon: Icon(Icons.download_outlined),
              selectedIcon: Icon(Icons.download_rounded),
              label: 'Download',
            ),
            NavigationDestination(
              icon: Icon(Icons.explore_outlined),
              selectedIcon: Icon(Icons.explore_rounded),
              label: 'Discover',
            ),
            NavigationDestination(
              icon: Icon(Icons.swap_horiz_rounded),
              selectedIcon: Icon(Icons.swap_horiz_rounded),
              label: 'Convert',
            ),
            NavigationDestination(
              icon: Icon(Icons.library_music_outlined),
              selectedIcon: Icon(Icons.library_music_rounded),
              label: 'Library',
            ),
            NavigationDestination(
              icon: Icon(Icons.settings_outlined),
              selectedIcon: Icon(Icons.settings_rounded),
              label: 'Settings',
            ),
          ],
        ),
        backgroundColor: SonoraColors.background,
      ),
    );
  }
}
