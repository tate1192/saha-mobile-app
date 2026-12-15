plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
    // Applies the Firebase configuration from google-services.json to the build.
    id("com.google.gms.google-services")
}

android {
    namespace = "com.softteknik.saha"
    // flutter_local_notifications compiles against Android SDK 37 (Flutter
    // 3.50's default is 36); compileSdk is backward compatible, targetSdk
    // stays on Flutter's default.
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // Required by flutter_local_notifications (java.time on old Android).
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.softteknik.saha"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Sabit imza anahtari: CI her kosuda yeni bir debug anahtari uretiyor, bu yuzden
    // APK'nin imzasi degisiyor ve telefonda uzerine kurulum "paket cakismasi" ile
    // reddediliyordu. Anahtar GH secret'larindan gelir (SAHA_KEYSTORE*); yoksa debug.
    signingConfigs {
        create("saha") {
            val storePath = System.getenv("SAHA_KEYSTORE")
            if (storePath != null) {
                storeFile = file(storePath)
                storeType = "PKCS12"
                storePassword = System.getenv("SAHA_KEYSTORE_PASSWORD")
                keyAlias = System.getenv("SAHA_KEY_ALIAS")
                keyPassword = System.getenv("SAHA_KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (System.getenv("SAHA_KEYSTORE") != null) {
                signingConfigs.getByName("saha")
            } else {
                signingConfigs.getByName("debug")
            }
        }
        debug {
            if (System.getenv("SAHA_KEYSTORE") != null) {
                signingConfig = signingConfigs.getByName("saha")
            }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}

flutter {
    source = "../.."
}
