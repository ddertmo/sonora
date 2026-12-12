import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../app_scope.dart';
import '../job_manager.dart';
import '../models.dart';
import '../screens/converter_screen.dart';
import '../screens/discover_screen.dart';
import '../screens/downloader_screen.dart';
import '../screens/home_screen.dart';
import '../screens/library_screen.dart';
import '../screens/settings_screen.dart';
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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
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
    return PopScope(
      canPop: _index == 0,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _index != 0) {
          _select(0);
        }
      },
      child: Scaffold(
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
