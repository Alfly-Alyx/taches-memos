package fr.alyx.taches_memos

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "fr.alyx.taches_memos/premier_plan",
        ).setMethodCallHandler { call, result ->
            val raison = call.argument<String>("raison")
                ?: TravailPremierPlan.RAISON_IA
            try {
                when (call.method) {
                    "debut" -> TravailPremierPlan.envoyer(
                        applicationContext,
                        TravailPremierPlan.ACTION_DEBUT,
                        raison,
                    )
                    "fin" -> TravailPremierPlan.envoyer(
                        applicationContext,
                        TravailPremierPlan.ACTION_FIN,
                        raison,
                    )
                    else -> {
                        result.notImplemented()
                        return@setMethodCallHandler
                    }
                }
                result.success(true)
            } catch (e: Exception) {
                // Démarrage refusé (appli en arrière-plan) : le travail
                // continue sans le service.
                result.success(false)
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "fr.alyx.taches_memos/mise_a_jour",
        ).setMethodCallHandler { call, result ->
            if (call.method != "installer") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val chemin = call.argument<String>("chemin")
            if (chemin == null) {
                result.error("chemin", "Fichier absent", null)
                return@setMethodCallHandler
            }
            // Copie du fichier dans l'installateur hors du fil principal.
            Thread {
                try {
                    MiseAJour.installer(applicationContext, chemin)
                    runOnUiThread { result.success(true) }
                } catch (e: Exception) {
                    runOnUiThread { result.error("installation", e.message, null) }
                }
            }.start()
        }
    }
}
