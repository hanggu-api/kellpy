import java.util.Properties

plugins {
    id("com.android.application")
    // START: FlutterFire Configuration
    id("com.google.gms.google-services")
    // END: FlutterFire Configuration
    id("com.google.firebase.appdistribution")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
    id("org.jetbrains.kotlin.plugin.compose")
}

// Mapbox: lemos o token PÚBLICO (pk.*) para injetar no AndroidManifest
// e o token SECRETO (sk.*, DOWNLOADS:READ) segue só no ambiente local
// (gradle.properties / variável de ambiente) — nunca versionado.
// Prioridade: -P MAPBOX_PUBLIC_TOKEN > gradle.properties > env > .env local.
val mapboxPublicToken: String = (project.findProperty("MAPBOX_PUBLIC_TOKEN") as String?)
    ?: (project.findProperty("MAPBOX_ACCESS_TOKEN") as String?)
    ?: System.getenv("MAPBOX_PUBLIC_TOKEN")
    ?: run {
        val envFile = rootProject.file("../.env")
        if (envFile.exists()) {
            envFile.readLines()
                .map { it.trim() }
                .firstOrNull { it.startsWith("MAPBOX_PUBLIC_TOKEN=") }
                ?.substringAfter("=")
                ?.trim()
                ?.trim('"', '\'')
                ?.takeIf { it.startsWith("pk.") }
        } else {
            null
        }
    }
    ?: ""
val mapboxDownloadsToken: String = (project.findProperty("MAPBOX_DOWNLOADS_TOKEN") as String?) ?: ""
val signingProperties = Properties().apply {
    val signingPropertiesFile = rootProject.file("key.properties")
    if (signingPropertiesFile.exists()) {
        signingPropertiesFile.inputStream().use { load(it) }
    }
}

android {
    namespace = "com.flowai.app"
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        isCoreLibraryDesugaringEnabled = true
    }

    buildFeatures {
        compose = true
    }

    defaultConfig {
        applicationId = "com.flowai.app"
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // Token Mapbox PÚBLICO (pk.*) injetado no AndroidManifest via placeholder.
        // NUNCA confundir com o token secreto de download (sk.*).
        manifestPlaceholders["MAPBOX_PUBLIC_TOKEN"] = mapboxPublicToken
        manifestPlaceholders["MAPBOX_ACCESS_TOKEN"] = mapboxPublicToken
        manifestPlaceholders["APP_LABEL"] = "Killpy"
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

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
    implementation("androidx.lifecycle:lifecycle-runtime:2.10.0")
    implementation("com.google.android.gms:play-services-location:21.3.0")
    implementation(platform("androidx.compose:compose-bom:2026.03.00"))
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.ui:ui")
    implementation("com.amplifyframework.ui:liveness:1.11.0")
    implementation("com.mapbox.navigationcore:android-ndk27:3.36.1")
    implementation("com.mapbox.navigationcore:ui-maps-ndk27:3.36.1")
    implementation("com.mapbox.navigationcore:voice-ndk27:3.36.1")
    implementation("com.mapbox.navigationcore:tripdata-ndk27:3.36.1")
    implementation("com.mapbox.navigationcore:ui-components-ndk27:3.36.1")
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

firebaseAppDistribution {
    artifactType = "APK"
    releaseNotesFile = "../release-notes.txt"
    testersFile = "../testers.txt"
}
