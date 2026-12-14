package io.github.hkrb7p794w.aironludi

import android.Manifest
import android.app.Notification
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.util.Log

/**
 * Vordergrunddienst während einer Gym-Einheit mit Pulssender (Verbesserung 21) und während einer Fahrt in AIronQuads
 * (Trainer): Ohne ihn friert Android die App bei gesperrtem Bildschirm ein, die Bluetooth-Verbindung bricht ab, und
 * Puls, Aufzeichnung und „Pause nach Puls“ bzw. die Fahrt stehen still. Der Dienst zeigt die Mitteilung der
 * laufenden Einheit bzw. Fahrt (gleiche Nummer) und tut sonst nichts; die Verbindung selbst hält Dart über
 * universal_ble.
 *
 * Gestartet wird mit `startService` (nicht `startForegroundService`), nur solange die App im Vordergrund ist: Schlägt
 * `startForeground` fehl (fehlende Erlaubnis), beendet sich der Dienst ohne Absturz.
 */
class WorkoutPulseService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val notification = latest
        if (notification == null) {
            stopSelf()
            return START_NOT_STICKY
        }
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    latestId,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE,
                )
            } else {
                startForeground(latestId, notification)
            }
            running = true
        } catch (error: Exception) {
            Log.w(TAG, "Vordergrunddienst für den Puls nicht möglich", error)
            running = false
            stopSelf()
        }
        // Wird die App beendet, endet auch die Einheit auf dem Telefon nicht von allein: nicht neu starten.
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        // Mitteilung bleibt, solange die Einheit läuft (nur der Pulssender ist weg); endet die Einheit, verschwindet sie.
        stopForeground(if (removeOnStop) STOP_FOREGROUND_REMOVE else STOP_FOREGROUND_DETACH)
        running = false
        super.onDestroy()
    }

    override fun onTimeout(startId: Int, fgsType: Int) {
        // Android 15+: Zeitlimit für Vordergrunddienste (für `connectedDevice` keins, zur Sicherheit trotzdem beenden).
        stopSelf()
    }

    companion object {
        private const val TAG = "WorkoutPulseService"

        /** Zuletzt gebaute Mitteilung der Einheit; der Dienst zeigt sie beim Start. */
        @Volatile private var latest: Notification? = null

        /** Nummer der Mitteilung: die der Einheit bzw. die der Fahrt (`RideNotification`). */
        @Volatile private var latestId: Int = WorkoutNotification.NOTIFICATION_ID
        @Volatile private var running = false
        @Volatile private var removeOnStop = false

        fun start(context: Context, notification: Notification, id: Int = WorkoutNotification.NOTIFICATION_ID) {
            latest = notification
            latestId = id
            removeOnStop = false
            if (running) return
            // Android 14+: `connectedDevice` setzt die Bluetooth-Erlaubnis voraus (gegeben, sobald ein Sender gekoppelt
            // ist); ohne sie gar nicht erst starten.
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                context.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) != PackageManager.PERMISSION_GRANTED
            ) {
                return
            }
            try {
                context.startService(Intent(context, WorkoutPulseService::class.java))
                running = true
            } catch (error: Exception) {
                // App im Hintergrund (Android 8+ verbietet dann den Start): beim nächsten Stand im Vordergrund erneut.
                Log.w(TAG, "Dienst nicht gestartet", error)
            }
        }

        fun stop(context: Context, removeNotification: Boolean) {
            removeOnStop = removeNotification
            if (!running) return
            running = false
            context.stopService(Intent(context, WorkoutPulseService::class.java))
        }
    }
}
