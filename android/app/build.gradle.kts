import java.util.Properties

val keystoreProperties = Properties()
val keystorePropsFile = rootProject.file("keystore.properties")
if (keystorePropsFile.exists()) {
    keystorePropsFile.inputStream().use { keystoreProperties.load(it) }
}

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.sonora.app"
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Aki branch: a different applicationId (same "Sonora" app name) so
        // this build installs next to — never over — the main Sonora app.
        applicationId = "com.sonora.app.aki"
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        // youtubedl-android ships a bundled Python + yt-dlp + FFmpeg. Sonora
        // targets 64-bit ARM phones only, enforced by CI's
        // `flutter build apk --split-per-abi` (arm64 variant only).
        // Do NOT re-add ndk.abiFilters here: AGP rejects it together with
        // split-per-abi ("Conflicting configuration"), and it never
        // filtered prebuilt AAR libraries anyway — that is how x86_64 and
        // armeabi-v7a (~138MB) ended up inside the universal APK.
    }

    signingConfigs {
        create("release") {
            // Sign with BOTH schemes explicitly: with minSdk 24 AGP
            // otherwise emits a v2-only APK, which some OEM system
            // installers / file-manager installers reject with a generic
            // "problem parsing the package" error. v1+v2 installs
            // everywhere v2-only does, with no downside here.
            enableV1Signing = true
            enableV2Signing = true
            if (keystorePropsFile.exists()) {
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storeType = "PKCS12"
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
            // Stable release key from CI secrets when present (so in-app
            // updates install over the old app); debug signing only as a
            // local fallback.
            signingConfig = if (keystorePropsFile.exists()) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }

    packaging {
        jniLibs {
            // youtubedl-android executes extracted Python/FFmpeg binaries, so
            // native libraries must live on disk rather than in the APK.
            useLegacyPackaging = true
            // These "libraries" are zip payloads (libpython/libffmpeg) and
            // must not be run through llvm-strip.
            keepDebugSymbols += "**/*.zip.so"
        }
    }
}

repositories {
    mavenCentral()
}

dependencies {
    implementation("io.github.junkfood02.youtubedl-android:library:0.18.1")
    implementation("io.github.junkfood02.youtubedl-android:ffmpeg:0.18.1")
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
