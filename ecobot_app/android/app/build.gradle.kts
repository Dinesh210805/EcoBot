import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.ecobot.ecobot_app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        applicationId = "com.ecobot.ecobot_app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        multiDexEnabled = true
    }

    // Release signing, as in Flutter's Android deployment guide: the upload
    // key is read from android/key.properties (git-ignored). Without that
    // file the release build is unsigned, never quietly debug-signed.
    val keyProperties = rootProject.file("key.properties")
    if (keyProperties.exists()) {
        val key = Properties().apply { keyProperties.inputStream().use { load(it) } }
        signingConfigs {
            create("release") {
                keyAlias = key.getProperty("keyAlias")
                keyPassword = key.getProperty("keyPassword")
                storeFile = file(key.getProperty("storeFile"))
                storePassword = key.getProperty("storePassword")
            }
        }
    }

    // Compress native libraries inside the APK. LiteRT-LM ships large .so files
    // (including Qualcomm NPU kernels); stored uncompressed they more than
    // double a direct-download APK. They are extracted once on install.
    packaging {
        jniLibs {
            useLegacyPackaging = true
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("release")
        }
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}

flutter {
    source = "../.."
}
