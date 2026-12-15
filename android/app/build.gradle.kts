import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
    id("com.google.gms.google-services") apply false
}

// The isolated APK has a different Android application identity and uses no production FCM config.
val rtcTestApk = System.getenv("ALSRORI_RTC_TEST_APK") == "1"
// The filter test build has to be a release build: the only question it exists to answer is whether
// the looks hold at real speed, and a debug build is the slowest possible way to ask it. It carries
// its own package id, so it installs beside the real app and can never be taken for it.
val filtersTestApk = System.getenv("ALSRORI_FILTERS_TEST_APK") == "1"
// Neither test build carries the production Firebase config: its google-services.json names one
// package, the real one, so a suffixed package has no client and the release build stops at
// processReleaseGoogleServices. The test APKs therefore have no push, which is what the debug one
// has always had.
if (!rtcTestApk && !filtersTestApk) {
    apply(plugin = "com.google.gms.google-services")
}

// A release build signs with the project keystore when one is present, and falls back to the
// debug key otherwise. CI writes android/key.properties from repository secrets for the length of
// the build and deletes it afterwards, so no key material is ever in the repository.
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties()
if (!rtcTestApk && !filtersTestApk && keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "site.alsrori.app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = "28.2.13676358"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }


    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_11.toString()
    }

    externalNativeBuild {
        cmake {
            path = file("src/main/cpp/CMakeLists.txt")
        }
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "site.alsrori.app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (!rtcTestApk && keystorePropertiesFile.exists()) {
            create("release") {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {
        debug {
            if (rtcTestApk) applicationIdSuffix = ".rtctest"
        }
        release {
            if (filtersTestApk) applicationIdSuffix = ".filterstest"
            require(!rtcTestApk || gradle.startParameter.taskNames.none { it.contains("Release", ignoreCase = true) }) {
                "The isolated RTC APK is debug-only"
            }
            signingConfig = if (!rtcTestApk && keystorePropertiesFile.exists()) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }
}

flutter {
    source = "../.."
}
