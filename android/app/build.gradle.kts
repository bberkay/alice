import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// The build that measures itself is installed as its own app, "Feather test",
// so the Feather that is read with and its library are never touched by a test.
val diagnostics = System.getenv("LEAF_DIAGNOSTICS") == "1"

// Feather is signed with a key of its own, so that it can always be updated in
// place, from whatever machine. The key is kept outside the repository, with
// a file beside it that says where it is and what opens it. Where there is
// none, as on anyone else's machine, the debug key signs instead; and "Feather
// test" is always signed with that.
val keyFile = File(
    System.getenv("LEAF_KEY_PROPERTIES") ?: "${System.getProperty("user.home")}/.config/leaf/signing/key.properties",
)
val ownKey = keyFile.exists() && !diagnostics
val keyProperties = Properties().apply { if (ownKey) keyFile.inputStream().use { load(it) } }

android {
    namespace = "io.github.bberkay.leaf"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    // For the colour behind the icon, which is set below.
    buildFeatures {
        resValues = true
    }

    signingConfigs {
        if (ownKey) {
            create("leaf") {
                storeFile = file(keyProperties.getProperty("storeFile"))
                storePassword = keyProperties.getProperty("storePassword")
                keyAlias = keyProperties.getProperty("keyAlias")
                keyPassword = keyProperties.getProperty("keyPassword")
            }
        }
    }

    defaultConfig {
        applicationId = "io.github.bberkay.leaf"
        if (diagnostics) applicationIdSuffix = ".diag"
        manifestPlaceholders["appLabel"] = if (diagnostics) "Feather test" else "Feather"
        // The two are told apart on the phone by the colour behind the leaf.
        resValue("color", "ic_launcher_background", if (diagnostics) "#6E665B" else "#2F5D50")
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

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName(if (ownKey) "leaf" else "debug")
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
