import java.util.Base64
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Where the permanent signing key is and its passwords. Not in git: see docs/google-drive-sync.md.
val keyFile = rootProject.file("key.properties")
val key = Properties().apply { if (keyFile.exists()) keyFile.inputStream().use { load(it) } }

// Play Protect blocks installing an app from outside a store when its manifest has a notification listener, even one
// that is off. So payments from bank notifications are only in builds made with --dart-define=BANK_NOTIFICATIONS=true.
val bankNotifications = (project.findProperty("dart-defines") as String?).orEmpty().split(",")
    .any { String(Base64.getDecoder().decode(it)) == "BANK_NOTIFICATIONS=true" }

androidComponents {
    onVariants { if (bankNotifications) it.sources.manifests.addStaticManifestFile("src/bankNotifications/AndroidManifest.xml") }
}

android {
    namespace = "com.example.expense_tracker"
    // flutter_local_notifications needs API 37 or newer to compile against.
    compileSdk = maxOf(flutter.compileSdkVersion, 37)
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // Scheduled reminders (flutter_local_notifications) rely on newer Java APIs.
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Never change this after publishing: stores and Google sign-in know the app by it.
        applicationId = "com.whalespend.app"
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
        multiDexEnabled = true
    }

    // The tests of the widgets inflate their real layouts.
    testOptions.unitTests.isIncludeAndroidResources = true

    signingConfigs {
        if (keyFile.exists()) {
            create("release") {
                storeFile = rootProject.file(key.getProperty("storeFile"))
                storePassword = key.getProperty("storePassword")
                keyAlias = key.getProperty("keyAlias")
                keyPassword = key.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            // Without the permanent key the app still builds, but Google sign-in and updates need the real one.
            signingConfig = signingConfigs.findByName("release") ?: signingConfigs.getByName("debug")
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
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
    // Receipts in other scripts. All share one engine, so each adds only about half a megabyte.
    for (script in listOf("chinese", "devanagari", "japanese", "korean")) {
        implementation("com.google.mlkit:text-recognition-$script:16.0.1")
    }
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.robolectric:robolectric:4.18")
}
