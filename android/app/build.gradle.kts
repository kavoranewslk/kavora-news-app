import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing: android/key.properties (written by CI from GitHub secrets, never committed).
val keyProps = Properties().apply {
    val f = rootProject.file("key.properties")
    if (f.exists()) FileInputStream(f).use { load(it) }
}
val hasReleaseKey = keyProps.getProperty("storeFile")?.let { file(it).exists() } == true

android {
    namespace = "lk.kavoranews.app"
    compileSdk = maxOf(37, flutter.compileSdkVersion)
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // Required by flutter_local_notifications.
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        applicationId = "lk.kavoranews.app"
        minSdk = maxOf(24, flutter.minSdkVersion)
        targetSdk = maxOf(37, flutter.targetSdkVersion)
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseKey) {
            create("release") {
                storeFile = file(keyProps.getProperty("storeFile"))
                storePassword = keyProps.getProperty("storePassword")
                keyAlias = keyProps.getProperty("keyAlias")
                keyPassword = keyProps.getProperty("keyPassword") ?: keyProps.getProperty("storePassword")
            }
        }
    }

    // Compress native libraries inside the APK: much smaller download for sideloaded installs.
    packaging {
        jniLibs {
            useLegacyPackaging = true
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasReleaseKey) signingConfigs.getByName("release") else signingConfigs.getByName("debug")
            // NOTE: R8 minify/shrink is intentionally OFF. Enabling it on a Flutter release
            // APK obfuscates/strips the plugin registrant and material_ui classes the engine
            // needs at startup, causing an instant native crash on open (debug never hits this).
            // APK size is already kept small via compressed native libs + arm/arm64 only.
            isMinifyEnabled = false
            isShrinkResources = false
        }
    }

    dependenciesInfo {
        // Not uploaded to Play yet; keeps the APK reproducible-friendly for F-Droid style checks.
        includeInApk = false
        includeInBundle = true
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
    implementation("androidx.work:work-runtime-ktx:2.10.5")
    implementation("androidx.core:core-ktx:1.17.0")
}

flutter {
    source = "../.."
}
