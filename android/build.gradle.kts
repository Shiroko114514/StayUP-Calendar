import com.android.build.api.variant.LibraryAndroidComponentsExtension

plugins {
    // Expose the AGP DSL to this root project without applying the app plugin.
    id("com.android.application") apply false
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

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    // fluttertoast 8.2.14 declares compileSdk 33, but its resolved AndroidX AARs
    // require API 34+. Align this library with the app's API 36 at DSL finalization,
    // after the plugin's own build script has set compileSdk.
    if (name == "fluttertoast") {
        pluginManager.withPlugin("com.android.library") {
            extensions.getByType<LibraryAndroidComponentsExtension>().finalizeDsl { dsl ->
                dsl.compileSdk = maxOf(dsl.compileSdk ?: 0, 36)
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
