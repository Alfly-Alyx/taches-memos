package fr.alyx.taches_memos

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Locale

/**
 * Rappels d'échéance.
 *
 * Flutter calcule la liste des prochains rappels (reminder_scheduler.dart)
 * et la confie ici ; elle est gardée sur l'appareil. Une seule alarme est
 * posée à la fois, pour le rappel suivant : rien ne tourne entre deux
 * rappels, et l'appli peut être fermée.
 */
object Rappels {
    const val EXTRA_TACHE = "tache"
    private const val PREFS = "rappels"
    private const val CANAL = "rappels"
    private const val ETIQUETTE = "rappel"

    /** Remplace la liste ; retire les notifications des autres tâches. */
    @Synchronized
    fun programmer(context: Context, liste: String, actives: List<String>, canal: String) {
        // Appli ouverte juste avant l'alarme (ou avant la fin du démarrage du
        // téléphone) : le rappel déjà dû ne doit pas être perdu.
        val maintenant = System.currentTimeMillis()
        val dus = lire(context).filter {
            heure(it) <= maintenant && it.getString("id") in actives
        }
        prefs(context).edit().putString("liste", liste).putString("canal", canal).apply()
        for (r in dus.associateBy { it.getString("id") }.values) afficher(context, r)
        val gestionnaire = notifications(context)
        for (n in gestionnaire.activeNotifications) {
            val id = n.tag?.removePrefix("$ETIQUETTE:") ?: continue
            if (n.tag.startsWith("$ETIQUETTE:") && id !in actives) {
                gestionnaire.cancel(n.tag, n.id)
            }
        }
        armer(context, lire(context))
    }

    /** Affiche les rappels arrivés à l'heure, puis prépare le suivant. */
    @Synchronized
    fun declencher(context: Context) {
        val maintenant = System.currentTimeMillis()
        val (passes, suivants) = lire(context).partition { heure(it) <= maintenant }
        if (passes.isNotEmpty()) {
            prefs(context).edit().putString("liste", JSONArray(suivants).toString()).apply()
            // Téléphone éteint pendant plusieurs rappels d'une même tâche :
            // seul le dernier est affiché.
            for (r in passes.associateBy { it.getString("id") }.values) afficher(context, r)
        }
        armer(context, suivants)
    }

    fun autorises(context: Context): Boolean {
        val gestionnaire = notifications(context)
        if (!gestionnaire.areNotificationsEnabled()) return false
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return true
        val canal = gestionnaire.getNotificationChannel(CANAL) ?: return true
        return canal.importance != NotificationManager.IMPORTANCE_NONE
    }

    /** Rappels à la minute près ; sinon Android peut les retarder. */
    fun exacts(context: Context): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
            (context.getSystemService(Context.ALARM_SERVICE) as AlarmManager)
                .canScheduleExactAlarms()

    private fun prefs(context: Context) =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    private fun notifications(context: Context) =
        context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    /** Rappels enregistrés, dans l'ordre. */
    private fun lire(context: Context): List<JSONObject> = try {
        val a = JSONArray(prefs(context).getString("liste", "[]"))
        List(a.length()) { a.getJSONObject(it) }
    } catch (e: Exception) {
        Log.w("Rappels", "liste illisible : $e")
        emptyList()
    }

    /** Heure d'horloge → instant, dans le fuseau actuel du téléphone. */
    private fun heure(r: JSONObject): Long =
        SimpleDateFormat("yyyy-MM-dd'T'HH:mm", Locale.US).parse(r.getString("quand"))!!.time

    private fun armer(context: Context, rappels: List<JSONObject>) {
        val alarmes = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val action = PendingIntent.getBroadcast(
            context,
            0,
            Intent(context, RecepteurRappels::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        if (rappels.isEmpty()) {
            alarmes.cancel(action)
            return
        }
        val quand = heure(rappels.first())
        val exacte = exacts(context)
        if (exacte) {
            alarmes.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, quand, action)
        } else {
            alarmes.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, quand, action)
        }
        Log.i("Rappels", "${rappels.size} prévus, prochain ${rappels.first().getString("quand")} exact=$exacte")
    }

    private fun afficher(context: Context, r: JSONObject) {
        val gestionnaire = notifications(context)
        val id = r.getString("id")
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            gestionnaire.createNotificationChannel(
                NotificationChannel(
                    CANAL,
                    prefs(context).getString("canal", null) ?: "Rappels",
                    NotificationManager.IMPORTANCE_HIGH,
                ),
            )
        }
        val ouvrir = PendingIntent.getActivity(
            context,
            0,
            Intent(context, MainActivity::class.java)
                // Une adresse par tâche : sinon Android confond les intentions.
                .setData(Uri.parse("taches-memos:tache/$id"))
                .putExtra(EXTRA_TACHE, id)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val constructeur = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, CANAL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
                .setPriority(Notification.PRIORITY_HIGH)
                .setDefaults(Notification.DEFAULT_ALL)
        }
        gestionnaire.notify(
            "$ETIQUETTE:$id",
            0,
            constructeur
                .setSmallIcon(R.drawable.ic_rappel)
                .setContentTitle(r.getString("titre"))
                .setContentText(r.getString("texte"))
                .setCategory(Notification.CATEGORY_REMINDER)
                .setContentIntent(ouvrir)
                .setAutoCancel(true)
                .build(),
        )
    }
}

/**
 * Alarme d'un rappel, redémarrage, mise à jour, changement d'heure ;
 * version Google Play : autorisation des alarmes exactes accordée.
 */
class RecepteurRappels : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        try {
            Rappels.declencher(context.applicationContext)
        } catch (e: Exception) {
            Log.e("Rappels", "échec : $e")
        }
    }
}
