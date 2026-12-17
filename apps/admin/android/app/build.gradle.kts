plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "iq.albab.albab_admin"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    // Release lint crashes on a plugin's Java sources (lint bug), so it is
    // skipped for release builds. `flutter analyze` still checks the Dart code.
    lint {
        checkReleaseBuilds = false
        abortOnError = false
    }

    compileOptions {
        // Needed by flutter_local_notifications (alerts for new signups/messages).
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Store ID of the app on Google Play (can never change once published).
        applicationId = "iq.qwk.admin"
        // Experimental build (QWK_BETA=true in CI): its own app ID and name, so it
        // installs next to the store app and never replaces it.
        if (System.getenv("QWK_BETA") == "true") {
            applicationIdSuffix = ".beta"
            manifestPlaceholders["appLabel"] = "QWK إدارة تجريبي"
        } else {
            manifestPlaceholders["appLabel"] = "QWK للإدارة"
        }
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

    // Two keys:
    //  - test: shared test key in the repository, for the APKs testers install.
    //  - upload: the private Google Play upload key. CI decodes it from the
    //    QWK_UPLOAD_KEYSTORE_BASE64 secret and sets QWK_UPLOAD_KEYSTORE and
    //    QWK_UPLOAD_PASSWORD only while building the store bundle (AAB).
    val uploadKeystore = System.getenv("QWK_UPLOAD_KEYSTORE")
    signingConfigs {
        create("test") {
            storeFile = file("../../../signing/test-release.jks")
            storePassword = "albabtest"
            keyAlias = "albab"
            keyPassword = "albabtest"
        }
        if (!uploadKeystore.isNullOrEmpty()) {
            create("upload") {
                storeFile = file(uploadKeystore)
                storePassword = System.getenv("QWK_UPLOAD_PASSWORD")
                keyAlias = "upload"
                keyPassword = System.getenv("QWK_UPLOAD_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("upload")
                ?: signingConfigs.getByName("test")
        }
        debug {
            signingConfig = signingConfigs.getByName("test")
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
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
