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

// Load keystore configuration (environment variables take precedence over keystore.properties)
val keystorePropertiesFile = rootProject.file("keystore.properties")
val keystoreProperties = Properties()
if (keystorePropertiesFile.exists()) {
    keystorePropertiesFile.inputStream().use { keystoreProperties.load(it) }
}

fun keystoreSetting(envName: String, propName: String): String =
    System.getenv(envName)?.takeIf { it.isNotBlank() }
        ?: (keystoreProperties[propName] as String?)?.takeIf { it.isNotBlank() }
        ?: ""

val allowDebugReleaseSigning =
    (project.findProperty("allowDebugReleaseSigning") as String?)
        ?.equals("true", ignoreCase = true) == true
val rawStorePassword = keystoreSetting("GHOST_KEYSTORE_STORE_PASSWORD", "storePassword")
val rawKeyPassword = keystoreSetting("GHOST_KEYSTORE_KEY_PASSWORD", "keyPassword")
val rawKeyAlias = keystoreSetting("GHOST_KEYSTORE_ALIAS", "keyAlias")
val rawStoreFile = keystoreSetting("GHOST_KEYSTORE_FILE", "storeFile").takeIf { it.isNotBlank() }
val resolvedStoreFile = rawStoreFile?.let { path ->
    file(path).takeIf { it.isFile } ?: rootProject.file(path).takeIf { it.isFile }
}
val hasValidReleaseKeystore =
    rawStorePassword.isNotBlank() &&
    rawStorePassword != "YOUR_STORE_PASSWORD" &&
    rawKeyAlias.isNotBlank() &&
    rawKeyPassword.isNotBlank() &&
    rawKeyPassword != "YOUR_KEY_PASSWORD" &&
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
        applicationId = "com.GHOSTECH.GHOSCHAT"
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

    lint {
        checkReleaseBuilds = false
        abortOnError = false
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
            "Release signing keystore is missing or invalid. " +
                "Set GHOST_KEYSTORE_FILE / GHOST_KEYSTORE_ALIAS / GHOST_KEYSTORE_STORE_PASSWORD / GHOST_KEYSTORE_KEY_PASSWORD " +
                "environment variables, provide a valid ${keystorePropertiesFile.path} " +
                "(see android/keystore.properties.example), or pass -PallowDebugReleaseSigning=true for local non-production testing."
        )
    }
}
