# youtubedl-android: keep the embedded Python/yt-dlp bridge and JSON mapper.
-keep class com.yausername.** { *; }
-keep class org.apache.commons.compress.archivers.zip.** { *; }
-keep class com.fasterxml.jackson.** { *; }
-dontwarn org.apache.commons.compress.**
-dontwarn com.fasterxml.jackson.**

# audio_service / just_audio_background: media session components are named
# in the manifest and notification icons are resolved at runtime.
-keep class com.ryanheise.audioservice.** { *; }
-keep interface com.ryanheise.audioservice.** { *; }
-keep class androidx.media.** { *; }
-dontwarn androidx.media.**
