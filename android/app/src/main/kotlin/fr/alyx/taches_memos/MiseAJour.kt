package fr.alyx.taches_memos

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.os.Build
import java.io.File

/**
 * Installation d'une nouvelle version de l'application (fichier .apk
 * téléchargé depuis les publications GitHub et vérifié par l'appli).
 *
 * Passe par l'installateur de paquets d'Android : il demande toujours la
 * confirmation de l'utilisateur (et, la première fois, l'autorisation
 * d'installer des applications depuis cette source).
 */
object MiseAJour {
    const val ACTION_RESULTAT = "fr.alyx.taches_memos.RESULTAT_INSTALLATION"

    fun installer(context: Context, chemin: String) {
        val apk = File(chemin)
        val installateur = context.packageManager.packageInstaller
        val parametres = PackageInstaller.SessionParams(
            PackageInstaller.SessionParams.MODE_FULL_INSTALL,
        ).apply {
            setAppPackageName(context.packageName)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                setRequireUserAction(
                    PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED,
                )
            }
        }
        val id = installateur.createSession(parametres)
        installateur.openSession(id).use { session ->
            apk.inputStream().use { entree ->
                session.openWrite("taches-memos.apk", 0, apk.length()).use { sortie ->
                    entree.copyTo(sortie)
                    session.fsync(sortie)
                }
            }
            val retour = Intent(context, ResultatInstallation::class.java)
                .setAction(ACTION_RESULTAT)
            val drapeaux = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }
            val rappel = PendingIntent.getBroadcast(context, id, retour, drapeaux)
            session.commit(rappel.intentSender)
        }
    }
}

/** Reçoit l'état de l'installation ; affiche la confirmation d'Android. */
class ResultatInstallation : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val etat = intent.getIntExtra(
            PackageInstaller.EXTRA_STATUS,
            PackageInstaller.STATUS_FAILURE,
        )
        if (etat == PackageInstaller.STATUS_PENDING_USER_ACTION) {
            val confirmation = if (Build.VERSION.SDK_INT >= 33) {
                intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
            } else {
                @Suppress("DEPRECATION")
                intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)
            }
            confirmation?.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            if (confirmation != null) context.startActivity(confirmation)
        }
    }
}
