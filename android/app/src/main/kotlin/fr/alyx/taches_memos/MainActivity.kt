package fr.alyx.taches_memos

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.android.FlutterView
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        demanderNotifications()
    }

    /**
     * Retour après un passage en arrière-plan avec le clavier ouvert : la
     * page restait réduite de moitié, comme si le clavier était encore là
     * (Pixel 8, 12/12/2026). Le clavier se ferme pendant que l'appli est
     * arrêtée ; l'animation de fermeture n'arrive pas à son terme et Flutter
     * garde les anciennes marges. Au retour, on redonne directement à la
     * vue Flutter les marges actuelles de la fenêtre.
     */
    override fun onResume() {
        super.onResume()
        rafraichirMarges()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) rafraichirMarges()
    }

    private fun rafraichirMarges() {
        val decor = window?.decorView ?: return
        decor.requestApplyInsets()
        decor.postDelayed({
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                val vue = trouverFlutterView(decor)
                val marges = vue?.rootWindowInsets
                if (vue != null && marges != null) vue.onApplyWindowInsets(marges)
            }
        }, 300)
    }

    private fun trouverFlutterView(v: View): FlutterView? {
        if (v is FlutterView) return v
        if (v is ViewGroup) {
            for (i in 0 until v.childCount) {
                trouverFlutterView(v.getChildAt(i))?.let { return it }
            }
        }
        return null
    }

    /**
     * Android 13 et plus : la notification « travail en cours » du service
     * au premier plan (IA, téléchargement) est masquée sans cette
     * autorisation. Demandée une seule fois, au premier lancement.
     */
    private fun demanderNotifications() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            return
        }
        val prefs = getSharedPreferences("autorisations", MODE_PRIVATE)
        if (prefs.getBoolean("notifications_demandees", false)) return
        prefs.edit().putBoolean("notifications_demandees", true).apply()
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1)
    }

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
            "fr.alyx.taches_memos/diagnostic",
        ).setMethodCallHandler { call, result ->
            if (call.method != "etat") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            try {
                result.success(Diagnostic.etat(applicationContext))
            } catch (e: Exception) {
                result.success(null)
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
