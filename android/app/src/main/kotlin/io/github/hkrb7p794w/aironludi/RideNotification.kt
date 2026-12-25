package io.github.hkrb7p794w.aironludi

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context

/**
 * Laufende Fahrt in AIronQuads als dauerhafte Mitteilung – Gegenstück zur Live-Aktivität unter iOS (Kanal
 * `aironludi/activities`, Methode `updateRide`). Den Inhalt rechnet Dart (`RideLiveState`); die Knöpfe (Pause bzw.
 * weiter, Verpflegung abhaken) gehen wie die der Gym-Einheit als `workoutAction` an Dart. Der Vordergrunddienst hält
 * die Verbindung zum Trainer, solange der Bildschirm gesperrt ist – auch wenn die Anzeige unter Ich › Sperrbildschirm
 * aus ist (`running`): dann mit einer schlichten Mitteilung ohne Werte, denn ohne Dienst friert Android die App ein.
 */
object RideNotification {
    private const val CHANNEL_ID = "ride"
    const val NOTIFICATION_ID = 4714

    fun update(context: Context, state: Map<*, *>?, title: String?, running: Boolean = false) {
        NativeText.refresh(context)
        val manager = context.getSystemService(NotificationManager::class.java)
        if (state == null && running) {
            show(context, manager, plain(context, manager, title))
            return
        }
        if (state == null) {
            // Erst den Dienst beenden (seine Mitteilung lässt sich nicht mit `cancel` entfernen), dann aufräumen.
            WorkoutPulseService.stop(context, removeNotification = true)
            manager.cancel(NOTIFICATION_ID)
            return
        }
        // Vorrang der Fahrt: „Mahlzeiten heute“ tritt zurück (Dart zeigt sie nach der Fahrt wieder).
        MealsNotification.cancel(context)
        val headline = state["headline"] as? String ?: ""
        val detail = state["detail"] as? String ?: ""
        val next = state["next"] as? String
        val watts = state["watts"] as? Int
        val target = state["target"] as? Int
        val cadence = state["cadence"] as? Int
        val heartRate = state["heartRate"] as? Int
        val paused = state["paused"] as? Boolean ?: false
        val fuel = state["fuel"] as? String
        val startedAt = millis(state["startedAt"])
        val segmentEndsAt = millis(state["segmentEndsAt"])
        val progress = (state["progress"] as? Number)?.toDouble()
        val now = System.currentTimeMillis()
        // Aufzeichnung unterwegs: „Jetzt 5:32 · Schnitt 5:40“ (das erste Wort der Beschriftung genügt hier).
        val metrics = (state["metrics"] as? List<*>).orEmpty().mapNotNull { item ->
            val metric = item as? Map<*, *> ?: return@mapNotNull null
            "${(metric["caption"] as? String).orEmpty().substringBefore(' ')} ${metric["value"]}".trim()
        }
        // „212 / 220 W · 90 U/min · ♥ 142“.
        val values = (metrics + listOfNotNull(
            watts?.let { current -> if (target != null) "$current / $target W" else "$current W" },
            cadence?.let { tr("{0} U/min", it) },
            heartRate?.let { "♥ $it" },
        )).joinToString(" · ")
        val text = listOf(values, detail).filter { it.isNotEmpty() }.joinToString(" · ")

        val builder = frame(context, manager, title)
            .setContentTitle(if (paused) "Pause · $headline" else headline)
            .setContentText(text)
        // Uhr: Restzeit des Abschnitts (herunter), sonst Fahrzeit (hoch); in der Pause keine.
        if (!paused && segmentEndsAt != null && segmentEndsAt > now) {
            builder.setShowWhen(true).setWhen(segmentEndsAt).setUsesChronometer(true).setChronometerCountDown(true)
        } else if (!paused && startedAt != null) {
            builder.setShowWhen(true).setWhen(startedAt).setUsesChronometer(true).setChronometerCountDown(false)
        } else {
            builder.setShowWhen(false)
        }
        if (progress != null) builder.setProgress(1000, (progress.coerceIn(0.0, 1.0) * 1000).toInt(), false)
        if (next != null) {
            val expanded = listOf(text, next).filter { it.isNotEmpty() }.joinToString("\n")
            builder.setStyle(Notification.BigTextStyle().bigText(expanded))
        }
        if (fuel != null) builder.addAction(WorkoutNotification.action(context, "rideFuel", 0, tr("Verpflegung abhaken")))
        builder.addAction(WorkoutNotification.action(context, "ridePause", 0, if (paused) tr("Weiter") else "Pause"))
        show(context, manager, builder.build())
    }

    /** Ohne Anzeige: nur, dass die Fahrt läuft (die Mitteilung verlangt Android für den Vordergrunddienst). */
    private fun plain(context: Context, manager: NotificationManager, title: String?): Notification =
        frame(context, manager, null)
            .setContentTitle(if (title.isNullOrEmpty()) tr("Fahrt") else title)
            .setContentText(tr("Fahrt läuft in AIronQuads"))
            .setShowWhen(false)
            .build()

    private fun show(context: Context, manager: NotificationManager, notification: Notification) {
        manager.notify(NOTIFICATION_ID, notification)
        WorkoutPulseService.start(context, notification, NOTIFICATION_ID)
    }

    /** Gemeinsamer Rahmen: Kanal, dauerhaft, leise, Tippen öffnet die App. */
    private fun frame(context: Context, manager: NotificationManager, title: String?): Notification.Builder {
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL_ID, tr("Laufende Fahrt"), NotificationManager.IMPORTANCE_LOW).apply {
                description = tr("Werte und Zeit während einer Fahrt in AIronQuads oder einer Aufzeichnung unterwegs")
                setShowBadge(false)
            },
        )
        val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
        val builder = Notification.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setCategory(Notification.CATEGORY_WORKOUT)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
        if (!title.isNullOrEmpty()) builder.setSubText(title)
        if (launch != null) {
            builder.setContentIntent(
                PendingIntent.getActivity(
                    context,
                    NOTIFICATION_ID,
                    launch,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                ),
            )
        }
        return builder
    }

    /** Sekunden seit 1970 aus Dart → Millisekunden. */
    private fun millis(value: Any?): Long? = (value as? Number)?.toDouble()?.let { (it * 1000).toLong() }
}
