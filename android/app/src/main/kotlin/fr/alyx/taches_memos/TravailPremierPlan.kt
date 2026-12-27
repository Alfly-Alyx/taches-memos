package fr.alyx.taches_memos

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager

/**
 * Service au premier plan pendant un travail long : calcul de l'IA locale
 * ou téléchargement du modèle.
 *
 * Sans lui, Android ralentit fortement l'appli dès que l'écran s'éteint
 * (mesuré sur un Pixel 8 : IA environ 5 fois plus lente) et coupe le
 * réseau (Doze). Le service affiche une notification discrète et garde le
 * processeur éveillé (verrou partiel, l'écran peut s'éteindre) ; il
 * s'arrête dès que le travail est fini.
 */
class TravailPremierPlan : Service() {

    private var verrou: PowerManager.WakeLock? = null
    private val travaux = linkedSetOf<String>()

    /** Texte du bouton « Arrêter » ; `null` : pas de bouton. */
    private var libelleArreter: String? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_ARRETER) {
            // Bouton « Arrêter » de la notification : le service s'arrête
            // tout de suite, et l'appli interrompt le calcul.
            travaux.remove(RAISON_IA)
            surArret?.invoke()
            if (travaux.isEmpty()) arreter() else afficher()
            return START_NOT_STICKY
        }
        val raison = intent?.getStringExtra(EXTRA_RAISON) ?: RAISON_IA
        intent?.getStringExtra(EXTRA_ARRETER)?.let { libelleArreter = it }
        if (intent?.action == ACTION_FIN) {
            travaux.remove(raison)
            if (travaux.isEmpty()) {
                arreter()
                return START_NOT_STICKY
            }
        } else {
            travaux.add(raison)
        }
        afficher()
        if (verrou == null) {
            val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
            verrou = pm.newWakeLock(
                PowerManager.PARTIAL_WAKE_LOCK,
                "taches_memos:travail",
            ).apply {
                setReferenceCounted(false)
                // Garde-fou : jamais plus de 2 heures d'affilée.
                acquire(2 * 60 * 60 * 1000L)
            }
        }
        return START_NOT_STICKY
    }

    private fun afficher() {
        val texte = if (travaux.contains(RAISON_TELECHARGEMENT)) {
            "Téléchargement du modèle d'IA…"
        } else {
            "L'IA locale travaille…"
        }
        val gestionnaire =
            getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            gestionnaire.createNotificationChannel(
                NotificationChannel(
                    CANAL,
                    "Travail en cours (IA, téléchargement)",
                    NotificationManager.IMPORTANCE_LOW,
                ).apply { setShowBadge(false) },
            )
        }
        val ouvrir = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE,
        )
        val constructeur = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CANAL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val libelle = libelleArreter
        if (libelle != null && travaux.contains(RAISON_IA)) {
            val arret = PendingIntent.getService(
                this,
                1,
                Intent(this, TravailPremierPlan::class.java).setAction(ACTION_ARRETER),
                PendingIntent.FLAG_IMMUTABLE,
            )
            @Suppress("DEPRECATION")
            constructeur.addAction(
                Notification.Action.Builder(
                    android.R.drawable.ic_menu_close_clear_cancel,
                    libelle,
                    arret,
                ).build(),
            )
        }
        val notification = constructeur
            .setContentTitle("Tâches et mémos")
            .setContentText(texte)
            .setSmallIcon(
                if (travaux.contains(RAISON_TELECHARGEMENT)) {
                    android.R.drawable.stat_sys_download
                } else {
                    android.R.drawable.ic_popup_sync
                },
            )
            .setContentIntent(ouvrir)
            .setOngoing(true)
            .build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            var type = 0
            if (travaux.contains(RAISON_TELECHARGEMENT)) {
                type = type or ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
            }
            if (travaux.contains(RAISON_IA)) {
                type = type or if (Build.VERSION.SDK_INT >= 34) {
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
                } else {
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
                }
            }
            startForeground(NOTIFICATION, notification, type)
        } else {
            startForeground(NOTIFICATION, notification)
        }
    }

    private fun arreter() {
        verrou?.let { if (it.isHeld) it.release() }
        verrou = null
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        stopSelf()
    }

    override fun onDestroy() {
        verrou?.let { if (it.isHeld) it.release() }
        verrou = null
        super.onDestroy()
    }

    companion object {
        const val ACTION_DEBUT = "fr.alyx.taches_memos.TRAVAIL_DEBUT"
        const val ACTION_FIN = "fr.alyx.taches_memos.TRAVAIL_FIN"
        const val ACTION_ARRETER = "fr.alyx.taches_memos.TRAVAIL_ARRETER"
        const val EXTRA_RAISON = "raison"
        const val EXTRA_ARRETER = "arreter"
        const val RAISON_IA = "ia"
        const val RAISON_TELECHARGEMENT = "telechargement"
        private const val CANAL = "travail"
        private const val NOTIFICATION = 7

        /** Prévient l'appli que l'utilisateur a touché « Arrêter ». */
        var surArret: (() -> Unit)? = null

        fun envoyer(
            context: Context,
            action: String,
            raison: String,
            arreter: String? = null,
        ) {
            val intent = Intent(context, TravailPremierPlan::class.java)
                .setAction(action)
                .putExtra(EXTRA_RAISON, raison)
                .putExtra(EXTRA_ARRETER, arreter)
            if (action == ACTION_DEBUT &&
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.O
            ) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }
    }
}
