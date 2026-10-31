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
    afterEvaluate {
        val android = extensions.findByType<com.android.build.gradle.BaseExtension>()
        if (android != null) {
            if (name == "flutter_avif_android") {
                // Its API 31 compile SDK is too old for Flutter's AndroidX dependencies.
                val appAndroid = project(":app").extensions
                    .getByType<com.android.build.gradle.BaseExtension>()
                android.compileSdkVersion(requireNotNull(appAndroid.compileSdkVersion))
            }
            // Plugins may declare only a Java target. Do not let Kotlin default
            // to the build JDK version, which can differ from that target.
            tasks.withType<org.jetbrains.kotlin.gradle.tasks.KotlinCompile>().configureEach {
                if (project.name == "flutter_avif_android") {
                    // Version 3.1.0 ships identical Java and Kotlin plugin classes.
                    // Keep the Java implementation to avoid a duplicate class.
                    exclude("**/FlutterAvifPlugin.kt")
                }
                compilerOptions.jvmTarget.set(
                    org.jetbrains.kotlin.gradle.dsl.JvmTarget.fromTarget(
                        android.compileOptions.targetCompatibility.toString()
                    )
                )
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
