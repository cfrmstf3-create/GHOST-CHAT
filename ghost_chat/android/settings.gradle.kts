pluginManagement {
    val flutterSdkPath =
        run {
            val localProps = java.io.File(rootDir, "local.properties")
            require(localProps.exists()) { "local.properties not found at ${localProps.path}" }
            val properties = java.util.Properties()
            localProps.reader(Charsets.UTF_8).use { properties.load(it) }
            val rawPath = properties.getProperty("flutter.sdk")
            require(!rawPath.isNullOrBlank()) { "flutter.sdk not set in local.properties" }
            rawPath
        }

    includeBuild("$flutterSdkPath/packages/flutter_tools/gradle")

    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
    id("com.android.application") version "9.3.1" apply false
    id("org.jetbrains.kotlin.android") version "2.4.20" apply false
}

include(":app")
