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
// Certaines extensions (jni_flutter, utilisée par path_provider) demandent
// la plateforme Android 35, absente du SDK du PC (qui a la 36). Toutes les
// extensions sont donc compilées avec la plateforme 36 de l'appli.
// (Réglé avant l'évaluation des extensions, donc avant le verrouillage de
// leur configuration par le plugin Android.)
subprojects {
    if (name != "app") {
        afterEvaluate {
            val android = extensions.findByName("android") ?: return@afterEvaluate
            val setter =
                android.javaClass.methods.firstOrNull {
                    it.name == "setCompileSdk" && it.parameterCount == 1
                } ?: return@afterEvaluate
            runCatching { setter.invoke(android, 36) }
                .onFailure { logger.warn("compileSdk 36 non appliqué à $name : $it") }
        }
    }
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
