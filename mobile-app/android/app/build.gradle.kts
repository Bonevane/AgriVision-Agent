plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.wheatagent.wheat_agent_mobile"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.wheatagent.wheat_agent_mobile"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Two builds of the same code, see lib/app/flavor.dart. Research keeps the
    // original application id so phones that already have it (and its
    // downloaded Gemma model) upgrade in place; farmer installs alongside it.
    flavorDimensions += "app"
    productFlavors {
        create("research") {
            dimension = "app"
            manifestPlaceholders["appLabel"] = "AgriVision Research"
        }
        create("farmer") {
            dimension = "app"
            applicationIdSuffix = ".farmer"
            manifestPlaceholders["appLabel"] = "AgriVision"
        }
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
            // ONNX Runtime looks its Java classes up from native code by name,
            // so R8 must be told not to rename them. Without these rules the
            // release build aborts inside OrtSession.run the first time any
            // model is executed -- the embedder here, and the vision models
            // too. Debug builds are unaffected because they are not minified.
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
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
