import java.util.Properties

plugins {
    id("com.android.application")
    // START: FlutterFire Configuration
    id("com.google.gms.google-services")
    // END: FlutterFire Configuration
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Mapbox: lemos o token PÚBLICO (pk.*) para injetar no AndroidManifest
// e o token SECRETO (sk.*, DOWNLOADS:READ) segue só no ambiente local
// (gradle.properties / variável de ambiente) — nunca versionado.
// Prioridade: -P MAPBOX_PUBLIC_TOKEN > gradle.properties > env.
val mapboxPublicToken: String = (project.findProperty("MAPBOX_PUBLIC_TOKEN") as String?)
    ?: (project.findProperty("MAPBOX_ACCESS_TOKEN") as String?)
    ?: System.getenv("MAPBOX_PUBLIC_TOKEN")
    ?: ""
val mapboxDownloadsToken: String = (project.findProperty("MAPBOX_DOWNLOADS_TOKEN") as String?) ?: ""

val signingProperties = Properties().apply {
    val signingPropertiesFile = rootProject.file("key.properties")
    if (signingPropertiesFile.exists()) {
        signingPropertiesFile.inputStream().use { load(it) }
    }
}

android {
    namespace = "com.velodireto.app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.velodireto.app"
        // Mapbox SDK requires minSdk 21+
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // Token Mapbox PÚBLICO (pk.*) injetado no AndroidManifest via placeholder.
        // NUNCA confundir com o token secreto de download (sk.*).
        manifestPlaceholders["MAPBOX_PUBLIC_TOKEN"] = mapboxPublicToken
        manifestPlaceholders["MAPBOX_ACCESS_TOKEN"] = mapboxPublicToken
    }

    buildTypes {
        release {
            // Assinatura release via key.properties (NAO versionado).
            // Sem key.properties (ex.: CI), usa debug para nao quebrar o build.
            if (signingProperties.getProperty("storeFile") != null) {
                signingConfig = signingConfigs.create("release") {
                    keyAlias = signingProperties.getProperty("keyAlias")
                    keyPassword = signingProperties.getProperty("keyPassword")
                    storeFile = signingProperties.getProperty("storeFile")?.let { rootProject.file(it) }
                    storePassword = signingProperties.getProperty("storePassword")
                }
            } else {
                signingConfig = signingConfigs.getByName("debug")
            }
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
