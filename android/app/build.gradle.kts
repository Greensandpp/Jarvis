plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.privateagent.private_agent"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // Required by flutter_local_notifications (java.time APIs on older devices).
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.greensoil.jarvis.tamiltest"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        // minSdk 26: foreground-service types, gesture APIs and notification channels
        // all behave consistently from Android 8.0 upwards.
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // One codebase, two separately installable apps (distinct application IDs,
    // so neither overwrites the owner's existing JARVIS installs):
    //   standard → com.greensoil.jarvis.unified.<buildtype suffix>      (Play-Protect-friendly)
    //   full     → com.greensoil.jarvis.unified.full.<buildtype suffix> (original permissions)
    flavorDimensions += "access"
    productFlavors {
        create("standard") {
            dimension = "access"
            applicationId = "com.greensoil.jarvis.unified"
            versionNameSuffix = "-standard"
        }
        create("full") {
            dimension = "access"
            applicationId = "com.greensoil.jarvis.unified.full"
            versionNameSuffix = "-full"
        }
    }

    buildTypes {
        getByName("debug") {
            // ONE Complete QA 1.5.1 (owner APK): com.greensoil.jarvis.unified.full.onecompleteqa,
            // versionName 1.5.1-full-one-complete-qa, versionCode 2007.
            applicationIdSuffix = ".onecompleteqa"
            versionNameSuffix = "-one-complete-qa"
        }
        release {
            // Isolated visual-only test APK. Separate from Stable JARVIS and debug staging.
            applicationIdSuffix = ".visualrelease"
            versionNameSuffix = "-visual-release-qa"
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    // Required by flutter_local_notifications for java.time support below API 26+.
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
