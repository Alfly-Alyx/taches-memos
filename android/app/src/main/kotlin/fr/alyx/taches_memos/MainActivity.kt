package fr.alyx.taches_memos

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.util.Log
import android.view.View
import android.view.ViewGroup
import android.view.WindowInsets
import android.view.inputmethod.InputMethodManager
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
     * (Pixel 8, 12/12/2026). Après HOME, le clavier disparaît pendant que
     * l'appli n'a plus la main sur lui ; au retour, la fenêtre le croit
     * encore affiché (marges du clavier non nulles alors qu'il est fermé)
     * et Flutter garde ces marges. Au retour du fond, on referme donc ce
     * clavier fantôme, puis on redonne à la vue Flutter les marges
     * actuelles de la fenêtre. Lignes « MargesClavier » dans logcat.
     */
    private var retourDuFond = false

    override fun onPause() {
        super.onPause()
        noterMarges("pause")
    }

    override fun onResume() {
        super.onResume()
        retourDuFond = true
        rafraichirMarges("reprise")
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (!hasFocus) return
        if (retourDuFond) {
            retourDuFond = false
            fermerClavierFantome()
        }
        rafraichirMarges("focus")
    }

    /** Le champ a perdu le focus en passant au fond : pas de clavier. */
    private fun fermerClavierFantome() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return
        val marges = window?.decorView?.rootWindowInsets ?: return
        if (!marges.isVisible(WindowInsets.Type.ime())) return
        noterMarges("clavier fantome : fermeture")
        window?.insetsController?.hide(WindowInsets.Type.ime())
    }

    private fun rafraichirMarges(raison: String) {
        val decor = window?.decorView ?: return
        noterMarges(raison)
        decor.requestApplyInsets()
        for (delai in longArrayOf(300, 1000)) {
            decor.postDelayed({
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    val vue = trouverFlutterView(decor)
                    val marges = vue?.rootWindowInsets
                    noterMarges("$raison +$delai ms, vue ${vue != null}")
                    if (vue != null && marges != null) {
                        vue.onApplyWindowInsets(marges)
                    }
                }
            }, delai)
        }
    }

    private fun noterMarges(raison: String) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return
        val marges = window?.decorView?.rootWindowInsets
        val clavier = marges?.getInsets(WindowInsets.Type.ime())
        val imm = getSystemService(InputMethodManager::class.java)
        Log.i(
            "MargesClavier",
            "$raison : clavier visible=${marges?.isVisible(WindowInsets.Type.ime())}" +
                " bas=${clavier?.bottom} saisie=${imm?.isAcceptingText}" +
                " focus=${hasWindowFocus()}",
        )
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
