package io.github.hkrb7p794w.aironludi

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.view.View
import android.widget.RemoteViews
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject

/**
 * Laufende Gym-Einheit als dauerhafte Mitteilung – Gegenstück zur Live-Aktivität unter iOS (Kanal
 * `aironludi/activities`). Den Inhalt rechnet Dart (`WorkoutLiveState`); die Knöpfe gehen als `workoutAction` an Dart
 * zurück. Läuft die App gerade nicht, merkt sich der Empfänger den Knopf, und Dart holt ihn beim Öffnen ab.
 */
object WorkoutNotification {
    private const val CHANNEL_ID = "workout"
    const val NOTIFICATION_ID = 4711
    private const val PREFERENCES = "aironludi.activities"
    private const val PENDING_KEY = "pendingWorkoutActions"
    const val ACTION = "io.github.hkrb7p794w.aironludi.WORKOUT_ACTION"

    /** Kanal zur laufenden Flutter-Engine; `null`, solange keine läuft. */
    var channel: MethodChannel? = null

    fun handle(context: Context, method: String, arguments: Map<*, *>?): Any? = when (method) {
        "updateWorkout" -> {
            NativeText.refresh(context)
            update(context, arguments?.get("state") as? Map<*, *>)
            null
        }
        "updateMeals" -> {
            MealsNotification.update(context, arguments?.get("state") as? Map<*, *>)
            null
        }
        "updateRide" -> {
            RideNotification.update(
                context,
                arguments?.get("state") as? Map<*, *>,
                arguments?.get("title") as? String,
                running = arguments?.get("running") as? Boolean ?: false,
            )
            null
        }
        "takePendingActions" -> takePending(context)
        else -> throw IllegalArgumentException(method)
    }

    private fun manager(context: Context) = context.getSystemService(NotificationManager::class.java)

