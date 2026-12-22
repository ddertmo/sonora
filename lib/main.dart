import 'package:material_ui/material_ui.dart';
import 'package:just_audio_background/just_audio_background.dart';

import 'app_scope.dart';
import 'screens/app_shell.dart';
import 'services.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await JustAudioBackground.init(
      androidNotificationChannelId: 'com.sonora.app.playback',
      androidNotificationChannelName: 'Sonora playback',
      androidNotificationIcon: 'drawable/ic_stat_sonora',
      // Ongoing while playing: the playback notification stays pinned in
      // the shade (and QS media controls stay attached) until pause/stop,
      // instead of being swipe-dismissible and vanishing mid-playback.
      // androidStopForegroundOnPause: false keeps the media service (and
      // its QS/lock-screen playback tile) alive while PAUSED too — like
      // other music apps, whose tile stays visible with a play button
      // after pausing. With true, pausing removed the tile entirely.
      // Clearing the queue/stopping playback still removes it.
      androidNotificationOngoing: true,
      androidStopForegroundOnPause: false,
      // Android's media session/SystemUI owns the playback card's progress and
      // icon animation; the app can only supply its tint and ready-to-show
      // artwork. Preload a downscaled cover so the card never opens blank, and
      // tint it Sonora yellow while the track metadata drives its progress.
      notificationColor: SonoraColors.yellow,
      preloadArtwork: true,
      artDownscaleWidth: 512,
      artDownscaleHeight: 512,
    );
  } catch (_) {
    // Keep startup alive even if background-audio init fails.
  }
  try {
    final services = await SonoraServices.create();
    runApp(SonoraApp(services: services));
  } catch (e) {
    runApp(
      MaterialApp(
        theme: buildSonoraTheme(),
        home: Scaffold(
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Center(
                child: Text(
                  'Sonora could not start.\n\n$e',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class SonoraApp extends StatelessWidget {
  const SonoraApp({super.key, required this.services});

  final SonoraServices services;

  @override
  Widget build(BuildContext context) {
    final theme = buildSonoraTheme();
    return SonoraScope(
      services: services,
      child: MaterialApp(
        title: 'Sonora',
        debugShowCheckedModeBanner: false,
        theme: theme,
        darkTheme: theme,
        themeMode: ThemeMode.dark,
        home: const AppShell(),
      ),
    );
  }
}
