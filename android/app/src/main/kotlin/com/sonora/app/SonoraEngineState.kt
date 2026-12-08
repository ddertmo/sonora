package com.sonora.app

/**
 * Process registry shared by the Flutter yt-dlp bridge and the foreground
 * service's Cancel action. yt-dlp's process id is the only handle both sides
 * need to stop the active download.
 */
object SonoraEngineState {
    @Volatile
    var currentProcessId: String? = null
}
