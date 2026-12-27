import java.util.Base64
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Clé de signature des versions publiées : android/key.properties (jamais
// dans le dépôt) ou variables d'environnement (GitHub Actions). Toutes les
// versions doivent être signées avec la même clé, sinon Android refuse la
// mise à jour. Sans clé, signature de test (débogage).
val cle = Properties().apply {
    val f = rootProject.file("key.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}
fun valeurCle(nom: String, variable: String): String? =
    cle.getProperty(nom) ?: System.getenv(variable)?.takeIf { it.isNotEmpty() }
val fichierCle = valeurCle("storeFile", "ANDROID_KEYSTORE_PATH")

// Version Google Play : `flutter build appbundle --dart-define=PLAY_STORE=true`.
// Flutter transmet ses --dart-define ici, codés en base64 : un seul réglage
// pour le code Dart et pour le manifeste.
val versionPlay = (project.findProperty("dart-defines") as String?)
    ?.split(",")
    ?.any { String(Base64.getDecoder().decode(it)) == "PLAY_STORE=true" }
    ?: false
if (versionPlay && fichierCle == null) {
    logger.warn(
        "Version Google Play signée avec la clé de débogage : bonne pour un " +
            "essai, refusée par Google Play (voir docs/GOOGLE-PLAY.md).",
    )
}

android {
    namespace = "fr.alyx.taches_memos"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "fr.alyx.taches_memos"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // Téléphones 64 bits seulement (et émulateur x86-64) : sur un
        // téléphone 32 bits, Android refuse l'installation (« application
        // incompatible ») au lieu d'une appli qui plante au démarrage
        // (choix d'Alyx, 17/12/2026). Le plugin Flutter a déjà posé ses
        // ABI par défaut (dont armeabi-v7a) : on les remplace.
        ndk {
            abiFilters.clear()
            abiFilters.addAll(listOf("arm64-v8a", "x86_64"))
        }
    }

    signingConfigs {
        if (fichierCle != null) {
            create("publication") {
                storeFile = rootProject.file(fichierCle)
                storePassword = valeurCle("storePassword", "ANDROID_KEYSTORE_PASSWORD")
                keyAlias = valeurCle("keyAlias", "ANDROID_KEY_ALIAS")
                keyPassword = valeurCle("keyPassword", "ANDROID_KEY_PASSWORD")
            }
        }
    }

    if (versionPlay) {
        for (nom in listOf("debug", "release")) {
            // Le manifeste de débogage ne contient qu'INTERNET, déjà présent
            // dans le manifeste principal : il peut être remplacé.
            sourceSets.getByName(nom).manifest.srcFile("src/play/AndroidManifest.xml")
        }
    }

    buildTypes {
        release {
            signingConfig = if (fichierCle != null) {
                signingConfigs.getByName("publication")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
