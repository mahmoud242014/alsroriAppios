allprojects {
    repositories {
        google()
        /* Google's own mirror of Maven Central. Maven Central answered 429 Too Many Requests to
           this build's runners three times in a row (2026-12-23) and the release could not resolve
           io.github.webrtc-sdk:android; the mirror serves the same artifacts without that limit.
           It is asked first, so a busy Maven Central cannot fail a build. */
        maven { url = uri("https://maven-central.storage-download.googleapis.com/maven2/") }
        /* JitPack as another source; it does not carry io.github.webrtc-sdk (404 there), so it is
           not a substitute for the mirror, only one more place to look before Maven Central. */
        maven { url = uri("https://jitpack.io") }
        mavenCentral()
    }
}

val newBuildDir: Directory = rootProject.layout.buildDirectory.dir("../../build").get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}

subprojects {
    afterEvaluate {
        if (project.hasProperty("android")) {
            val androidExtension = project.extensions.getByName("android")
                as com.android.build.gradle.BaseExtension
            val currentCompileSdk = androidExtension.compileSdkVersion
                ?.substringAfter("android-")
                ?.toIntOrNull()
            if (currentCompileSdk == null || currentCompileSdk < 34) {
                androidExtension.compileSdkVersion(35)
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
