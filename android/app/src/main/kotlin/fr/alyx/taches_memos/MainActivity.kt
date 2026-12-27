package fr.alyx.taches_memos

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.OpenableColumns
import android.provider.Settings
import android.webkit.MimeTypeMap
import java.io.File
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
        if (savedInstanceState == null) {
            lirePartage(intent)
            lireRappel(intent)
        }
    }

    // ------------------------------------------------- Partage vers l'appli

    /** Texte et fichiers partagés vers l'appli, pas encore lus par Flutter. */
    private var texteEnAttente: String? = null
    private val fichiersEnAttente = mutableListOf<Uri>()
    private var canalPartage: MethodChannel? = null

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (lireRappel(intent)) canalRappels?.invokeMethod("nouvelle", null)
        if (lirePartage(intent)) canalPartage?.invokeMethod("nouveau", null)
    }

    // ------------------------------------------------------------- Rappels

    /** Tâche d'une notification touchée, pas encore ouverte par Flutter. */
    private var tacheAOuvrir: String? = null
    private var canalRappels: MethodChannel? = null

    private fun lireRappel(intent: Intent?): Boolean {
        val id = intent?.getStringExtra(Rappels.EXTRA_TACHE) ?: return false
        // Relancée depuis les applis récentes : notification déjà ouverte.
        if ((intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0) {
            return false
        }
        intent.removeExtra(Rappels.EXTRA_TACHE)
        tacheAOuvrir = id
        return true
    }

    /**
     * Autorisation des notifications : question d'Android si elle peut
     * encore être posée, sinon réglages de l'appli.
     */
    private fun autoriserRappels() {
        val refusee = Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        if (refusee &&
            shouldShowRequestPermissionRationale(Manifest.permission.POST_NOTIFICATIONS)
        ) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1)
            return
        }
        val reglages = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
        } else {
            Intent(
                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.fromParts("package", packageName, null),
            )
        }
        startActivity(reglages)
    }

    /** Page d'Android « Alarmes et rappels » de l'appli. */
    private fun autoriserAlarmesExactes() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return
        startActivity(
            Intent(
                Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM,
                Uri.fromParts("package", packageName, null),
            ),
        )
    }

    /** Garde le contenu d'un partage (« Partager » ou « Ouvrir avec »). */
    private fun lirePartage(intent: Intent?): Boolean {
        if (intent == null) return false
        // Relancée depuis les applis récentes : Android redonne le partage
        // d'origine, déjà importé (et dont le lien a souvent expiré).
        if ((intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0) {
            return false
        }
        val uris = mutableListOf<Uri>()
        when (intent.action) {
            Intent.ACTION_SEND -> {
                val uri = if (Build.VERSION.SDK_INT >= 33) {
                    intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra(Intent.EXTRA_STREAM)
                }
                if (uri != null) uris.add(uri)
            }
            Intent.ACTION_SEND_MULTIPLE -> {
                val liste = if (Build.VERSION.SDK_INT >= 33) {
                    intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM)
                }
                if (liste != null) uris.addAll(liste)
            }
            Intent.ACTION_VIEW -> intent.data?.let { uris.add(it) }
            else -> return false
        }
        val texte = intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()
        if (uris.isEmpty() && texte.isNullOrBlank()) return false
        if (!texte.isNullOrBlank()) {
            texteEnAttente = listOfNotNull(texteEnAttente, texte).joinToString("\n\n")
        }
        fichiersEnAttente.addAll(uris)
        // Lu une seule fois (pas de nouvel import si l'activité est recréée).
        intent.action = Intent.ACTION_MAIN
        Log.i("Partage", "texte=${texte?.length ?: 0} fichiers=${uris.size}")
        return true
    }

    /** Copie un fichier partagé dans le cache, sous son nom d'origine. */
    private fun copier(uri: Uri, n: Int): String? {
        var nom: String? = null
        try {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                ?.use { c -> if (c.moveToFirst()) nom = c.getString(0) }
        } catch (e: Exception) {
            Log.w("Partage", "nom illisible : $e")
        }
        if (nom == null) nom = uri.lastPathSegment?.substringAfterLast('/')
        var nomSur = (nom ?: "partage").replace(Regex("[\\\\/:*?\"<>|]"), "_")
        if (!nomSur.contains('.')) {
            val ext = contentResolver.getType(uri)?.let {
                MimeTypeMap.getSingleton().getExtensionFromMimeType(it)
            }
            if (ext != null) nomSur += ".$ext"
        }
        // Un sous-dossier par fichier : le nom d'origine est gardé tel quel.
        val dossier = File(File(cacheDir, "partage"), "$n").apply { mkdirs() }
        val cible = File(dossier, nomSur)
        return try {
            contentResolver.openInputStream(uri)?.use { entree ->
                cible.outputStream().use { sortie -> entree.copyTo(sortie) }
            } ?: return null
            cible.absolutePath
        } catch (e: Exception) {
            Log.w("Partage", "copie impossible : $e")
            null
        }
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

    /** Bouton « Arrêter » de la notification de l'IA. */
    private var surArret: (() -> Unit)? = null

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        // Une nouvelle activité a pu s'inscrire entre-temps.
        if (TravailPremierPlan.surArret === surArret) TravailPremierPlan.surArret = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        canalPartage = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "fr.alyx.taches_memos/partage",
        ).apply {
            setMethodCallHandler { call, result ->
                if (call.method != "recuperer") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val texte = texteEnAttente
                val uris = fichiersEnAttente.toList()
                texteEnAttente = null
                fichiersEnAttente.clear()
                if (texte == null && uris.isEmpty()) {
                    result.success(null)
                    return@setMethodCallHandler
                }
                // Copie hors du fil principal (gros PDF).
                Thread {
                    File(cacheDir, "partage").deleteRecursively()
                    val chemins = uris.mapIndexedNotNull { i, u -> copier(u, i) }
                    runOnUiThread {
                        result.success(mapOf("texte" to texte, "fichiers" to chemins))
                    }
                }.start()
            }
        }
        canalRappels = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "fr.alyx.taches_memos/rappels",
        ).apply {
            setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "programmer" -> {
                            Rappels.programmer(
                                applicationContext,
                                call.argument<String>("liste") ?: "[]",
                                call.argument<List<String>>("actives") ?: emptyList(),
                                call.argument<String>("canal") ?: "Rappels",
                            )
                            result.success(null)
                        }
                        "autorise" -> result.success(Rappels.autorises(applicationContext))
                        "demander" -> {
                            autoriserRappels()
                            result.success(null)
                        }
                        "exacts" -> result.success(Rappels.exacts(applicationContext))
                        "demander_exacts" -> {
                            autoriserAlarmesExactes()
                            result.success(null)
                        }
                        "ouverte" -> {
                            result.success(tacheAOuvrir)
                            tacheAOuvrir = null
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error("rappels", e.toString(), null)
                }
            }
        }
        val canalPremierPlan = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "fr.alyx.taches_memos/premier_plan",
        )
        surArret = { canalPremierPlan.invokeMethod("arrete", null) }
        TravailPremierPlan.surArret = surArret
        canalPremierPlan.setMethodCallHandler { call, result ->
            val raison = call.argument<String>("raison")
                ?: TravailPremierPlan.RAISON_IA
            try {
                when (call.method) {
                    "debut" -> TravailPremierPlan.envoyer(
                        applicationContext,
                        TravailPremierPlan.ACTION_DEBUT,
                        raison,
                        call.argument<String>("arreter"),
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
            "fr.alyx.taches_memos/reseau",
        ).setMethodCallHandler { call, result ->
            if (call.method != "limitee") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            // Connexion facturée au volume (données mobiles, partage) ou
            // absente : pas de gros téléchargement automatique.
            try {
                val cm = getSystemService(android.net.ConnectivityManager::class.java)
                result.success(cm == null || cm.activeNetwork == null || cm.isActiveNetworkMetered)
            } catch (e: Exception) {
                result.success(true)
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
