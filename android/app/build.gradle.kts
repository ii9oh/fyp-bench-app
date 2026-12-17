import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "com.sohaibalamodi.fypbenchapp"
    compileSdk = flutter.compileSdkVersion
    // The engine .so is prebuilt by native/build_android.sh with NDK 27 (DESIGN.md D3, D7);
    // Gradle only uses this NDK to strip it, so pin the same one.
    ndkVersion = "27.0.12077973"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_11.toString()
    }

    defaultConfig {
        // A new id, so the earlier native FYPBench app stays installed for parity
        // checks (docs/DESIGN.md D11).
        applicationId = "com.sohaibalamodi.fypbenchapp"
        // Android 9: the floor of the reference llama.cpp build (DESIGN.md D3, D11).
        minSdk = 28
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // arm64 only: the engine is built for arm64-v8a alone (DESIGN.md D7, D11).
        // gradle.properties sets disable-abi-filtering=true so the Flutter plugin keeps this list.
        ndk {
            abiFilters.clear()
            abiFilters += listOf("arm64-v8a")
        }
    }

    // Release signing uses ANDROID_KEYSTORE_* or android/key.properties when present. Without a
    // keystore the release build falls back to the debug key, so `flutter build apk --release`
    // always yields an installable APK; this app is sideloaded with adb, never published.
    val envKeystore = System.getenv("ANDROID_KEYSTORE_PATH")
    val hasReleaseKeystore = envKeystore != null || keystoreProperties["storeFile"] != null

    signingConfigs {
        if (hasReleaseKeystore) {
            create("release") {
                if (envKeystore != null) {
                    storeFile = file(envKeystore)
                    keyAlias = System.getenv("ANDROID_KEYSTORE_ALIAS")
                    keyPassword = System.getenv("ANDROID_KEYSTORE_PRIVATE_KEY_PASSWORD")
                    storePassword = System.getenv("ANDROID_KEYSTORE_PASSWORD")
                } else {
                    keyAlias = keystoreProperties["keyAlias"] as String?
                    keyPassword = keystoreProperties["keyPassword"] as String?
                    storeFile = keystoreProperties["storeFile"]?.let { file(it) }
                    storePassword = keystoreProperties["storePassword"] as String?
                }
            }
        }
    }

    buildTypes {
        getByName("release") {
            signingConfig = signingConfigs.getByName(if (hasReleaseKeystore) "release" else "debug")
            isMinifyEnabled = true
            proguardFiles(
                getDefaultProguardFile("proguard-android.txt"),
                "proguard-rules.pro"
            )
        }
        getByName("debug") {
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    implementation("org.jetbrains.kotlin:kotlin-stdlib:2.2.10")
}
