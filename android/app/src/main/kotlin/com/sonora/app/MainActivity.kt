package com.sonora.app

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.ContentResolver
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.DocumentsContract
import android.provider.Settings
import android.content.pm.PackageInfo
import android.util.Base64
import androidx.core.content.FileProvider
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import java.util.concurrent.TimeUnit
import android.provider.MediaStore
import com.yausername.ffmpeg.FFmpeg
import com.yausername.youtubedl_android.YoutubeDL
import com.yausername.youtubedl_android.YoutubeDLRequest
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.util.UUID
import java.util.concurrent.Executors

class MainActivity : AudioServiceActivity() {

    private val mainHandler = Handler(Looper.getMainLooper())
    private val engineExecutor = Executors.newSingleThreadExecutor()
    private val versionExecutor = Executors.newSingleThreadExecutor()
    private val ioExecutor = Executors.newCachedThreadPool()

    private val initLock = Any()

    @Volatile
    private var engineReady = false

    private var eventSink: EventChannel.EventSink? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        MethodChannel(messenger, "sonora/ytdlp").setMethodCallHandler { call, result ->
            handleYtdlp(call, result)
        }

        EventChannel(messenger, "sonora/ytdlp/events").setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                }
            },
        )

        MethodChannel(messenger, "sonora/mediastore").setMethodCallHandler { call, result ->
            handleMediaStore(call, result)
        }

        MethodChannel(messenger, "sonora/jobs").setMethodCallHandler { call, result ->
            handleJobs(call, result)
        }

        MethodChannel(messenger, "sonora/installer").setMethodCallHandler { call, result ->
            handleInstaller(call, result)
        }

        MethodChannel(messenger, "sonora/post_notification").setMethodCallHandler { call, result ->
            handlePostNotification(call, result)
        }
    }

    // ---------------------------------------------------------------------
    // In-app updater installer (same pattern as OC Console, with NickBar's
    // pre-install verification: same package, newer version, same signer)
    // ---------------------------------------------------------------------

    private fun handleInstaller(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "installApk") {
            result.notImplemented()
            return
        }
        val path = call.argument<String>("path")
        if (path.isNullOrBlank()) {
            result.error("BAD_PATH", "No APK path provided.", null)
            return
        }
        try {
            val file = File(path)
            verifyUpdateApk(file)
            val uri = FileProvider.getUriForFile(
                this,
                "$packageName.fileprovider",
                file,
            )
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            result.success(true)
        } catch (t: Throwable) {
            result.error("INSTALL_FAILED", causeChain(t), null)
        }
    }

    private fun verifyUpdateApk(file: File) {
        if (!file.exists() || file.length() <= 0L) {
            throw IOException("Update file is missing or empty.")
        }
        @Suppress("DEPRECATION")
        val flags = PackageManager.GET_SIGNING_CERTIFICATES
        val manager = packageManager
        val installed = manager.getPackageInfo(packageName, flags)
        val archive = manager.getPackageArchiveInfo(file.absolutePath, flags)
            ?: throw IOException("Downloaded file is not a valid APK.")
        if (archive.packageName != installed.packageName) {
            throw IOException("Update APK is for a different app.")
        }
        if (archive.longVersionCode <= installed.longVersionCode) {
            throw IOException("Update APK is not newer than the installed app.")
        }
        val minSdk = archive.applicationInfo?.minSdkVersion ?: Int.MAX_VALUE
        if (minSdk > Build.VERSION.SDK_INT) {
            throw IOException("Update requires a newer Android version.")
        }
        if (signerFingerprints(archive) != signerFingerprints(installed)) {
            throw IOException("Update signing certificate does not match the installed app.")
        }
    }

    private fun signerFingerprints(info: PackageInfo): Set<String> {
        val signatures = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            info.signingInfo?.apkContentsSigners
        } else {
            @Suppress("DEPRECATION")
            info.signatures
        } ?: return emptySet()
        return signatures.map { signature ->
            Base64.encodeToString(signature.toByteArray(), Base64.NO_WRAP)
        }.toSet()
    }

    // ---------------------------------------------------------------------
    // yt-dlp bridge
    // ---------------------------------------------------------------------

    private fun handleYtdlp(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "initEngine" -> runEngine("YTDLP_INIT", result) {
                ensureEngine()
                mapOf(
                    "ready" to true,
                    "version" to engineVersion(),
                    // 0.18.1 exposes no public pythonPath getter. Python is
                    // bundled inside the AAR as libpython.zip.so.
                    "python" to "bundled (libpython)",
                )
            }

            "getVersion" -> versionExecutor.execute {
                val version = try {
                    YoutubeDL.getInstance().versionName(applicationContext) ?: "Unavailable"
                } catch (t: Throwable) {
                    "Unavailable"
                }
                mainHandler.post { result.success(version) }
            }

            "updateEngine" -> runEngine("YTDLP_UPDATE", result) {
                ensureEngine()
                val status = YoutubeDL.getInstance()
                    .updateYoutubeDL(applicationContext, YoutubeDL.UpdateChannel.STABLE)
                mapOf(
                    "version" to engineVersion(),
                    "status" to (status?.name ?: "UNKNOWN"),
                )
            }

            "getInfo" -> {
                val url = call.argument<String>("url")
                if (url.isNullOrBlank()) {
                    result.error("YTDLP_ERROR", "A video URL is required.", null)
                    return
                }
                runEngine("YTDLP_ERROR", result) {
                    ensureEngine()
                    val info = YoutubeDL.getInstance().getInfo(url)
                    mapOf(
                        "title" to (info.title ?: info.fulltitle ?: "Untitled"),
                        "thumbnail" to (info.thumbnail ?: ""),
                        "durationSeconds" to info.duration,
                        "uploader" to (info.uploader ?: info.extractor ?: ""),
                        "webpageUrl" to (info.webpageUrl ?: url),
                    )
                }
            }

            "getStreamUrl" -> {
                val url = call.argument<String>("url")
                if (url.isNullOrBlank()) {
                    result.error("YTDLP_ERROR", "A video URL is required.", null)
                    return
                }
                runEngine("YTDLP_ERROR", result) {
                    ensureEngine()
                    // -g prints the direct media URL(s) without downloading, so
                    // the app can preview the audio while the real download
                    // runs in the background (best-audio only; ExoPlayer plays
                    // the returned stream directly).
                    val request = YoutubeDLRequest(url)
                        .addOption("--format", "bestaudio[ext=m4a]/bestaudio/best")
                        .addOption("--no-playlist")
                        .addOption("--no-warnings")
                        .addOption("-g")
                    val response = YoutubeDL.getInstance().execute(request)
                    val streamUrl = response.out.lines()
                        .map { it.trim() }
                        .firstOrNull { it.startsWith("http") }
                        ?: throw IOException("The engine returned no audio stream.")
                    mapOf("streamUrl" to streamUrl)
                }
            }

            "searchVideos" -> {
                val input = call.argument<String>("input")?.trim()
                if (input.isNullOrBlank()) {
                    result.error("YTDLP_ERROR", "A search query is required.", null)
                    return
                }
                runEngine("YTDLP_SEARCH", result) {
                    ensureEngine()
                    val request = YoutubeDLRequest(input)
                        .addOption("--flat-playlist")
                        .addOption("--dump-single-json")
                        .addOption("--no-warnings")
                    val response = YoutubeDL.getInstance().execute(request)
                    val out = response.out.trim()
                    if (out.isEmpty()) {
                        throw IOException("Search returned no data (exit ${response.exitCode}).")
                    }
                    out
                }
            }

            "download" -> {
                val url = call.argument<String>("url")
                val outDirPath = call.argument<String>("outDirPath")
                val rawBase = call.argument<String>("fileNameBase")
                val processId = call.argument<String>("processId")
                    ?: "sonora-${UUID.randomUUID()}"

                if (url.isNullOrBlank() || outDirPath.isNullOrBlank()) {
                    result.error(
                        "YTDLP_ERROR",
                        "url and outDirPath are required.",
                        null,
                    )
                    return
                }

                runEngine("YTDLP_ERROR", result) {
                    ensureEngine()
                    val outDir = File(outDirPath)
                    if (!outDir.exists() && !outDir.mkdirs()) {
                        throw IOException("Could not create output directory: $outDirPath")
                    }
                    val fileNameBase = sanitizeFileBase(rawBase ?: "sonora_audio")
                    val before = outDir.listFiles()?.map { it.absolutePath }?.toSet() ?: emptySet()

                    val request = YoutubeDLRequest(url)
                        .addOption("--format", "bestaudio/best")
                        .addOption("--no-playlist")
                        .addOption("--no-mtime")
                        .addOption("--newline")
                        .addOption("--retries", 3)
                        .addOption("-o", File(outDir, "$fileNameBase.%(ext)s").absolutePath)

                    SonoraEngineState.currentProcessId = processId
                    try {
                        val response = YoutubeDL.getInstance().execute(
                            request,
                            processId,
                        ) { progress, etaSeconds, line ->
                            emit(
                                mapOf(
                                    "kind" to "download",
                                    "percent" to progress.toDouble(),
                                    "etaSeconds" to etaSeconds,
                                    "line" to line,
                                ),
                            )
                        }

                        val created = outDir.listFiles()
                            ?.filter { it.isFile && !it.name.endsWith(".part") && !it.name.endsWith(".ytdl") }
                            ?.filter { it.absolutePath !in before }
                            ?.maxByOrNull { it.length() }
                            ?: outDir.listFiles()
                                ?.filter { it.isFile && isMediaFile(it) }
                                ?.maxByOrNull { it.lastModified() }

                        if (created == null) {
                            throw IOException(
                                "Download finished (exit ${response.exitCode}) but no output file was found.",
                            )
                        }

                        mapOf(
                            "filePath" to created.absolutePath,
                            "sizeBytes" to created.length(),
                            "exitCode" to response.exitCode,
                        )
                    } finally {
                        SonoraEngineState.currentProcessId = null
                    }
                }
            }

            "cancelDownload" -> {
                val requestedId = call.argument<String>("processId")
                val processId = requestedId ?: SonoraEngineState.currentProcessId
                val canceled = if (processId != null) {
                    try {
                        YoutubeDL.getInstance().destroyProcessById(processId)
                    } catch (t: Throwable) {
                        false
                    }
                } else {
                    false
                }
                result.success(canceled)
            }

            else -> result.notImplemented()
        }
    }

    private fun ensureEngine() {
        if (engineReady) return
        synchronized(initLock) {
            if (engineReady) return
            YoutubeDL.getInstance().init(applicationContext)
            FFmpeg.getInstance().init(applicationContext)
            engineReady = true
        }
    }

    private fun engineVersion(): String = try {
        YoutubeDL.getInstance().versionName(applicationContext) ?: "Unavailable"
    } catch (t: Throwable) {
        "Unavailable"
    }

    private fun runEngine(
        errorCode: String,
        result: MethodChannel.Result,
        block: () -> Any?,
    ) {
        engineExecutor.execute {
            try {
                val value = block()
                mainHandler.post { result.success(value) }
            } catch (canceled: YoutubeDL.CanceledException) {
                mainHandler.post {
                    result.error("CANCELED", "Operation canceled.", null)
                }
            } catch (t: Throwable) {
                val detail = causeChain(t)
                mainHandler.post {
                    result.error(
                        errorCode,
                        detail,
                        mapOf(
                            "cause" to detail,
                            "type" to t.javaClass.name,
                        ),
                    )
                }
            }
        }
    }

    private fun emit(event: Map<String, Any?>) {
        mainHandler.post { eventSink?.success(event) }
    }

    private fun isMediaFile(file: File): Boolean {
        val ext = file.extension.lowercase()
        return ext in setOf("mp3", "m4a", "aac", "opus", "ogg", "wav", "flac", "webm", "mp4", "mkv")
    }

    private fun sanitizeFileBase(raw: String): String {
        val cleaned = raw
            .replace(Regex("[\\\\/:*?\"<>|\\p{Cntrl}]"), "_")
            .trim()
            .trim('.')
        return if (cleaned.isEmpty()) "sonora_audio" else cleaned.take(80)
    }

    private fun causeChain(throwable: Throwable): String {
        val parts = mutableListOf<String>()
        var current: Throwable? = throwable
        var depth = 0
        while (current != null && depth < 12) {
            val message = current.message?.takeIf { it.isNotBlank() } ?: "(no message)"
            parts.add("${current.javaClass.simpleName}: $message")
            current = current.cause
            depth++
        }
        return parts.joinToString(" <- ")
    }

    // ---------------------------------------------------------------------
    // Foreground job notification bridge
    // ---------------------------------------------------------------------

    private fun handleJobs(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "startJobService", "updateJobNotification" -> {
                val intent = Intent(this, SonoraJobService::class.java).apply {
                    action = if (call.method == "startJobService") {
                        SonoraJobService.ACTION_START
                    } else {
                        SonoraJobService.ACTION_UPDATE
                    }
                    putExtra(
                        SonoraJobService.EXTRA_TITLE,
                        call.argument<String>("title") ?: "Sonora job",
                    )
                    putExtra(
                        SonoraJobService.EXTRA_TEXT,
                        call.argument<String>("text") ?: "Working…",
                    )
                    putExtra(
                        SonoraJobService.EXTRA_PROGRESS,
                        call.argument<Int>("progressPercent") ?: -1,
                    )
                }
                try {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        startForegroundService(intent)
                    } else {
                        startService(intent)
                    }
                    result.success(true)
                } catch (t: Throwable) {
                    // Missing POST_NOTIFICATIONS or FGS restrictions must not
                    // fail the Dart job itself.
                    result.error("JOBS_SERVICE_ERROR", causeChain(t), null)
                }
            }

            "stopJobService" -> {
                stopService(Intent(this, SonoraJobService::class.java))
                result.success(true)
            }

            else -> result.notImplemented()
        }
    }

    // ---------------------------------------------------------------------
    // Floating post confirmation bridge
    // ---------------------------------------------------------------------

    private fun handlePostNotification(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "canDrawOverlays" -> result.success(Settings.canDrawOverlays(this))

            "openOverlaySettings" -> {
                val intent = Intent(
                    Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                    Uri.parse("package:$packageName"),
                ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                try {
                    startActivity(intent)
                    result.success(true)
                } catch (_: ActivityNotFoundException) {
                    try {
                        startActivity(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION)
                            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        result.success(true)
                    } catch (t: Throwable) {
                        result.error("OVERLAY_SETTINGS_ERROR", causeChain(t), null)
                    }
                } catch (t: Throwable) {
                    result.error("OVERLAY_SETTINGS_ERROR", causeChain(t), null)
                }
            }

            "showPostPublished" -> {
                val title = call.argument<String>("title")
                    ?.trim()?.take(160)
                    ?.takeIf { it.isNotEmpty() }
                    ?: PostNotificationService.DEFAULT_TITLE
                val text = call.argument<String>("text")?.trim()?.take(160).orEmpty()
                val intent = Intent(this, PostNotificationService::class.java).apply {
                    putExtra(PostNotificationService.EXTRA_TITLE, title)
                    putExtra(PostNotificationService.EXTRA_TEXT, text)
                }
                try {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        startForegroundService(intent)
                    } else {
                        startService(intent)
                    }
                    result.success(true)
                } catch (t: Throwable) {
                    result.error("POST_SERVICE_ERROR", causeChain(t), null)
                }
            }

            "schedulePreviewCheck" -> {
                val request = PeriodicWorkRequestBuilder<NextPostPreviewWorker>(
                    6,
                    TimeUnit.HOURS,
                ).build()
                WorkManager.getInstance(this).enqueueUniquePeriodicWork(
                    "next_post_preview_check",
                    ExistingPeriodicWorkPolicy.KEEP,
                    request,
                )
                result.success(true)
            }

            "consumePendingPreviewFloat" -> {
                val prefs = getSharedPreferences(
                    NextPostPreviewWorker.PREFS_NAME,
                    Context.MODE_PRIVATE,
                )
                val pending = prefs.getBoolean(NextPostPreviewWorker.KEY_PENDING_FLOAT, false)
                if (pending) {
                    prefs.edit()
                        .putBoolean(NextPostPreviewWorker.KEY_PENDING_FLOAT, false)
                        .apply()
                }
                result.success(pending)
            }

            "savePreviewMarker" -> {
                val draftId = call.argument<String>("draftId").orEmpty()
                val intendedAtMs = call.argument<Number>("intendedAtMs")?.toLong() ?: 0L
                getSharedPreferences(
                    NextPostPreviewWorker.PREFS_NAME,
                    Context.MODE_PRIVATE,
                ).edit()
                    .putString(NextPostPreviewWorker.KEY_DRAFT_ID, draftId)
                    .putLong(NextPostPreviewWorker.KEY_INTENDED_AT_MS, intendedAtMs)
                    .apply()
                result.success(true)
            }

            else -> result.notImplemented()
        }
    }

    // ---------------------------------------------------------------------
    // MediaStore bridge
    // ---------------------------------------------------------------------

    private fun handleMediaStore(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "saveToMusic" -> {
                val filePath = call.argument<String>("filePath")
                if (filePath.isNullOrBlank()) {
                    result.error("MEDIASTORE_ERROR", "filePath is required.", null)
                    return
                }
                val displayName = sanitizeDisplayName(
                    call.argument<String>("displayName") ?: File(filePath).name,
                )
                val mime = call.argument<String>("mime") ?: "audio/mpeg"
                val title = call.argument<String>("title") ?: displayName.substringBeforeLast('.')
                val artist = call.argument<String>("artist") ?: "Sonora"
                val collection = (call.argument<String>("collection") ?: "audio").lowercase()
                val relativePath =
                    call.argument<String>("relativePath") ?: "Music/Sonora"

                ioExecutor.execute {
                    try {
                        val uri = saveToMusicInternal(
                            sourcePath = filePath,
                            displayName = displayName,
                            mime = mime,
                            title = title,
                            artist = artist,
                            collection = collection,
                            relativePath = relativePath,
                        )
                        mainHandler.post { result.success(uri.toString()) }
                    } catch (security: SecurityException) {
                        mainHandler.post {
                            result.error("MEDIASTORE_PERMISSION", causeChain(security), null)
                        }
                    } catch (t: Throwable) {
                        mainHandler.post {
                            result.error("MEDIASTORE_ERROR", causeChain(t), null)
                        }
                    }
                }
            }

            "saveToTree" -> {
                val filePath = call.argument<String>("filePath")
                val treeUri = call.argument<String>("treeUri")
                if (filePath.isNullOrBlank() || treeUri.isNullOrBlank()) {
                    result.error(
                        "MEDIASTORE_ERROR",
                        "filePath and treeUri are required.",
                        null,
                    )
                    return
                }
                val displayName = sanitizeDisplayName(
                    call.argument<String>("displayName") ?: File(filePath).name,
                )
                val mime = call.argument<String>("mime") ?: "audio/mpeg"

                ioExecutor.execute {
                    try {
                        val uri = saveToTreeInternal(
                            sourcePath = filePath,
                            treeUri = treeUri,
                            displayName = displayName,
                            mime = mime,
                        )
                        mainHandler.post { result.success(uri.toString()) }
                    } catch (security: SecurityException) {
                        mainHandler.post {
                            result.error("MEDIASTORE_PERMISSION", causeChain(security), null)
                        }
                    } catch (t: Throwable) {
                        mainHandler.post {
                            result.error("MEDIASTORE_ERROR", causeChain(t), null)
                        }
                    }
                }
            }

            "renameMedia" -> {
                val rawUri = call.argument<String>("uri")
                val rawName = call.argument<String>("displayName")
                if (rawUri.isNullOrBlank() || rawName.isNullOrBlank()) {
                    result.error(
                        "MEDIASTORE_ERROR",
                        "uri and displayName are required.",
                        null,
                    )
                    return
                }
                val displayName = sanitizeDisplayName(rawName)

                ioExecutor.execute {
                    try {
                        val values = ContentValues().apply {
                            put(MediaStore.MediaColumns.DISPLAY_NAME, displayName)
                        }
                        val updated = applicationContext.contentResolver.update(
                            Uri.parse(rawUri),
                            values,
                            null,
                            null,
                        )
                        mainHandler.post { result.success(updated > 0) }
                    } catch (t: Throwable) {
                        mainHandler.post {
                            result.error("MEDIASTORE_ERROR", causeChain(t), null)
                        }
                    }
                }
            }

            else -> result.notImplemented()
        }
    }

    private fun saveToMusicInternal(
        sourcePath: String,
        displayName: String,
        mime: String,
        title: String,
        artist: String,
        collection: String,
        relativePath: String,
    ): Uri {
        val source = File(sourcePath)
        if (!source.exists() || source.length() <= 0L) {
            throw IOException("Source file is missing or empty: $sourcePath")
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            return saveToMediaStore(
                source,
                displayName,
                mime,
                title,
                artist,
                collection,
                relativePath,
            )
        }

        if (checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            throw SecurityException(
                "Storage permission is required to save a public copy on Android 9 and older.",
            )
        }

        val isDownloads = collection == "downloads"
        val baseDirectory = if (isDownloads) {
            Environment.DIRECTORY_DOWNLOADS
        } else {
            Environment.DIRECTORY_MUSIC
        }
        val folderName = relativePath.substringAfterLast('/').ifBlank { "Sonora" }
        val publicDirectory = Environment.getExternalStoragePublicDirectory(baseDirectory)
        val targetDirectory = File(publicDirectory, folderName)
        if (!targetDirectory.exists() && !targetDirectory.mkdirs()) {
            throw IOException("Could not create ${relativePath} directory.")
        }
        if (!targetDirectory.canWrite()) {
            val readable = if (isDownloads) "Downloads" else "Music"
            throw IOException(
                "The $readable/$folderName folder is not writable on this Android version. " +
                    "Sonora kept the track in its library.",
            )
        }

        var destination = File(targetDirectory, displayName)
        if (destination.exists()) {
            val ext = displayName.substringAfterLast('.', "")
            val base = displayName.substringBeforeLast('.', displayName)
            val suffix = if (ext.isEmpty()) "" else ".$ext"
            destination = File(
                targetDirectory,
                "${base}_${System.currentTimeMillis()}$suffix",
            )
        }
        source.copyTo(destination, overwrite = false)
        MediaScannerConnection.scanFile(
            applicationContext,
            arrayOf(destination.absolutePath),
            arrayOf(mime),
            null,
        )
        return Uri.fromFile(destination)
    }

    private fun saveToMediaStore(
        source: File,
        displayName: String,
        mime: String,
        title: String,
        artist: String,
        collection: String,
        relativePath: String,
    ): Uri {
        val resolver = applicationContext.contentResolver
        val isDownloads = collection == "downloads"
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, displayName)
            put(MediaStore.MediaColumns.MIME_TYPE, mime)
            put(MediaStore.MediaColumns.RELATIVE_PATH, relativePath)
            put(MediaStore.MediaColumns.IS_PENDING, 1)
            if (isDownloads) {
                // Downloads has no artist field; TITLE is still a media column
                // supported by most providers.
                put(MediaStore.MediaColumns.TITLE, title)
            } else {
                put(MediaStore.Audio.Media.TITLE, title)
                put(MediaStore.Audio.Media.ARTIST, artist)
                put(MediaStore.Audio.Media.IS_MUSIC, 1)
            }
        }

        val collectionUri = if (isDownloads) {
            MediaStore.Downloads.EXTERNAL_CONTENT_URI
        } else {
            MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
        }
        val uri = resolver.insert(collectionUri, values)
            ?: throw IOException("MediaStore refused to create the ${relativePath} entry.")

        try {
            resolver.openOutputStream(uri)?.use { output ->
                source.inputStream().use { input -> input.copyTo(output) }
            } ?: throw IOException("Could not open MediaStore output stream.")

            val publish = ContentValues().apply {
                put(MediaStore.MediaColumns.IS_PENDING, 0)
            }
            resolver.update(uri, publish, null, null)
            return uri
        } catch (t: Throwable) {
            try {
                resolver.delete(uri, null, null)
            } catch (_: Throwable) {
                // Best-effort cleanup only.
            }
            throw t
        }
    }

    private fun saveToTreeInternal(
        sourcePath: String,
        treeUri: String,
        displayName: String,
        mime: String,
    ): Uri {
        val source = File(sourcePath)
        if (!source.exists() || source.length() <= 0L) {
            throw IOException("Source file is missing or empty: $sourcePath")
        }

        val resolver = applicationContext.contentResolver
        val tree = Uri.parse(treeUri)
        val treeDocumentId = DocumentsContract.getTreeDocumentId(tree)
        val parentUri = DocumentsContract.buildDocumentUriUsingTree(tree, treeDocumentId)

        // Providers may auto-rename duplicates and return the final URI. When
        // createDocument returns null (or throws), retry with " (2)"…" (5)".
        var created = createTreeDocument(resolver, parentUri, mime, displayName)
        if (created == null) {
            val dot = displayName.lastIndexOf('.')
            val base = if (dot > 0) displayName.substring(0, dot) else displayName
            val suffix = if (dot > 0) displayName.substring(dot) else ""
            for (index in 2..5) {
                created = createTreeDocument(
                    resolver,
                    parentUri,
                    mime,
                    "$base ($index)$suffix",
                )
                if (created != null) break
            }
        }
        if (created == null) {
            throw IOException(
                "The selected folder refused to create a file named $displayName.",
            )
        }
        val document = created

        try {
            resolver.openOutputStream(document, "wt")?.use { output ->
                source.inputStream().use { input -> input.copyTo(output) }
            } ?: throw IOException("Could not open an output stream in the custom folder.")
            return document
        } catch (t: Throwable) {
            try {
                DocumentsContract.deleteDocument(resolver, document)
            } catch (_: Throwable) {
                // Best-effort cleanup only.
            }
            throw t
        }
    }

    private fun createTreeDocument(
        resolver: ContentResolver,
        parentUri: Uri,
        mime: String,
        displayName: String,
    ): Uri? {
        return try {
            DocumentsContract.createDocument(resolver, parentUri, mime, displayName)
        } catch (_: Throwable) {
            null
        }
    }

    private fun sanitizeDisplayName(raw: String): String {
        val cleaned = raw
            .replace(Regex("[\\\\/:*?\"<>|\\p{Cntrl}]"), "_")
            .trim()
            .trim('.')
        if (cleaned.isEmpty()) return "sonora_audio.mp3"
        if (cleaned.length <= 120) return cleaned

        val ext = cleaned.substringAfterLast('.', "")
        val base = cleaned.substringBeforeLast('.', cleaned)
        val suffix = if (ext.isEmpty()) "" else ".$ext"
        return base.take(120 - suffix.length) + suffix
    }

    override fun onDestroy() {
        engineExecutor.shutdown()
        versionExecutor.shutdown()
        ioExecutor.shutdown()
        super.onDestroy()
    }
}
