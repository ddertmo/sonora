import 'package:shared_preferences/shared_preferences.dart';

import 'app_update_service.dart';
import 'audio_metadata_service.dart';
import 'audius_service.dart';
import 'converter_service.dart';
import 'diagnostics_store.dart';
import 'history_store.dart';
import 'job_foreground_service.dart';
import 'job_manager.dart';
import 'library_store.dart';
import 'lyrics_service.dart';
import 'next_post_preview.dart';
import 'player_service.dart';
import 'post_notification_service.dart';
import 'settings_store.dart';
import 'ytdlp_service.dart';

class SonoraServices {
  SonoraServices({
    required this.settings,
    required this.history,
    required this.library,
    required this.diagnostics,
    required this.converter,
    required this.ytdlp,
    required this.player,
    required this.audioMetadata,
    required this.lyrics,
    required this.jobManager,
    AudiusService? audius,
    AppUpdateService? appUpdates,
    required this.nextPostPreview,
  })  : audius = audius ?? AudiusService(),
        appUpdates = appUpdates ?? AppUpdateService();

  final SettingsStore settings;
  final HistoryStore history;
  final LibraryStore library;
  final DiagnosticsStore diagnostics;
  final ConverterService converter;
  final YtdlpService ytdlp;
  final PlayerService player;
  final AudioMetadataService audioMetadata;
  final LyricsService lyrics;
  final JobManager jobManager;
  final AudiusService audius;
  final AppUpdateService appUpdates;
  final NextPostPreviewController nextPostPreview;

  static Future<SonoraServices> create() async {
    final prefs = await SharedPreferences.getInstance();

    final settings = SettingsStore(prefs);
    final diagnostics = DiagnosticsStore(prefs);
    final history = HistoryStore(prefs);
    final audioMetadata = AudioMetadataService();
    final lyrics = LyricsService(audioMetadata: audioMetadata);
    final library = LibraryStore(prefs, audioMetadata: audioMetadata);

    Future<void> safeLoad(Future<void> Function() load) async {
      try {
        await load();
      } catch (_) {
        // Best-effort: a broken local store must not block app startup.
      }
    }

    await safeLoad(() => settings.load());
    await safeLoad(() => diagnostics.load());
    await safeLoad(() => history.load());
    await safeLoad(() => library.load());

    final converter = ConverterService();
    final ytdlp = YtdlpService(
      converter: converter,
      library: library,
      history: history,
      diagnostics: diagnostics,
      settings: settings,
    );
    final player = PlayerService();
    final jobManager = JobManager(
      executor: YtdlpJobExecutor(ytdlp),
      prefs: prefs,
      notificationBridge: MethodChannelJobNotificationBridge(),
    );
    await safeLoad(() => jobManager.loadPreviews());

    final nextPostPreview = NextPostPreviewController(
      store: NextPostPreviewStore(prefs),
      bridge: MethodChannelPostNotificationBridge(),
      background: MethodChannelNextPostBackgroundBridge(),
    );
    await safeLoad(() => nextPostPreview.load());

    return SonoraServices(
      settings: settings,
      history: history,
      library: library,
      diagnostics: diagnostics,
      converter: converter,
      ytdlp: ytdlp,
      player: player,
      audioMetadata: audioMetadata,
      lyrics: lyrics,
      jobManager: jobManager,
      audius: AudiusService(),
      appUpdates: AppUpdateService(prefs: prefs),
      nextPostPreview: nextPostPreview,
    );
  }

  void dispose() {
    nextPostPreview.dispose();
    jobManager.dispose();
    ytdlp.dispose();
    converter.dispose();
    player.dispose();
    settings.dispose();
    history.dispose();
    library.dispose();
    diagnostics.dispose();
  }
}
