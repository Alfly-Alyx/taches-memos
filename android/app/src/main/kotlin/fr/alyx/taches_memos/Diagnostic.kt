package fr.alyx.taches_memos

import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.BatteryManager
import android.os.Build
import android.os.PowerManager

/**
 * État de l'appareil pour le journal d'utilisation de l'appli : batterie,
 * température, courant, état thermique, écran. Lecture seule, sans
 * autorisation particulière.
 */
object Diagnostic {
    fun etat(contexte: Context): Map<String, Any?> {
        val m = HashMap<String, Any?>()
        val filtre = IntentFilter(Intent.ACTION_BATTERY_CHANGED)
        val batterie: Intent? =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                contexte.registerReceiver(null, filtre, Context.RECEIVER_NOT_EXPORTED)
            } else {
                contexte.registerReceiver(null, filtre)
            }
        if (batterie != null) {
            val niveau = batterie.getIntExtra(BatteryManager.EXTRA_LEVEL, -1)
            val echelle = batterie.getIntExtra(BatteryManager.EXTRA_SCALE, -1)
            if (niveau >= 0 && echelle > 0) m["batterie"] = niveau * 100 / echelle
            val temperature = batterie.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, Int.MIN_VALUE)
            if (temperature != Int.MIN_VALUE) m["temp_batterie"] = temperature / 10.0
            val tension = batterie.getIntExtra(BatteryManager.EXTRA_VOLTAGE, -1)
            if (tension > 0) m["tension_mv"] = tension
            m["branche"] = batterie.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) != 0
        }
        val gestion = contexte.getSystemService(Context.BATTERY_SERVICE) as BatteryManager?
        if (gestion != null) {
            // Courant instantané (µA ; négatif en décharge sur les Pixel).
            val courant = gestion.getIntProperty(BatteryManager.BATTERY_PROPERTY_CURRENT_NOW)
            if (courant != Int.MIN_VALUE && courant != 0) m["courant_ma"] = courant / 1000
            // Charge restante (µAh).
            val charge = gestion.getIntProperty(BatteryManager.BATTERY_PROPERTY_CHARGE_COUNTER)
            if (charge != Int.MIN_VALUE && charge > 0) m["charge_mah"] = charge / 1000
        }
        val energie = contexte.getSystemService(Context.POWER_SERVICE) as PowerManager?
        if (energie != null) {
            m["ecran"] = energie.isInteractive
            m["economie"] = energie.isPowerSaveMode
            m["veille"] = energie.isDeviceIdleMode
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                // 0 aucun, 1 léger, 2 modéré, 3 sévère, 4 critique, 5 urgence, 6 arrêt.
                m["thermique"] = energie.currentThermalStatus
            }
        }
        return m
    }
}
