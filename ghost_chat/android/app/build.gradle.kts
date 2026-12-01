import java.util.Properties
import org.gradle.api.GradleException
import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
    id("com.google.gms.google-services")
}

// Load keystore properties
val keystorePropertiesFile = rootProject.file("keystore.properties")
val keystoreProperties = Properties()
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(keystorePropertiesFile.inputStream())
}

val allowDebugReleaseSigning =
    (project.findProperty("allowDebugReleaseSigning") as String?)
        ?.equals("true", ignoreCase = true) == true
val rawStorePassword = (keystoreProperties["storePassword"] as String?) ?: ""
val rawKeyPassword = (keystoreProperties["keyPassword"] as String?) ?: ""
val rawKeyAlias = (keystoreProperties["keyAlias"] as String?) ?: ""
val rawStoreFile = (keystoreProperties["storeFile"] as String?)?.takeIf { it.isNotBlank() }
val resolvedStoreFile = rawStoreFile?.let { path ->
    file(path).takeIf { it.isFile } ?: rootProject.file(path).takeIf { it.isFile }
}
val hasValidReleaseKeystore = keystorePropertiesFile.exists() &&
    rawStorePassword.isNotBlank() &&
    rawStorePassword != "YOUR_STORE_PASSWORD" &&
    rawKeyAlias.isNotBlank() &&
    rawKeyPassword.isNotBlank() &&
    resolvedStoreFile != null

android {
    namespace = "com.ghostech.ghoschat"
    compileSdk = 36
    ndkVersion = "28.2.13676358"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.ghostech.ghoschat"
        minSdk = 24
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        multiDexEnabled = true
    }

    signingConfigs {
        create("release") {
            keyAlias = rawKeyAlias.ifBlank { "upload" }
            keyPassword = rawKeyPassword
            storeFile = resolvedStoreFile
            storePassword = rawStorePassword
        }
    }

    buildTypes {
        release {
            signingConfig = when {
                hasValidReleaseKeystore -> signingConfigs.getByName("release")
                allowDebugReleaseSigning -> signingConfigs.getByName("debug")
                else -> null
            }
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            
            ndk {
                debugSymbolLevel = "FULL"
            }
        }
    }
    
    packaging {
        jniLibs {
            pickFirsts.add("lib/armeabi-v7a/libc++_shared.so")
            pickFirsts.add("lib/arm64-v8a/libc++_shared.so")
            pickFirsts.add("lib/x86_64/libc++_shared.so")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget.set(JvmTarget.JVM_17)
    }
}

flutter {
    source = "../.."
}

dependencies {
    implementation("androidx.multidex:multidex:2.0.1")
}

gradle.taskGraph.whenReady {
    val hasReleaseBuildTask = allTasks.any { task ->
        task.project.path == project.path &&
            task.name.contains("Release", ignoreCase = false) &&
            !task.name.contains("Test", ignoreCase = true) &&
            !task.name.contains("Lint", ignoreCase = true)
    }
    if (hasReleaseBuildTask && !hasValidReleaseKeystore && !allowDebugReleaseSigning) {
        throw GradleException(
            "Release signing keystore is missing or invalid (${keystorePropertiesFile.path}). " +
                "Provide a valid android/keystore.properties (storeFile, storePassword, keyAlias, keyPassword) " +
                "or pass -PallowDebugReleaseSigning=true for local non-production testing."
        )
    }
}
