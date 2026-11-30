plugins {
    id("com.google.gms.google-services") version "4.4.4" apply false
}

allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

open class FlutterMockExtension {
    val compileSdkVersion: Int = 36
    val minSdkVersion: Int = 24
    val targetSdkVersion: Int = 36
    val ndkVersion: String = "28.2.13676358"
}

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)

    if (project.name != "app") {
        project.extensions.extraProperties.set("flutter", FlutterMockExtension())

        project.plugins.withId("com.android.library") {
            val androidExt = project.extensions.findByName("android")
            if (androidExt is org.gradle.api.plugins.ExtensionAware) {
                androidExt.extensions.extraProperties.set("flutter", FlutterMockExtension())
            }
            if ((project.name == "firebase_database" || project.name == "firebase_storage") &&
                !project.plugins.hasPlugin("org.jetbrains.kotlin.android") &&
                !project.plugins.hasPlugin("kotlin-android")
            ) {
                project.plugins.apply("org.jetbrains.kotlin.android")
                project.tasks.withType(org.jetbrains.kotlin.gradle.tasks.KotlinCompile::class.java).configureEach {
                    compilerOptions {
                        jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
                    }
                }
            }
        }
    }

    afterEvaluate {
        if (project.plugins.hasPlugin("com.android.library")) {
            val android = project.extensions.findByName("android")
            if (android is com.android.build.gradle.BaseExtension) {
                android.compileSdkVersion(36)
            }
        }
    }
}

subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}