    private fun update(context: Context, state: Map<*, *>?) {
        val manager = manager(context)
        if (state == null) {
            // Erst den Dienst beenden (seine Mitteilung lässt sich nicht mit `cancel` entfernen), dann aufräumen.
            WorkoutPulseService.stop(context, removeNotification = true)
            manager.cancel(NOTIFICATION_ID)
            return
        }
        // Vorrang der Einheit: „Mahlzeiten heute“ tritt zurück (Dart startet sie nach der Einheit neu).
        MealsNotification.cancel(context)
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL_ID, tr("Laufende Einheit"), NotificationManager.IMPORTANCE_LOW).apply {
                description = tr("Pause und nächster Satz während einer Gym-Einheit")
                setShowBadge(false)
            },
        )
        val exercise = state["exercise"] as? String ?: ""
        val detail = state["detail"] as? String ?: ""
        val allDone = state["allDone"] as? Boolean ?: false
        val weight = state["weight"] as? String
        val reps = state["reps"] as? String
        val next = state["next"] as? String
        val restEndsAt = (state["restEndsAt"] as? Number)?.toDouble()?.let { (it * 1000).toLong() }
        val setStartedAt = (state["setStartedAt"] as? Number)?.toDouble()?.let { (it * 1000).toLong() }
        val setNumber = state["setNumber"] as? Int
        val setCount = state["setCount"] as? Int
        // Puls vom Pulssender (Verbesserung 21), von Dart gedrosselt: „♥ 128 · Zone 3“ vor dem Text.
        val heartRate = state["heartRate"] as? Int
        val heartRateZone = state["heartRateZone"] as? Int
        val pulse = heartRate?.let { bpm ->
            listOfNotNull("♥ $bpm", heartRateZone?.let { if (it == 0) tr("unter Zone 1") else tr("Zone {0}", it) })
                .joinToString(" · ")
        }
        // Ansicht aus den Einstellungen: nur Pause, nur Übung und Satz oder beides (Standard).
        val layout = state["layout"] as? String ?: "combined"
        val showsTimer = layout != "exercise"
        val showsExercise = layout != "timer"
        val resting = showsTimer && restEndsAt != null && restEndsAt > System.currentTimeMillis()
        val values = listOfNotNull(weight, reps).joinToString(" × ")
        val body = if (showsExercise) {
            listOf(detail, values).filter { it.isNotEmpty() }.joinToString(" · ")
        } else if (resting) {
            tr("Gleich: {0}", exercise)
        } else {
            detail
        }
        val text = listOfNotNull(pulse, body.ifEmpty { null }).joinToString(" · ")

        val open = PendingIntent.getActivity(
            context,
            0,
            Intent(Intent.ACTION_VIEW, Uri.parse("coach://open/gym"), context, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = Notification.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(if (resting) (if (showsExercise) tr("Pause · {0}", exercise) else tr("Pause")) else exercise)
            .setContentText(text)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(resting || (showsTimer && !allDone && setStartedAt != null))
            .setCategory(Notification.CATEGORY_WORKOUT)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setContentIntent(open)
        if (next != null && showsExercise) builder.setSubText(next)
        if (resting) {
            builder.setWhen(restEndsAt!!).setUsesChronometer(true).setChronometerCountDown(true)
        } else if (showsTimer && !allDone && setStartedAt != null && setStartedAt <= System.currentTimeMillis()) {
            // Satz läuft: Uhr zählt seit Beginn des Satzes hoch (wie der Ring der Live-Aktivität unter iOS).
            builder.setWhen(setStartedAt).setUsesChronometer(true).setChronometerCountDown(false)
        }
        // „Satz 3/5“ klein in der Kopfzeile.
        if (setNumber != null && setCount != null && !allDone && (next == null || !showsExercise)) {
            builder.setSubText(tr("Satz {0}/{1}", setNumber, setCount))
        }
        // Knöpfe unten: Satz erledigt, Pause überspringen. Gewicht ± und Wiederholungen ± stehen ausgeklappt darüber
        // (wie die Live-Aktivität unter iOS); Android zeigt höchstens drei Knöpfe unten.
        if (!allDone) builder.addAction(action(context, "completeSet", 0, tr("Satz erledigt")))
        if (resting) builder.addAction(action(context, "skipRest", 0, tr("Pause überspringen")))
        if (!allDone && showsExercise && (weight != null || reps != null)) {
            val big = RemoteViews(context.packageName, R.layout.notification_workout)
            big.setTextViewText(R.id.workout_title, if (resting) tr("Pause · {0}", exercise) else exercise)
            big.setTextViewText(
                R.id.workout_detail,
                listOfNotNull(pulse, detail.ifEmpty { null }, next).joinToString(" · "),
            )
            stepper(context, big, weight, state["weightStep"] as? String,
                if (weight.orEmpty().split(" ").contains("lb")) "lb" else "kg", "weight",
                R.id.workout_weight_row, R.id.workout_weight, R.id.workout_weight_minus, R.id.workout_weight_plus)
            val repsStep = state["repsStep"] as? String ?: "1"
            stepper(context, big, reps, repsStep, if (repsStep.endsWith("s")) "" else tr("Wdh."), "reps",
                R.id.workout_reps_row, R.id.workout_reps, R.id.workout_reps_minus, R.id.workout_reps_plus)
            builder.setStyle(Notification.DecoratedCustomViewStyle()).setCustomBigContentView(big)
        }
        val notification = builder.build()
        manager.notify(NOTIFICATION_ID, notification)
        // Pulssender in Gebrauch: Vordergrunddienst hält die Verbindung bei gesperrtem Bildschirm (Verbesserung 21).
        if (state["tracksHeartRate"] as? Boolean == true) {
            WorkoutPulseService.start(context, notification)
        } else {
            WorkoutPulseService.stop(context, removeNotification = false)
        }
    }

    /** Zeile „− Schritt · Wert · + Schritt“; ohne Wert ausgeblendet. */
    private fun stepper(
        context: Context,
        views: RemoteViews,
        value: String?,
        step: String?,
        unit: String,
        name: String,
        row: Int,
        label: Int,
        minus: Int,
        plus: Int,
    ) {
        if (value == null) {
            views.setViewVisibility(row, View.GONE)
            return
        }
        val amount = listOf(step ?: "", unit).filter { it.isNotEmpty() }.joinToString(" ")
        views.setViewVisibility(row, View.VISIBLE)
        views.setTextViewText(label, value)
        views.setTextViewText(minus, "− $amount")
        views.setTextViewText(plus, "+ $amount")
        views.setOnClickPendingIntent(minus, pending(context, name, -1))
        views.setOnClickPendingIntent(plus, pending(context, name, 1))
    }

    /** Knopf der Mitteilung; geht als `workoutAction` an Dart (auch für die Fahrt in `RideNotification`). */
    internal fun action(context: Context, name: String, steps: Int, title: String): Notification.Action =
        Notification.Action.Builder(null, title, pending(context, name, steps)).build()

    private fun pending(context: Context, name: String, steps: Int): PendingIntent {
        val intent = Intent(context, WorkoutActionReceiver::class.java)
            .setAction(ACTION)
            .putExtra("action", name)
            .putExtra("steps", steps)
        return PendingIntent.getBroadcast(
            context,
            (name + steps).hashCode(),
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    /** Knopf an Dart; ohne laufende Engine für später merken. */
    fun deliver(context: Context, name: String, steps: Int) {
        val arguments = mapOf("action" to name, "steps" to steps)
        val current = channel
        if (current != null) {
            Handler(Looper.getMainLooper()).post { current.invokeMethod("workoutAction", arguments) }
            return
        }
        val preferences = context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE)
        val pending = JSONArray(preferences.getString(PENDING_KEY, "[]"))
        pending.put(JSONObject(arguments))
        preferences.edit().putString(PENDING_KEY, pending.toString()).apply()
    }

    private fun takePending(context: Context): List<Map<String, Any>> {
        val preferences = context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE)
        val pending = JSONArray(preferences.getString(PENDING_KEY, "[]"))
        preferences.edit().remove(PENDING_KEY).apply()
        return (0 until pending.length()).map { index ->
            val item = pending.getJSONObject(index)
            mapOf("action" to item.optString("action"), "steps" to item.optInt("steps"))
        }
    }
}

/** Knöpfe der laufenden Mitteilung. */
class WorkoutActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != WorkoutNotification.ACTION) return
        val name = intent.getStringExtra("action") ?: return
        WorkoutNotification.deliver(context, name, intent.getIntExtra("steps", 0))
    }
}
