plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.kyora.kyora_chat"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // Los recordatorios (flutter_local_notifications) usan las APIs nuevas de Java en Android antiguos.
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // El applicationId de cada app está en `productFlavors` (abajo).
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

    // Dos apps del mismo código (se eligen con `flutter build apk --flavor admin|family`). Tienen identificadores distintos, así que se
    // instalan a la vez, cada una con sus datos y su sesión: KyraAdmin (solo administradores) y KyraFamily (la de la familia).
    flavorDimensions += "app"
    productFlavors {
        create("admin") {
            dimension = "app"
            applicationId = "com.kyora.kyora_chat"
            manifestPlaceholders["appLabel"] = "KyraAdmin"
        }
        create("family") {
            dimension = "app"
            applicationId = "com.kyora.kyora_chat.family"
            manifestPlaceholders["appLabel"] = "KyraFamily"
        }
    }

    // el modelo de la voz de Kyra (src/admin/assets/kyra_voice) se lee directo del APK
    androidResources {
        noCompress += "onnx"
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
            // reglas de R8 para Vosk/JNA y sherpa-onnx (cargan código nativo por nombre de clase)
            proguardFiles("proguard-rules.pro")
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
    // la escucha de «Kyra» (KyraAdmin): reconocimiento de voz offline, con un modelo pequeño que se descarga la primera vez
    implementation("com.alphacephei:vosk-android:0.3.47@aar")
    implementation("net.java.dev.jna:jna:5.13.0@aar")
    // la voz de Kyra (KyraNeuralVoice): texto a voz offline con un modelo propio. El AAR es de github.com/k2-fsa/sherpa-onnx/releases (v1.13.8)
    implementation(files("libs/sherpa-onnx-1.13.8.aar"))
}

flutter {
    source = "../.."
}
