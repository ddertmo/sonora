import 'package:material_ui/material_ui.dart';
import 'package:just_audio_background/just_audio_background.dart';

import 'app_scope.dart';
import 'screens/app_shell.dart';
import 'services.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await JustAudioBackground.init(
    androidNotificationChannelId: 'com.sonora.app.playback',
    androidNotificationChannelName: 'Sonora playback',
    // Ongoing while playing: the playback notification stays pinned in
    // the shade (and QS media controls stay attached) until pause/stop,
    // instead of being swipe-dismissible and vanishing mid-playback.
    // androidStopForegroundOnPause still removes it when paused.
    androidNotificationOngoing: true,
    androidStopForegroundOnPause: true,
  );
  final services = await SonoraServices.create();
  runApp(SonoraApp(services: services));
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
