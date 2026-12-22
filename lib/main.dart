import 'package:material_ui/material_ui.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_scope.dart';
import 'models.dart';
import 'screens/app_shell.dart';
import 'services.dart';
import 'settings_store.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Notification tint follows the saved theme (yellow in Dark, Aki blue in
  // Aki); read directly from prefs because init runs before services exist.
  final initialPrefs = await SharedPreferences.getInstance();
  final initialPalette = SonoraPalette.forMode(
    appThemeModeFromName(initialPrefs.getString(SettingsStore.themeModeKey)),
  );
  await JustAudioBackground.init(
    androidNotificationChannelId: 'com.sonora.app.aki.playback',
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
    notificationColor: initialPalette.accent,
    preloadArtwork: true,
    artDownscaleWidth: 512,
    artDownscaleHeight: 512,
  );
  final services = await SonoraServices.create();
  runApp(SonoraApp(services: services));
}

class SonoraApp extends StatelessWidget {
  const SonoraApp({super.key, required this.services});

  final SonoraServices services;

  @override
  Widget build(BuildContext context) {
    return SonoraScope(
      services: services,
      child: ListenableBuilder(
        listenable: services.settings,
        builder: (context, _) {
          final palette = SonoraPalette.forMode(
            services.settings.value.themeMode,
          );
          final theme = buildSonoraTheme(palette: palette);
          return MaterialApp(
            title: 'Sonora',
            debugShowCheckedModeBanner: false,
            theme: theme,
            darkTheme: theme,
            themeMode: ThemeMode.dark,
            builder: (context, child) {
              if (!palette.showBackgroundImage) {
                return child ?? const SizedBox.shrink();
              }
              // Aki theme: photo (+ pink overlay + dark scrim so text stays
              // readable) behind the whole app. Screens use a transparent
              // scaffold in this theme so the photo shows through.
              return Stack(
                children: <Widget>[
                  Positioned.fill(
                    child: Image.asset(akiBackgroundAsset, fit: BoxFit.cover),
                  ),
                  Positioned.fill(
                    child: Container(color: akiPink.withValues(alpha: 0.45)),
                  ),
                  Positioned.fill(
                    child: Container(
                      color: Colors.black.withValues(alpha: 0.28),
                    ),
                  ),
                  Positioned.fill(child: child ?? const SizedBox.shrink()),
                ],
              );
            },
            home: const AppShell(),
          );
        },
      ),
    );
  }
}
