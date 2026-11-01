pluginManagement {
    val localProps = java.io.File(rootDir, "local.properties")
    if (localProps.exists()) {
        val text = localProps.readText(Charsets.UTF_8)
        if (text.contains("Masaüstü")) {
            val sanitized = text.replace("/home/kpojk/Masaüstü/GHOST_CHAT/.tools", "/home/kpojk/.tools")
                                .replace("/home/kpojk/Masaüstü", "/home/kpojk/Desktop")
            localProps.writeText(sanitized, Charsets.UTF_8)
            println("Local properties sanitized to ASCII paths inside pluginManagement.")
        }
    }

    val flutterSdkPath =
        run {
            val properties = java.util.Properties()
            localProps.reader(Charsets.UTF_8).use { properties.load(it) }
            val rawPath = properties.getProperty("flutter.sdk")
            require(rawPath != null) { "flutter.sdk not set in local.properties" }
            if (rawPath.contains("Masaüstü")) "/home/kpojk/.tools/flutter" else rawPath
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
    id("com.android.application") version "8.11.1" apply false
    id("org.jetbrains.kotlin.android") version "2.2.20" apply false
}

include(":app")
