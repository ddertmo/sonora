import 'package:material_ui/material_ui.dart';

import 'app_scope.dart';
import 'screens/app_shell.dart';
import 'services.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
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
