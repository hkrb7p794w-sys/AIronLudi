package io.github.hkrb7p794w.aironludi

import android.app.Activity
import android.app.AlertDialog
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Typeface
import android.net.Uri
import android.os.Bundle
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.time.LocalDate
import java.util.Locale
import java.util.UUID
import kotlin.math.abs
import kotlin.math.roundToInt

object WidgetEdition {
    const val IS_STORE = false

    val defaultTile = if (IS_STORE) "steps" else "bodyBattery"
    val defaultMetric = if (IS_STORE) "restingHeartRate" else "bodyBattery"
    private val hidden = if (IS_STORE) setOf("bodyBattery", "stress") else emptySet()
    private val bars = if (IS_STORE) setOf("sleep", "recovery", "strain") else emptySet()

    fun offers(key: String) = key !in hidden

    fun showsBar(key: String) = key in bars

    fun label(title: String) = if (IS_STORE) title else title.uppercase(Locale.GERMANY)

    fun slotLabel(index: Int) = "${if (IS_STORE) tr("Wert") else "Ring"} ${index + 1}"
}

/**
 * Homescreen-Widgets unter Android (Gegenstück zu `HomeWidgets.swift`): Heute, Erholung & Belastung, Ernährung
 * mit Wasser-Knopf, Mahlzeiten mit „+“ je Mahlzeit, Health und Gym. Sie lesen nur den Stand, den die App schreibt
 * (`widget-snapshot.json` im Datenordner, Format wie unter iOS), und merken Wasser in `widget-actions.json` vor – die
 * App übernimmt es beim nächsten Öffnen.
 */
object WidgetData {
    const val SNAPSHOT = "widget-snapshot.json"
    const val QUEUE = "widget-actions.json"

    /** Sekunden zwischen 1970 und 2001 (Referenzdatum von `JSONEncoder` unter iOS). */
    private const val REFERENCE_OFFSET = 978_307_200.0

    private val lock = Any()

    fun snapshot(context: Context): JSONObject? = read(File(context.filesDir, SNAPSHOT))

    private fun read(file: File): JSONObject? = try {
        if (file.exists()) JSONObject(file.readText()) else null
    } catch (error: Exception) {
        null
    }

    private fun write(file: File, json: JSONObject) {
        val temp = File(file.parentFile, file.name + ".tmp")
        temp.writeText(json.toString())
        temp.renameTo(file)
    }

    fun day(json: JSONObject?): LocalDate? = json?.let {
        try {
            LocalDate.of(it.getInt("year"), it.getInt("month"), it.getInt("day"))
        } catch (error: Exception) {
            null
        }
    }

    fun dayJson(day: LocalDate) = JSONObject().put("year", day.year).put("month", day.monthValue).put("day", day.dayOfMonth)

    /** Wasser vormerken (wie `WidgetActionQueue.addWater`). */
    fun addWater(context: Context, milliliters: Double) {
        synchronized(lock) {
            val file = File(context.filesDir, QUEUE)
            val queue = read(file) ?: JSONObject()
            val entries = queue.optJSONArray("entries") ?: JSONArray()
            val now = System.currentTimeMillis() / 1000.0
            entries.put(
                JSONObject()
                    .put("id", UUID.randomUUID().toString().uppercase(Locale.ROOT))
                    .put("day", dayJson(LocalDate.now()))
                    .put("at", now - REFERENCE_OFFSET)
                    .put("waterMilliliters", milliliters),
            )
            write(file, queue.put("entries", entries))
        }
    }

    /** Vorgemerktes Wasser eines Tages, das die App noch nicht übernommen hat. */
    fun pendingWater(context: Context, day: LocalDate): Double {
        val entries = read(File(context.filesDir, QUEUE))?.optJSONArray("entries") ?: return 0.0
        var total = 0.0
        for (index in 0 until entries.length()) {
            val entry = entries.optJSONObject(index) ?: continue
            if (day(entry.optJSONObject("day")) == day) total += entry.optDouble("waterMilliliters", 0.0)
        }
        return total
    }

    fun number(value: Double): String = String.format(NativeText.locale, "%,d", value.roundToInt())

    /** Eine Nachkommastelle mit Komma, ohne „,0“ (wie `GermanFormat.decimal`). */
    fun decimal(value: Double): String {
        val rounded = (value * 10).roundToInt() / 10.0
        return if (rounded == rounded.toInt().toDouble()) rounded.toInt().toString()
        else String.format(NativeText.locale, "%.1f", rounded)
    }

    private const val MILLILITERS_PER_FLUID_OUNCE = 29.5735295625

    fun waterNumber(milliliters: Double, fluidOunces: Boolean): String =
        if (fluidOunces) number(milliliters / MILLILITERS_PER_FLUID_OUNCE) else decimal(milliliters / 1000)

    fun water(milliliters: Double, fluidOunces: Boolean) =
        "${waterNumber(milliliters, fluidOunces)} ${if (fluidOunces) "fl oz" else "l"}"

    fun showsFluidOunces(snapshot: JSONObject?) = snapshot?.optBoolean("waterInFluidOunces", false) ?: false

    private val weekdays get() = listOf(tr("Mo"), tr("Di"), tr("Mi"), tr("Do"), tr("Fr"), tr("Sa"), tr("So"))

    fun weekday(day: LocalDate) = weekdays[day.dayOfWeek.value - 1]

    /** „Sa, 11.09.2027“ (wie `RaceText.date` unter iOS). */
    fun date(day: LocalDate): String = when {
        !NativeText.isEnglish ->
            String.format(Locale.ROOT, "%s, %02d.%02d.%d", weekday(day), day.dayOfMonth, day.monthValue, day.year)
        isAmerican -> "${weekday(day)}, ${dayAndMonth(day)}, ${day.year}"
        else -> "${weekday(day)}, ${dayAndMonth(day)} ${day.year}"
    }

    fun dayAndMonth(day: LocalDate): String {
        if (!NativeText.isEnglish) return String.format(Locale.ROOT, "%02d.%02d.", day.dayOfMonth, day.monthValue)
        val month = englishMonths[day.monthValue - 1]
        return if (isAmerican) "$month ${day.dayOfMonth}" else "${day.dayOfMonth} $month"
    }

    private val englishMonths =
        listOf("Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec")

    private val isAmerican get() = Locale.getDefault().country == "US"

    fun days(from: LocalDate, to: LocalDate): Int = (to.toEpochDay() - from.toEpochDay()).toInt()

    /** „heute“, „morgen“, „42 Tage“ (wie `RaceText.countdown` unter iOS). */
    fun countdown(days: Int) = when (days) {
        0 -> tr("heute")
        1 -> tr("morgen")
        else -> tr("{0} Tage", days)
    }

    fun mealLabel(raw: String) = when (raw) {
        "fruehstueck" -> tr("Frühstück")
        "mittagessen" -> tr("Mittagessen")
        "abendessen" -> tr("Abendessen")
        else -> "Snack"
    }

    fun open(context: Context, route: String, code: Int): PendingIntent = PendingIntent.getActivity(
        context,
        code,
        Intent(Intent.ACTION_VIEW, Uri.parse("coach://open/$route"), context, MainActivity::class.java),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )

    /** Alle Widgets neu zeichnen (nach neuem Stand der App oder getipptem Wasser). */
    fun updateAll(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        for (provider in listOf(
            TodayWidget::class.java,
            VitalsWidget::class.java,
            RingsOverviewWidget::class.java,
            SleepRingWidget::class.java,
            RecoveryRingWidget::class.java,
            StrainRingWidget::class.java,
            FitnessAgeWidget::class.java,
            NutritionWidget::class.java,
            MealsWidget::class.java,
            HealthWidget::class.java,
            GymWidget::class.java,
            RaceWidget::class.java,
            WeekPlanWidget::class.java,
        )) {
            val ids = manager.getAppWidgetIds(ComponentName(context, provider))
            if (ids.isEmpty()) continue
            context.sendBroadcast(
                Intent(context, provider)
                    .setAction(AppWidgetManager.ACTION_APPWIDGET_UPDATE)
                    .putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids),
            )
        }
    }
}

/** Stand für die Anzeige heute (wie `WidgetSnapshot.display(on:)`): am neuen Tag der Plan aus `upcoming`. */
class WidgetDisplay(context: Context) {
    init {
        NativeText.refresh(context)
    }

    val snapshot: JSONObject? = WidgetData.snapshot(context)
    val fluidOunces = WidgetData.showsFluidOunces(snapshot)

    /** Dunkles Systemdesign (Farben der Ringe und Kacheln passen sich an). */
    val night = (context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) ==
        Configuration.UI_MODE_NIGHT_YES
    val today: LocalDate = LocalDate.now()
    private val day: LocalDate? = WidgetData.day(snapshot?.optJSONObject("day"))

    /** Stand ist von heute. */
    val isCurrent = day == today

    /** Gesundheitswerte stammen nicht von der letzten Nacht. */
    val healthIsOld = day != null && today.isAfter(day)
    private val pendingWater = WidgetData.pendingWater(context, today)

    /** Tage der Serie (ohne Anzeige `null`): am Folgetag läuft sie weiter, älter ist sie unbekannt. */
    fun streakDays(key: String = "streak"): Int? {
        val streak = snapshot?.optJSONObject(key) ?: return null
        if (day == null || (!isCurrent && day.plusDays(1) != today)) return null
        return streak.optInt("days").takeIf { it > 0 }
    }

    /** Serie („🔥 5“) – am Folgetag läuft sie weiter, älter ist sie unbekannt. */
    fun streak(key: String): String? {
        val streak = snapshot?.optJSONObject(key) ?: return null
        if (day == null || (!isCurrent && day.plusDays(1) != today)) return null
        val days = streak.optInt("days")
        return if (days > 0) "🔥 $days" else null
    }

    /** Kommende Tage des Stands ab morgen (`WidgetDay`), aufsteigend. */
    val upcoming: List<Pair<LocalDate, JSONObject>> = dated("upcoming").filter { it.first.isAfter(today) }

    /** Plan und Ziele des neuen Tages, falls die App heute noch nicht offen war. */
    private val planned: JSONObject? =
        if (isCurrent) null else dated("upcoming").firstOrNull { it.first == today }?.second

    /** Kommende Wettkämpfe (`WidgetRace`), der nächste zuerst. */
    val races: List<Pair<LocalDate, JSONObject>> = dated("races").filter { !it.first.isBefore(today) }

    private fun dated(key: String): List<Pair<LocalDate, JSONObject>> {
        val items = snapshot?.optJSONArray(key) ?: return emptyList()
        return (0 until items.length()).mapNotNull { index ->
            val item = items.optJSONObject(index) ?: return@mapNotNull null
            WidgetData.day(item.optJSONObject("day"))?.let { it to item }
        }
    }

    private fun monday(date: LocalDate) = date.minusDays((date.dayOfWeek.value - 1).toLong())

    /** Der Stand ist aus dieser Woche (Wochenzählungen gelten weiter). */
    private val sameWeek = day != null && monday(day) == monday(today)

    /** Heute; am neuen Tag die geplanten Einheiten ohne Tagesampel (die letzte Nacht ist noch unbekannt). */
    val todayPart: JSONObject?
        get() {
            val stored = snapshot?.optJSONObject("today")
            if (isCurrent) return stored
            val planned = planned ?: return null
            val sessions = planned.optJSONArray("sessions") ?: JSONArray()
            val titles = (0 until sessions.length()).mapNotNull { sessions.optJSONObject(it)?.optString("title") }
            val result = JSONObject().put("sessions", sessions)
                .put("headline", if (titles.isEmpty()) tr("Heute frei") else tr("Heute: {0}", titles.joinToString(", ")))
            if (sameWeek) {
                stored?.opt("week")?.let { result.put("week", it) }
                stored?.opt("weekFraction")?.let { result.put("weekFraction", it) }
            }
            return result
        }

    /** Erholung und Belastung von heute; am neuen Tag unbekannt. */
    val vitals: JSONObject? get() = if (isCurrent) snapshot?.optJSONObject("vitals") else null

    /** Ernährung von heute; am neuen Tag nichts gegessen, Ziele aus dem Plan. */
    val nutrition: JSONObject?
        get() {
            val nutrition = snapshot?.optJSONObject("nutrition") ?: return null
            val result = if (isCurrent) JSONObject(nutrition.toString()) else JSONObject().put("kcal", 0).put("protein", 0)
                .put("carbs", 0).put("fat", 0).put("waterMilliliters", 0).also { empty ->
                    for (key in listOf("kcalTarget", "proteinTarget", "carbsTarget", "fatTarget", "waterTarget")) {
                        planned?.opt(key)?.let { empty.put(key, it) }
                    }
                }
            result.put("waterMilliliters", result.optDouble("waterMilliliters", 0.0) + pendingWater)
            return result
        }

    val gym: JSONObject?
        get() {
            val gym = snapshot?.optJSONObject("gym") ?: return null
            if (isCurrent) return gym
            val copy = JSONObject(gym.toString()).put("running", false)
            copy.remove("runningTitle")
            if (gym.optBoolean("nextIsForDay", false)) {
                copy.remove("next")
                copy.remove("nextDetail")
                val planned = planned
                if (planned == null) copy.put("next", tr("App öffnen"))
                else {
                    planned.opt("gym")?.let { copy.put("next", it) }
                    planned.opt("gymDetail")?.let { copy.put("nextDetail", it) }
                }
            }
            if (!sameWeek) copy.put("weekDone", 0)
            return copy
        }
}

private fun RemoteViews.show(id: Int, text: String?) {
    if (text.isNullOrEmpty()) {
        setViewVisibility(id, View.GONE)
    } else {
        setViewVisibility(id, View.VISIBLE)
        setTextViewText(id, text)
    }
}

/** Farben wie die Ringe der iPhone-Widgets. */
object WidgetColors {
    val good = Color.rgb(52, 199, 89)
    val caution = Color.rgb(255, 159, 10)
    val alert = Color.rgb(255, 69, 58)
    val info = Color.rgb(10, 132, 255)
    val neutral = Color.rgb(142, 142, 147)

    fun status(raw: String?) = when (raw) {
        "good" -> good
        "attention" -> caution
        "missing" -> neutral
        else -> info
    }
}

/** Ein Ring der Ringreihe: Anteil 0–1 (`null` = kein Wert), Farbe, Titel und Wert darunter. */
data class WidgetRing(
    val fraction: Double?,
    val color: Int,
    val title: String,
    val value: String,
    val route: String? = null,
    val isBar: Boolean = false,
)

/** Zeichnet Ringe als Bild (RemoteViews kennen keine eigenen Zeichnungen). */
object WidgetRings {
    private val slots = intArrayOf(R.id.widget_slot1, R.id.widget_slot2, R.id.widget_slot3, R.id.widget_slot4)
    private val images = intArrayOf(R.id.widget_ring1, R.id.widget_ring2, R.id.widget_ring3, R.id.widget_ring4)
    private val titles =
        intArrayOf(R.id.widget_ring_title1, R.id.widget_ring_title2, R.id.widget_ring_title3, R.id.widget_ring_title4)
    private val values =
        intArrayOf(R.id.widget_ring_value1, R.id.widget_ring_value2, R.id.widget_ring_value3, R.id.widget_ring_value4)

    private val bars = intArrayOf(R.id.widget_bar1, R.id.widget_bar2, R.id.widget_bar3, R.id.widget_bar4)
    private val barValues =
        intArrayOf(R.id.widget_bar_value1, R.id.widget_bar_value2, R.id.widget_bar_value3, R.id.widget_bar_value4)

    private fun showBar(context: Context, views: RemoteViews, index: Int, ring: WidgetRing) {
        views.setTextViewText(barValues[index], ring.value)
        val dark = (context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) ==
            Configuration.UI_MODE_NIGHT_YES
        views.setImageViewBitmap(bars[index], WidgetBars.bar(context, 56, 8, ring.fraction, ring.color, dark))
    }

    fun bitmap(context: Context, fraction: Double?, color: Int): Bitmap {
        val size = (44 * context.resources.displayMetrics.density).toInt().coerceAtLeast(24)
        val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val stroke = size * 0.14f
        val inset = stroke / 2 + 1
        val bounds = RectF(inset, inset, size - inset, size - inset)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = stroke
            strokeCap = Paint.Cap.ROUND
        }
        paint.color = Color.argb(46, Color.red(color), Color.green(color), Color.blue(color))
        canvas.drawArc(bounds, 0f, 360f, false, paint)
        if (fraction != null && fraction > 0) {
            paint.color = color
            canvas.drawArc(bounds, -90f, (360 * fraction.coerceIn(0.0, 1.0)).toFloat(), false, paint)
        }
        return bitmap
    }

    fun show(context: Context, views: RemoteViews, rings: List<WidgetRing>) {
        views.setViewVisibility(R.id.widget_rings, if (rings.isEmpty()) View.GONE else View.VISIBLE)
        for (index in slots.indices) {
            val ring = rings.getOrNull(index)
            if (ring == null) {
                views.setViewVisibility(slots[index], View.GONE)
                continue
            }
            views.setViewVisibility(slots[index], View.VISIBLE)
            views.setImageViewBitmap(images[index], bitmap(context, ring.fraction, ring.color))
            views.setTextViewText(titles[index], ring.title)
            views.setTextViewText(values[index], ring.value)
            for (view in intArrayOf(images[index], values[index])) {
                views.setViewVisibility(view, if (ring.isBar) View.GONE else View.VISIBLE)
            }
            for (view in intArrayOf(bars[index], barValues[index])) {
                views.setViewVisibility(view, if (ring.isBar) View.VISIBLE else View.GONE)
            }
            if (ring.isBar) showBar(context, views, index, ring)
            if (ring.route != null) {
                views.setOnClickPendingIntent(slots[index], WidgetTiles.click(context, ring.route, 200 + index))
            }
        }
    }
}

object WidgetBars {
    private const val DEFAULT_WIDTH = 250
    private const val PADDING = 24
    private const val BALANCE_HEIGHT = 22

    fun contentWidth(context: Context, id: Int): Int {
        val options = AppWidgetManager.getInstance(context).getAppWidgetOptions(id)
        val width = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 0)
        return ((if (width > 0) width else DEFAULT_WIDTH) - PADDING).coerceIn(80, 600)
    }

    fun fitsCorner(context: Context, id: Int, text: String): Boolean {
        val metrics = context.resources.displayMetrics
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        paint.typeface = Typeface.DEFAULT_BOLD
        paint.textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, 12f, metrics)
        return paint.measureText(text) <= contentWidth(context, id) * metrics.density / 2
    }

    fun fitsTitle(context: Context, id: Int) =
        contentWidth(context, id) / context.resources.configuration.fontScale >= 200

    fun bar(context: Context, widthDp: Int, heightDp: Int, fraction: Double?, color: Int, dark: Boolean): Bitmap {
        val density = context.resources.displayMetrics.density
        val bitmap = empty(widthDp * density, heightDp * density)
        val bounds = RectF(0f, 0f, bitmap.width.toFloat(), bitmap.height.toFloat())
        draw(Canvas(bitmap), bounds, fraction, color, dark, growsLeft = false)
        return bitmap
    }

    fun balance(context: Context, widthDp: Int, left: TileValue, right: TileValue, dark: Boolean): Bitmap {
        val density = context.resources.displayMetrics.density
        val bitmap = empty(widthDp * density, BALANCE_HEIGHT * density)
        val canvas = Canvas(bitmap)
        val width = bitmap.width.toFloat()
        val center = width / 2
        val gap = 5 * density
        val top = 3 * density
        val bottom = 14 * density
        draw(canvas, RectF(0f, top, center - gap, bottom), left.fraction, left.color, dark, growsLeft = true)
        draw(canvas, RectF(center + gap, top, width, bottom), right.fraction, right.color, dark, growsLeft = false)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        paint.color = if (dark) Color.WHITE else Color.rgb(28, 28, 30)
        canvas.drawRect(center - density, 0f, center + density, 17 * density, paint)
        paint.color = WidgetColors.neutral
        val base = Path()
        base.moveTo(center, 17 * density)
        base.lineTo(center - 4 * density, BALANCE_HEIGHT * density)
        base.lineTo(center + 4 * density, BALANCE_HEIGHT * density)
        base.close()
        canvas.drawPath(base, paint)
        return bitmap
    }

    private fun empty(width: Float, height: Float): Bitmap =
        Bitmap.createBitmap(width.toInt().coerceAtLeast(1), height.toInt().coerceAtLeast(1), Bitmap.Config.ARGB_8888)

    private fun draw(canvas: Canvas, bounds: RectF, fraction: Double?, color: Int, dark: Boolean, growsLeft: Boolean) {
        val radius = bounds.height() / 2
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        paint.color = RingWidget.track(dark)
        canvas.drawRoundRect(bounds, radius, radius, paint)
        val share = (fraction ?: 0.0).coerceIn(0.0, 1.0).toFloat()
        if (share <= 0f) return
        val length = (bounds.width() * share).coerceAtLeast(bounds.height())
        val filled = if (growsLeft) RectF(bounds.right - length, bounds.top, bounds.right, bounds.bottom)
        else RectF(bounds.left, bounds.top, bounds.left + length, bounds.bottom)
        paint.color = color
        canvas.drawRoundRect(filled, radius, radius, paint)
    }
}

/**
 * Einstellung je Widget (wie die Widget-Optionen unter iOS): gespeichert je Widget-ID; ohne Einstellung gilt der
 * Standard der iOS-Widgets.
 */
object WidgetSettings {
    private const val PREFERENCES = "aironludi.widgets"

    private fun preferences(context: Context) = context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE)

    fun string(context: Context, id: Int, key: String, default: String): String =
        preferences(context).getString("$id.$key", null) ?: default

    fun bool(context: Context, id: Int, key: String, default: Boolean): Boolean =
        preferences(context).getBoolean("$id.$key", default)

    fun put(context: Context, id: Int, key: String, value: Any) {
        val editor = preferences(context).edit()
        when (value) {
            is Boolean -> editor.putBoolean("$id.$key", value)
            else -> editor.putString("$id.$key", value.toString())
        }
        editor.apply()
    }

    fun remove(context: Context, ids: IntArray) {
        val editor = preferences(context).edit()
        val all = preferences(context).all.keys
        for (id in ids) all.filter { it.startsWith("$id.") }.forEach(editor::remove)
        editor.apply()
    }
}

/** Wert einer frei wählbaren Kachel (wie `TileValue` in `HomeWidgets.swift`). */
data class TileValue(
    val fraction: Double?,
    val color: Int,
    val title: String,
    /** Text unter dem Ring („2687 übrig“). */
    val value: String,
    /** Kurzer Wert für Ringe („2687“). */
    val short: String,
    /** Ziel in der App (`coach://open/<route>`). */
    val route: String,
)

/**
 * Frei wählbare Anzeigen der Widgets (wie `WidgetTile` unter iOS, gleiche Schlüssel). Jede Kachel kennt ihr Ziel:
 * Antippen öffnet direkt die passende Seite (Erfassen, Gym, Trainingsplan, Gesundheit …).
 */
object WidgetTiles {
    val options get() = listOf(
        "training" to tr("Training heute"),
        "gym" to tr("Gym (nächste Einheit)"),
        "calories" to tr("Kalorien übrig"),
        "protein" to "Protein",
        "water" to tr("Wasser"),
        "week" to tr("Woche"),
        "bodyBattery" to tr("Body Battery"),
        "recovery" to tr("Erholung"),
        "strain" to tr("Belastung"),
        "sleep" to tr("Schlaf"),
        "hrv" to "HRV",
        "steps" to tr("Schritte"),
        "stress" to "Stress",
        "activeCalories" to tr("Aktivkalorien"),
        "heartRate" to tr("Ø Puls heute"),
        "streak" to tr("Serie"),
        "mealStreak" to tr("Mahlzeiten-Serie"),
        "restingHeartRate" to tr("Ruhepuls"),
        "carbs" to tr("Kohlenhydrate"),
        "fat" to tr("Fett"),
        "race" to tr("Wettkampf (Countdown)"),
        "dayStatus" to tr("Tagesampel (Empfehlung)"),
        "addWater" to tr("Wasser +250 ml (Knopf)"),
        "capture" to tr("Mahlzeit erfassen"),
        "hidden" to tr("Leer (ausblenden)"),
    )

    fun optionsFor(fluidOunces: Boolean) = options.filter { WidgetEdition.offers(it.first) }.map { (key, name) ->
        key to if (fluidOunces && key == ADD_WATER) tr("Wasser +8 fl oz (Knopf)") else name
    }

    fun title(key: String) = when (key) {
        "training" -> "Training"
        "gym" -> "Gym"
        "calories" -> tr("Kalorien")
        // Nicht „Kalorien“: So heißt schon die Kachel der übrigen Kalorien.
        "activeCalories" -> tr("Aktiv")
        "carbs" -> tr("KH")
        "fat" -> tr("Fett")
        "race" -> tr("Wettkampf")
        "protein" -> "Protein"
        "water" -> tr("Wasser")
        "week" -> tr("Woche")
        "bodyBattery" -> "Battery"
        "recovery" -> tr("Erholung")
        "strain" -> tr("Belastung")
        "sleep" -> tr("Schlaf")
        "hrv" -> "HRV"
        "steps" -> tr("Schritte")
        "stress" -> "Stress"
        "heartRate" -> tr("Ø Puls")
        "streak" -> tr("Serie")
        "mealStreak" -> tr("Mahlzeiten")
        "restingHeartRate" -> tr("Ruhepuls")
        "dayStatus" -> tr("Heute")
        "addWater" -> tr("Wasser")
        "capture" -> tr("Erfassen")
        "hidden" -> ""
        else -> key
    }

    fun route(key: String) = when (key) {
        "training" -> "plan"
        "gym" -> "startWorkout"
        "calories" -> "logMeal"
        "protein", "water", "mealStreak", "carbs", "fat" -> "nutrition"
        "race" -> "plan"
        "capture" -> "logMeal"
        "addWater" -> ADD_WATER
        "week" -> "week"
        "bodyBattery" -> "bodyBattery"
        "sleep" -> "sleep"
        "strain", "activeCalories", "streak", "dayStatus" -> "today"
        else -> "health"
    }

    // Schritte sind eine Menge ohne Bewertung: Violett statt Ampelgrün.
    private val steps = Color.rgb(156, 39, 176)
    private val stress = Color.rgb(255, 158, 64)
    private val kcal = Color.rgb(255, 107, 51)
    private val heart = Color.rgb(255, 84, 102)

    private fun number(json: JSONObject?, key: String): Double? =
        json?.optDouble(key, Double.NaN)?.takeUnless { it.isNaN() }

    /** Wert für die Anzeige; ohne Daten „–“ (Ziel bleibt). [dark]: Farben für dunklen Grund. */
    fun value(display: WidgetDisplay, key: String, dark: Boolean = display.night): TileValue {
        val empty = TileValue(null, WidgetColors.neutral, title(key), "–", "–", route(key))
        val vitals = display.vitals
        fun ratio(value: Double, goal: Double?) = if (goal == null || goal <= 0) null else (value / goal).coerceIn(0.0, 1.0)
        return when (key) {
            "training" -> {
                val today = display.todayPart ?: return empty
                val sessions = today.optJSONArray("sessions") ?: JSONArray()
                var done = 0
                var next: String? = null
                for (index in 0 until sessions.length()) {
                    val session = sessions.optJSONObject(index) ?: continue
                    if (session.optBoolean("done")) done++ else if (next == null) next = session.optString("title")
                }
                val total = sessions.length()
                empty.copy(
                    fraction = if (total > 0) done.toDouble() / total else null,
                    color = WidgetColors.good,
                    value = next ?: if (total > 0) tr("erledigt") else tr("frei"),
                    short = if (total > 0) "$done/$total" else tr("frei"),
                )
            }
            "gym" -> {
                val gym = display.gym ?: return empty
                val planned = gym.optInt("weekPlanned", 0)
                val done = gym.optInt("weekDone", 0)
                empty.copy(
                    fraction = if (planned > 0) (done.toDouble() / planned).coerceAtMost(1.0) else null,
                    color = WidgetColors.good,
                    value = if (gym.optBoolean("running")) gym.optString("runningTitle", tr("läuft"))
                    else gym.optString("next").ifEmpty { tr("starten") },
                    short = if (planned > 0) "$done/$planned" else "$done",
                )
            }
            "calories" -> {
                val nutrition = display.nutrition ?: return empty
                val eaten = nutrition.optDouble("kcal", 0.0)
                val target = number(nutrition, "kcalTarget")
                val remaining = target?.let { it - eaten }
                empty.copy(
                    fraction = ratio(eaten, target),
                    color = WidgetColors.info,
                    value = when {
                        remaining == null -> "${WidgetData.number(eaten)} kcal"
                        remaining >= 0 -> tr("{0} übrig", WidgetData.number(remaining))
                        else -> tr("{0} drüber", WidgetData.number(-remaining))
                    },
                    short = WidgetData.number(kotlin.math.abs(remaining ?: eaten)),
                )
            }
            "protein" -> {
                val nutrition = display.nutrition ?: return empty
                val protein = nutrition.optDouble("protein", 0.0)
                empty.copy(
                    fraction = ratio(protein, number(nutrition, "proteinTarget")),
                    color = WidgetColors.good,
                    value = "${protein.roundToInt()} g",
                    short = "${protein.roundToInt()}",
                )
            }
            "carbs", "fat" -> {
                val nutrition = display.nutrition ?: return empty
                val grams = number(nutrition, key) ?: return empty
                empty.copy(
                    fraction = ratio(grams, number(nutrition, "${key}Target")),
                    color = WidgetColors.good,
                    value = "${grams.roundToInt()} g",
                    short = "${grams.roundToInt()}",
                )
            }
            "race" -> {
                val race = display.races.firstOrNull() ?: return empty
                val days = WidgetData.days(display.today, race.first)
                empty.copy(
                    fraction = 1.0,
                    color = WidgetColors.info,
                    value = WidgetData.countdown(days),
                    short = if (days == 0) tr("heute") else "$days",
                )
            }
            "water" -> {
                val nutrition = display.nutrition ?: return empty
                val water = nutrition.optDouble("waterMilliliters", 0.0)
                empty.copy(
                    fraction = ratio(water, number(nutrition, "waterTarget")),
                    color = Color.rgb(50, 173, 230),
                    value = WidgetData.water(water, display.fluidOunces),
                    short = WidgetData.waterNumber(water, display.fluidOunces),
                )
            }
            "week" -> {
                val today = display.todayPart ?: return empty
                val week = today.optString("week").substringBefore("·").trim()
                if (week.isEmpty()) return empty
                empty.copy(
                    fraction = number(today, "weekFraction"),
                    color = WidgetColors.info,
                    value = week,
                    short = week.substringBefore(" "),
                )
            }
            "bodyBattery" -> {
                if (display.healthIsOld) return empty
                val item = CoachWidget.healthItem(display, "bodyBattery") ?: return empty
                val gauge = number(item, "gauge") ?: return empty
                empty.copy(
                    fraction = gauge / 100,
                    color = WidgetColors.status(item.optString("status")),
                    value = "${gauge.roundToInt()}",
                    short = "${gauge.roundToInt()}",
                )
            }
            "recovery", "strain", "sleep" -> {
                val values = vitals ?: return empty
                val text = values.optString(key, "").ifEmpty { null } ?: return empty
                val color = when (key) {
                    "strain" -> RingWidget.strain(dark)
                    "sleep" -> RingWidget.sleep(dark)
                    else -> RingWidget.status(values.optString("recoveryStatus"), dark)
                }
                empty.copy(fraction = number(values, "${key}Fraction"), color = color, value = text, short = text)
            }
            "hrv" -> number(vitals, "hrv")?.let {
                empty.copy(fraction = 1.0, color = WidgetColors.info, value = "${it.roundToInt()} ms", short = "${it.roundToInt()}")
            } ?: empty
            "steps" -> number(vitals, "steps")?.let {
                empty.copy(
                    fraction = (it / STEP_GOAL).coerceAtMost(1.0),
                    color = steps,
                    value = WidgetData.number(it),
                    short = WidgetData.number(it),
                )
            } ?: empty
            "stress" -> number(vitals, "stress")?.let {
                empty.copy(fraction = (it / 100).coerceIn(0.0, 1.0), color = stress, value = "${it.roundToInt()}", short = "${it.roundToInt()}")
            } ?: empty
            "activeCalories" -> number(vitals, "activeKilocalories")?.let {
                empty.copy(fraction = 1.0, color = kcal, value = "${WidgetData.number(it)} kcal", short = WidgetData.number(it))
            } ?: empty
            "heartRate" -> number(vitals, "averageHeartRate")?.let {
                empty.copy(fraction = 1.0, color = heart, value = "${it.roundToInt()} bpm", short = "${it.roundToInt()}")
            } ?: empty
            "mealStreak" -> display.streakDays("mealStreak")?.let {
                empty.copy(
                    fraction = 1.0,
                    color = Color.rgb(255, 107, 51),
                    value = if (it == 1) tr("1 Tag") else tr("{0} Tage", it),
                    short = "$it",
                )
            } ?: empty
            "addWater" -> value(display, "water", dark).copy(
                title = tr("Wasser"),
                value = if (display.fluidOunces) "+8 fl oz" else "+ 250 ml",
                route = ADD_WATER,
            )
            "restingHeartRate" -> {
                if (display.healthIsOld) return empty
                val item = CoachWidget.healthItem(display, "restingHeartRate") ?: return empty
                val text = item.optString("value").ifEmpty { null } ?: return empty
                empty.copy(
                    fraction = 1.0,
                    color = WidgetColors.status(item.optString("status")),
                    value = text,
                    short = text.substringBefore(" "),
                )
            }
            "dayStatus" -> {
                val today = display.todayPart ?: return empty
                val headline = today.optString("headline").ifEmpty { null } ?: return empty
                empty.copy(fraction = 1.0, color = levelColor(today.optString("level")), value = headline, short = headline)
            }
            "capture" -> empty.copy(color = WidgetColors.info, value = tr("Foto, Text"), short = "+")
            "streak" -> display.streakDays()?.let {
                empty.copy(
                    fraction = 1.0,
                    color = Color.rgb(255, 107, 51),
                    value = if (it == 1) tr("1 Tag") else tr("{0} Tage", it),
                    short = "$it",
                )
            } ?: empty
            "hidden" -> empty.copy(title = "", value = "", short = "")
            else -> empty
        }
    }

    /** Schrittziel der Anzeige (wie `WidgetVitals.stepGoal`). */
    const val STEP_GOAL = 10000.0

    /** Farbe der Tagesampel. */
    fun levelColor(level: String?) = when (level) {
        "normal" -> WidgetColors.good
        "locker" -> WidgetColors.caution
        "pause" -> WidgetColors.alert
        else -> WidgetColors.neutral
    }

    const val ADD_WATER = "addWater"

    /** Rechts in der Kopfzeile: Serie mit Flamme, Body Battery mit Batterie, sonst Titel und Wert; „Leer“ → nichts. */
    fun corner(display: WidgetDisplay, key: String): Pair<String, String>? {
        if (key == "hidden") return null
        val tile = value(display, key)
        if (tile.short == "–" || tile.short.isEmpty()) return null
        val text = when (key) {
            "streak", "mealStreak" -> "🔥 ${tile.short}"
            "bodyBattery" -> "${tile.short} % 🔋"
            else -> "${tile.title} ${tile.short}"
        }
        return text to tile.route
    }

    fun click(context: Context, route: String, code: Int): PendingIntent =
        if (route == ADD_WATER) WaterReceiver.pending(context) else WidgetData.open(context, route, code)

    fun ring(display: WidgetDisplay, key: String): WidgetRing {
        val value = value(display, key, display.night)
        return WidgetRing(value.fraction, value.color, value.title, value.value, value.route, WidgetEdition.showsBar(key))
    }
}

/**
 * Darstellung der Homescreen-Widgets (wie `WidgetStyle` unter iOS): Automatisch folgt dem System (hell/dunkel),
 * Liquid Glass wie das Clean Liquid Design der App, Dunkel (nur Ring-Widgets) als feste dunkle Karte.
 */
object WidgetStyles {
    val all get() = listOf("automatic" to tr("Automatisch (hell/dunkel)"), "liquid" to "Liquid Glass", "dark" to tr("Dunkel"))
    val withoutDark get() = all.filter { it.first != "dark" }

    fun background(views: RemoteViews, style: String) {
        val resource = when (style) {
            "liquid" -> R.drawable.widget_background_liquid
            "dark" -> R.drawable.widget_background_rings
            else -> R.drawable.widget_background
        }
        views.setInt(R.id.widget_root, "setBackgroundResource", resource)
    }

    /** „Dunkel“ auf hellem System: Texte der Ring-Widgets hell setzen (sonst gelten die Farben aus values-night). */
    fun forceDarkText(views: RemoteViews) {
        for (id in PRIMARY) views.setTextColor(id, Color.WHITE)
        for (id in SECONDARY) views.setTextColor(id, Color.rgb(174, 174, 178))
        for (id in intArrayOf(R.id.widget_vitals_strain, R.id.widget_vitals_strain_label)) {
            views.setTextColor(id, RingWidget.strain(true))
        }
    }

    private val PRIMARY = intArrayOf(
        R.id.ring_streak, R.id.ring_battery, R.id.widget_headline, R.id.ring_value, R.id.ring_label,
        R.id.ring_value1, R.id.ring_value2, R.id.ring_value3, R.id.ring_label1, R.id.ring_label2, R.id.ring_label3,
        R.id.widget_sleep_label,
    )
    private val SECONDARY = intArrayOf(
        R.id.ring_title, R.id.ring_caption, R.id.widget_vitals_left_label, R.id.widget_vitals_right_label,
        R.id.widget_vitals_hrv, R.id.widget_vitals_kcal,
    )
}

/** Gemeinsamer Ablauf: ohne Stand bittet das Widget ums Öffnen der App. */
abstract class CoachWidget(private val layout: Int, private val route: String) : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        val display = WidgetDisplay(context)
        for (id in ids) {
            val views = RemoteViews(context.packageName, layout)
            views.setOnClickPendingIntent(R.id.widget_root, WidgetData.open(context, route, layout))
            // Darstellung: Automatisch (hell/dunkel wie das System) oder Liquid Glass.
            WidgetStyles.background(views, WidgetSettings.string(context, id, "style", "automatic"))
            if (display.snapshot == null) {
                views.show(R.id.widget_headline, tr("App öffnen, um das Widget zu füllen"))
                for (row in rows) views.show(row, null)
                WidgetRings.show(context, views, emptyList())
            } else {
                fill(context, views, display, id)
            }
            manager.updateAppWidget(id, views)
        }
    }

    override fun onDeleted(context: Context, ids: IntArray) = WidgetSettings.remove(context, ids)

    abstract fun fill(context: Context, views: RemoteViews, display: WidgetDisplay, id: Int)

    companion object {
        val rows = intArrayOf(R.id.widget_row1, R.id.widget_row2, R.id.widget_row3, R.id.widget_row4)

        fun hideRows(views: RemoteViews) {
            for (row in rows) views.show(row, null)
        }

        /** Rechts oben (`widget_badge`): frei gewählte Anzeige mit eigenem Ziel (wie `HeaderCorner` unter iOS). */
        fun headerCorner(context: Context, views: RemoteViews, display: WidgetDisplay, key: String) {
            val corner = WidgetTiles.corner(display, key)
            views.show(R.id.widget_badge, corner?.first)
            if (corner != null) views.setOnClickPendingIntent(R.id.widget_badge, WidgetTiles.click(context, corner.second, 340))
        }

        /** Wert eines Health-Eintrags (`gauge` 0–100) als Anteil. */
        fun gauge(item: JSONObject?): Double? =
            item?.optDouble("gauge", Double.NaN)?.takeUnless { it.isNaN() }?.let { it / 100 }

        fun healthItem(display: WidgetDisplay, metric: String): JSONObject? {
            val health = display.snapshot?.optJSONArray("health") ?: return null
            for (index in 0 until health.length()) {
                val item = health.optJSONObject(index)
                if (item?.optString("metric") == metric) return item
            }
            return null
        }
    }
}

class TodayWidget : CoachWidget(R.layout.widget_today, "today") {
    companion object {
        /** Einstellungsschlüssel und Standard der vier Anzeigen. */
        val TODAY_SLOTS = listOf("slot1" to "training", "slot2" to "calories", "slot3" to WidgetEdition.defaultTile, "slot4" to "week")
    }

    override fun fill(context: Context, views: RemoteViews, display: WidgetDisplay, id: Int) {
        headerCorner(context, views, display, WidgetSettings.string(context, id, "headerRight", "streak"))
        val today = display.todayPart
        if (today == null) {
            views.show(R.id.widget_headline, tr("Neuer Tag – App öffnen"))
            hideRows(views)
            WidgetRings.show(context, views, emptyList())
            return
        }
        // Überschrift: Tagesampel (Standard), eine andere Anzeige oder nichts.
        when (val key = WidgetSettings.string(context, id, "headerLeft", "dayStatus")) {
            "hidden" -> {
                views.show(R.id.widget_badge_level, null)
                views.show(R.id.widget_headline, null)
            }
            "dayStatus" -> {
                views.setTextColor(R.id.widget_badge_level, WidgetTiles.levelColor(today.optString("level")))
                views.show(R.id.widget_badge_level, "●")
                views.show(R.id.widget_headline, today.optString("headline"))
            }
            else -> {
                val tile = WidgetTiles.value(display, key)
                views.setTextColor(R.id.widget_badge_level, tile.color)
                views.show(R.id.widget_badge_level, if (tile.short == "–") null else "●")
                views.show(R.id.widget_headline, "${tile.title} ${tile.value}")
                views.setOnClickPendingIntent(R.id.widget_headline, WidgetTiles.click(context, tile.route, 341))
            }
        }
        hideRows(views)
        // Vier frei wählbare Anzeigen (wie unter iOS); jede öffnet ihre Seite.
        val rings = TODAY_SLOTS.map { (key, fallback) -> WidgetSettings.string(context, id, key, fallback) }
            .filter { it != "hidden" }
            .map { WidgetTiles.ring(display, it) }
        WidgetRings.show(context, views, rings.take(4))
    }
}

/**
 * Ring-Widgets (Gegenstück zu `RingWidgets` in `HomeWidgets.swift`): dunkle Karte, Serie links und Body Battery rechts
 * oben, Werte aus `vitals` im Stand. Ohne Werte von heute bitten sie ums Öffnen der App.
 */
abstract class RingWidget(private val layout: Int, private val route: String) : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        val display = WidgetDisplay(context)
        for (id in ids) {
            val views = RemoteViews(context.packageName, layout)
            views.setOnClickPendingIntent(R.id.widget_root, WidgetData.open(context, rootRoute(context, id), layout))
            // Standard folgt dem System (hell/dunkel); „Dunkel“ ist die feste dunkle Karte.
            val style = WidgetSettings.string(context, id, "style", "automatic")
            WidgetStyles.background(views, style)
            if (style == "dark" && !display.night) WidgetStyles.forceDarkText(views)
            val dark = style == "dark" || display.night
            val vitals = display.vitals
            header(context, views, display, id)
            if (vitals == null) {
                views.show(
                    R.id.widget_headline,
                    if (display.snapshot == null) tr("App öffnen, um das Widget zu füllen")
                    else tr("Die Werte von heute erscheinen nach dem nächsten Abruf"),
                )
                views.setViewVisibility(R.id.ring_main, View.GONE)
                hideOnMissing(views)
            } else {
                views.show(R.id.widget_headline, null)
                views.setViewVisibility(R.id.ring_main, View.VISIBLE)
                fill(context, views, display, vitals, id, dark)
            }
            manager.updateAppWidget(id, views)
        }
    }

    override fun onDeleted(context: Context, ids: IntArray) = WidgetSettings.remove(context, ids)

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle?) {
        super.onAppWidgetOptionsChanged(context, manager, id, options)
        if (WidgetEdition.IS_STORE) onUpdate(context, manager, intArrayOf(id))
    }

    /** [dark]: Farben für dunklen Grund (System dunkel oder Darstellung „Dunkel“). */
    abstract fun fill(
        context: Context,
        views: RemoteViews,
        display: WidgetDisplay,
        vitals: JSONObject,
        id: Int,
        dark: Boolean,
    )

    /** Ziel beim Antippen außerhalb einzelner Anzeigen. */
    open fun rootRoute(context: Context, id: Int): String = route

    open fun hideOnMissing(views: RemoteViews) {}

    companion object {
        /** Farben wie unter iOS: auf hellem Grund kräftiger (Kontrast), auf dunklem leuchtender. */
        fun strain(dark: Boolean) = if (dark) Color.rgb(59, 143, 242) else Color.rgb(0, 107, 217)

        fun sleep(dark: Boolean) = if (dark) Color.rgb(140, 171, 204) else Color.rgb(84, 115, 158)

        fun track(dark: Boolean) = if (dark) Color.argb(36, 255, 255, 255) else Color.argb(30, 0, 0, 0)

        fun status(raw: String?, dark: Boolean) = when (raw) {
            "good" -> if (dark) Color.rgb(92, 219, 74) else Color.rgb(33, 148, 51)
            "moderate" -> if (dark) Color.rgb(255, 204, 51) else Color.rgb(194, 128, 0)
            "critical" -> if (dark) Color.rgb(255, 84, 77) else Color.rgb(209, 46, 41)
            else -> WidgetColors.neutral
        }

        /**
         * Ecken oben links und rechts: frei wählbare Anzeigen (Standard Serie und Body Battery), antippen öffnet ihre
         * Seite. Ohne Wert (oder „Leer“) bleibt die Ecke frei.
         */
        fun header(context: Context, views: RemoteViews, display: WidgetDisplay, id: Int) {
            val corners = listOf(
                Triple(R.id.ring_streak, WidgetSettings.string(context, id, "topLeft", "streak"), 330),
                Triple(R.id.ring_battery, WidgetSettings.string(context, id, "topRight", WidgetEdition.defaultTile), 331),
            )
            for ((view, key, code) in corners) {
                val tile = WidgetTiles.value(display, key)
                val text = when {
                    key == "hidden" || tile.short == "–" -> null
                    key == "streak" -> "🔥 ${tile.short}"
                    WidgetEdition.IS_STORE && key == "steps" -> "👟 ${tile.short}"
                    key == "bodyBattery" -> if (view == R.id.ring_battery) "${tile.short} % 🔋" else "🔋 ${tile.short} %"
                    else -> "${tile.title} ${tile.short}"
                }?.takeIf { !WidgetEdition.IS_STORE || WidgetBars.fitsCorner(context, id, it) }
                views.show(view, text)
                if (text != null) views.setOnClickPendingIntent(view, WidgetTiles.click(context, tile.route, code))
            }
        }

        /** Wert, Anteil und Farbe eines Rings aus `vitals` (`recovery`, `strain`, `sleep`). */
        fun ring(vitals: JSONObject, key: String, dark: Boolean): Triple<String, Double, Int> {
            val text = vitals.optString(key, "–").ifEmpty { "–" }
            val fraction = vitals.optDouble("${key}Fraction", 0.0).let { if (it.isNaN()) 0.0 else it }
            val color = when (key) {
                "strain" -> strain(dark)
                "sleep" -> sleep(dark)
                else -> status(vitals.optString("${key}Status"), dark)
            }
            return Triple(text, fraction, color)
        }

        /** Ringe als Bild: Spur und Bogen je Ring, von außen nach innen. */
        fun rings(
            context: Context,
            sizeDp: Int,
            rings: List<Pair<Double, Int>>,
            dark: Boolean,
            strokeShare: Float = 0.075f,
        ): Bitmap {
            val size = (sizeDp * context.resources.displayMetrics.density).toInt().coerceAtLeast(48)
            val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bitmap)
            val stroke = size * strokeShare
            val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = stroke
                strokeCap = Paint.Cap.ROUND
            }
            for ((index, ring) in rings.withIndex()) {
                val inset = stroke / 2 + 1 + index * stroke * 1.8f
                val bounds = RectF(inset, inset, size - inset, size - inset)
                paint.color = track(dark)
                canvas.drawArc(bounds, 0f, 360f, false, paint)
                if (ring.first > 0) {
                    paint.color = ring.second
                    canvas.drawArc(bounds, -90f, (360 * ring.first.coerceIn(0.0, 1.0)).toFloat(), false, paint)
                }
            }
            return bitmap
        }

        /** Kreis mit grünem Leuchtrand für das Fitnessalter. */
        fun glow(context: Context, sizeDp: Int, color: Int, dark: Boolean): Bitmap {
            val size = (sizeDp * context.resources.displayMetrics.density).toInt().coerceAtLeast(48)
            val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bitmap)
            val radius = size * 0.42f
            val paint = Paint(Paint.ANTI_ALIAS_FLAG)
            paint.style = Paint.Style.STROKE
            for (step in 4 downTo 1) {
                paint.strokeWidth = size * 0.02f * step
                paint.color = Color.argb(30, Color.red(color), Color.green(color), Color.blue(color))
                canvas.drawCircle(size / 2f, size / 2f, radius, paint)
            }
            paint.style = Paint.Style.FILL
            paint.color = if (dark) Color.argb(230, 0, 0, 0) else Color.argb(235, 255, 255, 255)
            canvas.drawCircle(size / 2f, size / 2f, radius, paint)
            paint.style = Paint.Style.STROKE
            paint.strokeWidth = size * 0.012f
            paint.color = color
            canvas.drawCircle(size / 2f, size / 2f, radius, paint)
            return bitmap
        }
    }
}

/**
 * Übersicht (Gegenstück zu `VitalsHomeWidget`): außen Erholung, innen Belastung, darunter zwei frei wählbare
 * Zusatzwerte (Standard HRV und Aktivkalorien). Jeder Bereich öffnet seine Seite.
 */
class VitalsWidget : RingWidget(if (WidgetEdition.IS_STORE) R.layout.widget_balance else R.layout.widget_vitals, "today") {
    override fun fill(
        context: Context,
        views: RemoteViews,
        display: WidgetDisplay,
        vitals: JSONObject,
        id: Int,
        dark: Boolean,
    ) {
        // Ringe frei wählbar (Standard: außen Erholung, innen Belastung); Werte links und rechts gehören zu ihnen.
        val outer = WidgetTiles.value(display, WidgetSettings.string(context, id, "outerRing", "recovery"), dark)
        val inner = WidgetTiles.value(display, WidgetSettings.string(context, id, "innerRing", "strain"), dark)
        views.setTextViewText(R.id.widget_vitals_recovery, outer.short)
        views.setTextViewText(R.id.widget_vitals_recovery_label, WidgetEdition.label(outer.title))
        views.setTextColor(R.id.widget_vitals_recovery, outer.color)
        views.setTextColor(R.id.widget_vitals_recovery_label, outer.color)
        views.setTextViewText(R.id.widget_vitals_strain, inner.short)
        views.setTextViewText(R.id.widget_vitals_strain_label, WidgetEdition.label(inner.title))
        views.setTextColor(R.id.widget_vitals_strain, inner.color)
        views.setTextColor(R.id.widget_vitals_strain_label, inner.color)
        views.setImageViewBitmap(
            R.id.widget_vitals_rings,
            if (WidgetEdition.IS_STORE) WidgetBars.balance(context, WidgetBars.contentWidth(context, id), outer, inner, dark)
            else rings(context, 96, listOf((outer.fraction ?: 0.0) to outer.color, (inner.fraction ?: 0.0) to inner.color), dark),
        )
        if (WidgetEdition.IS_STORE) sleep(context, views, display, dark)
        views.setContentDescription(
            R.id.widget_vitals_rings,
            "${outer.title} ${outer.value}, ${inner.title} ${inner.value}",
        )
        val outerClick = WidgetTiles.click(context, outer.route, 300)
        val innerClick = WidgetTiles.click(context, inner.route, 301)
        for (view in intArrayOf(R.id.widget_vitals_recovery, R.id.widget_vitals_recovery_label)) {
            views.setOnClickPendingIntent(view, outerClick)
        }
        for (view in intArrayOf(R.id.widget_vitals_strain, R.id.widget_vitals_strain_label)) {
            views.setOnClickPendingIntent(view, innerClick)
        }
        views.setOnClickPendingIntent(R.id.widget_vitals_rings, WidgetData.open(context, "today", 304))
        val showsDetails = WidgetSettings.bool(context, id, "showsDetails", true)
        val left = WidgetSettings.string(context, id, "leftDetail", "hrv")
        val right = WidgetSettings.string(context, id, "rightDetail", "activeCalories")
        detail(context, views, display, left, showsDetails && left != "hidden",
            R.id.widget_vitals_left_label, R.id.widget_vitals_hrv, 302)
        detail(context, views, display, right, showsDetails && right != "hidden",
            R.id.widget_vitals_right_label, R.id.widget_vitals_kcal, 303)
    }

    private fun sleep(context: Context, views: RemoteViews, display: WidgetDisplay, dark: Boolean) {
        val tile = WidgetTiles.value(display, "sleep", dark)
        views.setTextViewText(R.id.widget_sleep_label, tile.title)
        views.setTextViewText(R.id.widget_sleep_value, tile.short)
        views.setTextColor(R.id.widget_sleep_value, tile.color)
        views.setImageViewBitmap(R.id.widget_sleep_bar, WidgetBars.bar(context, 72, 6, tile.fraction, tile.color, dark))
        views.setOnClickPendingIntent(R.id.widget_sleep, WidgetTiles.click(context, tile.route, 305))
    }

    private fun detail(
        context: Context,
        views: RemoteViews,
        display: WidgetDisplay,
        key: String,
        shows: Boolean,
        label: Int,
        value: Int,
        code: Int,
    ) {
        if (!shows) {
            views.setViewVisibility(label, View.GONE)
            views.setViewVisibility(value, View.GONE)
            return
        }
        val tile = WidgetTiles.value(display, key)
        views.setViewVisibility(label, View.VISIBLE)
        views.setViewVisibility(value, View.VISIBLE)
        views.setTextViewText(label, WidgetEdition.label(tile.title))
        views.setTextViewText(value, tile.short)
        val open = WidgetTiles.click(context, tile.route, code)
        views.setOnClickPendingIntent(label, open)
        views.setOnClickPendingIntent(value, open)
    }
}

/** Drei frei wählbare Ringe nebeneinander (Gegenstück zu `RingsOverviewWidget`); jeder öffnet seine Seite. */
class RingsOverviewWidget :
    RingWidget(if (WidgetEdition.IS_STORE) R.layout.widget_values_three else R.layout.widget_rings_three, "today") {
    override fun fill(
        context: Context,
        views: RemoteViews,
        display: WidgetDisplay,
        vitals: JSONObject,
        id: Int,
        dark: Boolean,
    ) {
        val showsTitle = WidgetSettings.bool(context, id, "showsTitle", true) &&
            (!WidgetEdition.IS_STORE || WidgetBars.fitsTitle(context, id))
        views.show(R.id.ring_title, if (showsTitle) "AIRONLUDI" else null)
        val slots = listOf(
            Triple("slot1" to "sleep", R.id.ring_slot1, intArrayOf(R.id.ring_image1, R.id.ring_value1, R.id.ring_label1)),
            Triple("slot2" to "recovery", R.id.ring_slot2, intArrayOf(R.id.ring_image2, R.id.ring_value2, R.id.ring_label2)),
            Triple("slot3" to "strain", R.id.ring_slot3, intArrayOf(R.id.ring_image3, R.id.ring_value3, R.id.ring_label3)),
        )
        for ((index, slot) in slots.withIndex()) {
            val (setting, container, ids) = slot
            val key = WidgetSettings.string(context, id, setting.first, setting.second)
            // „Leer“ blendet den Platz aus; die übrigen Ringe rücken zusammen.
            views.setViewVisibility(container, if (key == "hidden") View.GONE else View.VISIBLE)
            if (key == "hidden") continue
            val tile = WidgetTiles.value(display, key, dark)
            views.setImageViewBitmap(
                ids[0],
                if (WidgetEdition.IS_STORE) {
                    WidgetBars.bar(context, WidgetBars.contentWidth(context, id) * 11 / 28, 10, tile.fraction, tile.color, dark)
                } else {
                    rings(context, 76, listOf((tile.fraction ?: 0.0) to tile.color), dark, 0.08f)
                },
            )
            views.setTextViewText(ids[1], tile.short)
            views.setTextViewText(ids[2], WidgetEdition.label(tile.title))
            views.setContentDescription(ids[0], "${tile.title} ${tile.value}")
            views.setOnClickPendingIntent(container, WidgetTiles.click(context, tile.route, 310 + index))
        }
    }

    companion object {
        val SLOTS = listOf("slot1" to "sleep", "slot2" to "recovery", "slot3" to "strain")
    }
}

/** Ein Wert groß im Ring (Gegenstück zu `SingleRingView`); Anzeige frei wählbar, Antippen öffnet ihre Seite. */
abstract class SingleRingWidget(val defaultTile: String) :
    RingWidget(if (WidgetEdition.IS_STORE) R.layout.widget_value_single else R.layout.widget_ring_single, "today") {
    private fun tile(context: Context, id: Int) = WidgetSettings.string(context, id, "tile", defaultTile)

    override fun rootRoute(context: Context, id: Int) =
        WidgetTiles.route(tile(context, id)).let { if (it == WidgetTiles.ADD_WATER) "nutrition" else it }

    override fun fill(
        context: Context,
        views: RemoteViews,
        display: WidgetDisplay,
        vitals: JSONObject,
        id: Int,
        dark: Boolean,
    ) {
        val tile = WidgetTiles.value(display, tile(context, id), dark)
        views.setImageViewBitmap(
            R.id.ring_image,
            if (WidgetEdition.IS_STORE) {
                WidgetBars.bar(context, WidgetBars.contentWidth(context, id), 12, tile.fraction, tile.color, dark)
            } else {
                rings(context, 96, listOf((tile.fraction ?: 0.0) to tile.color), dark, 0.065f)
            },
        )
        views.setTextViewText(R.id.ring_value, tile.short)
        views.show(R.id.ring_caption, null)
        views.show(R.id.ring_note, null)
        views.show(R.id.ring_label, WidgetEdition.label(tile.title))
        views.setContentDescription(R.id.ring_image, "${tile.title} ${tile.value}")
    }

    override fun hideOnMissing(views: RemoteViews) = views.show(R.id.ring_label, null)
}

class SleepRingWidget : SingleRingWidget("sleep")
class RecoveryRingWidget : SingleRingWidget("recovery")
class StrainRingWidget : SingleRingWidget("strain")

/** Fitnessalter der Uhr mit Abstand zum Lebensalter (Gegenstück zu `FitnessAgeView`). */
class FitnessAgeWidget : RingWidget(R.layout.widget_ring_single, "health") {
    override fun fill(
        context: Context,
        views: RemoteViews,
        display: WidgetDisplay,
        vitals: JSONObject,
        id: Int,
        dark: Boolean,
    ) {
        val green = if (dark) Color.rgb(102, 217, 153) else Color.rgb(20, 140, 84)
        views.setImageViewBitmap(R.id.ring_image, glow(context, 110, green, dark))
        val fitness = vitals.optDouble("fitnessAge", Double.NaN)
        views.setTextViewText(R.id.ring_value, if (fitness.isNaN()) "–" else WidgetData.decimal(fitness))
        views.show(R.id.ring_caption, tr("FITNESSALTER"))
        val age = vitals.optInt("age", 0)
        val older = !fitness.isNaN() && age > 0 && Math.round((age - fitness) * 10) < 0
        val note = when {
            fitness.isNaN() -> tr("Noch kein Wert der Uhr")
            age <= 0 -> null
            else -> {
                val younger = Math.round((age - fitness) * 10) / 10.0
                when {
                    younger > 0 -> tr("{0} Jahre jünger", WidgetData.decimal(younger))
                    younger < 0 -> tr("{0} Jahre älter", WidgetData.decimal(-younger))
                    else -> null
                }
            }
        }
        views.show(R.id.ring_note, note)
        views.setTextColor(
            R.id.ring_note,
            when {
                older -> status("moderate", dark)
                fitness.isNaN() -> WidgetColors.neutral
                else -> green
            },
        )
        views.show(R.id.ring_label, null)
        views.setContentDescription(
            R.id.ring_image,
            if (fitness.isNaN()) tr("Fitnessalter: noch kein Wert") else tr("Fitnessalter {0} Jahre", WidgetData.decimal(fitness)),
        )
    }
}

class NutritionWidget : CoachWidget(R.layout.widget_nutrition, "nutrition") {
    companion object {
        /** Einstellungsschlüssel und Standard der drei Ringe (der Wasser-Knopf darunter bleibt). */
        val SLOTS = listOf("slot1" to "calories", "slot2" to "protein", "slot3" to "water")
    }

    override fun fill(context: Context, views: RemoteViews, display: WidgetDisplay, id: Int) {
        headerCorner(context, views, display, WidgetSettings.string(context, id, "headerRight", "mealStreak"))
        views.setTextViewText(
            R.id.widget_button,
            if (display.fluidOunces) "+8 fl oz" else "+ ${tr("250 ml Wasser")}",
        )
        val nutrition = display.nutrition
        if (nutrition == null) {
            views.show(R.id.widget_headline, tr("Ernährung – App öffnen"))
            hideRows(views)
            WidgetRings.show(context, views, emptyList())
            return
        }
        val kcal = nutrition.optDouble("kcal", 0.0)
        val target = nutrition.optDouble("kcalTarget", Double.NaN)
        val protein = nutrition.optDouble("protein", 0.0)
        val proteinTarget = nutrition.optDouble("proteinTarget", Double.NaN)
        val water = nutrition.optDouble("waterMilliliters", 0.0)
        val waterTarget = nutrition.optDouble("waterTarget", Double.NaN)
        val last = nutrition.optJSONObject("lastMeal")
        // Anzeige wie unter iOS: verbleibende Kalorien (Standard), Tageskalorien, Protein oder letzte Mahlzeit.
        views.show(
            R.id.widget_headline,
            when (WidgetSettings.string(context, id, "display", "remaining")) {
                "eaten" -> if (target.isNaN()) "${WidgetData.number(kcal)} kcal"
                else "${WidgetData.number(kcal)} / ${WidgetData.number(target)} kcal"
                "protein" -> if (proteinTarget.isNaN()) tr("{0} g Protein", protein.roundToInt())
                else tr("{0} / {1} g Protein", protein.roundToInt(), proteinTarget.roundToInt())
                "carbs", "fat" -> {
                    val key = WidgetSettings.string(context, id, "display", "remaining")
                    val name = if (key == "carbs") tr("Kohlenhydrate") else tr("Fett")
                    val grams = nutrition.optDouble(key, Double.NaN)
                    val goal = nutrition.optDouble("${key}Target", Double.NaN)
                    when {
                        grams.isNaN() -> "$name –"
                        goal.isNaN() -> "${grams.roundToInt()} g $name"
                        else -> "${grams.roundToInt()} / ${goal.roundToInt()} g $name"
                    }
                }
                "lastMeal" -> last?.let { tr("Zuletzt: {0} · {1} kcal", it.optString("title"), it.optDouble("kcal").roundToInt()) }
                    ?: tr("Noch keine Mahlzeit")
                else -> when {
                    target.isNaN() -> "${WidgetData.number(kcal)} kcal"
                    target - kcal >= 0 -> tr("Noch {0} kcal", WidgetData.number(target - kcal))
                    else -> tr("{0} kcal über Ziel", WidgetData.number(kcal - target))
                }
            },
        )
        hideRows(views)
        // Drei frei wählbare Ringe (Standard: Kalorien → Erfassen, Protein, Wasser → Ernährung).
        WidgetRings.show(
            context,
            views,
            SLOTS.map { (key, default) -> WidgetSettings.string(context, id, key, default) }
                .filter { it != "hidden" }
                .map { WidgetTiles.ring(display, it) },
        )
        views.setOnClickPendingIntent(R.id.widget_button, WaterReceiver.pending(context))
    }
}

class MealsWidget : CoachWidget(R.layout.widget_meals, "logMeal") {
    private companion object {
        /** Richtwert je Mahlzeit (wie `MealSplit.share` in Dart), falls der Stand ihn nicht enthält. */
        val MEAL_SHARES = mapOf("fruehstueck" to 0.25, "mittagessen" to 0.35, "abendessen" to 0.30, "snack" to 0.10)
    }

    override fun fill(context: Context, views: RemoteViews, display: WidgetDisplay, id: Int) {
        headerCorner(context, views, display, WidgetSettings.string(context, id, "headerRight", "mealStreak"))
        val nutrition = display.nutrition
        val meals = if (display.isCurrent) nutrition?.optJSONArray("meals") else null
        val kcal = nutrition?.optDouble("kcal", 0.0) ?: 0.0
        // Am neuen Tag stammt das Ziel aus dem Plan (`upcoming`).
        val target = nutrition?.optDouble("kcalTarget", Double.NaN) ?: Double.NaN
        views.show(
            R.id.widget_headline,
            when {
                target.isNaN() -> tr("Mahlzeiten")
                target - kcal >= 0 -> tr("Noch {0} kcal frei", WidgetData.number(target - kcal))
                else -> tr("{0} kcal über Ziel", WidgetData.number(abs(target - kcal)))
            },
        )
        hideRows(views)
        // Je Mahlzeit ein Ring (gegessen gegen Richtwert); Tippen öffnet das Erfassen dieser Mahlzeit.
        // Gewählte Mahlzeiten (alle aus: alle zeigen, damit das Widget nicht leer ist).
        val all = listOf("fruehstueck", "mittagessen", "abendessen", "snack")
        val order = all.filter { WidgetSettings.bool(context, id, "meal.$it", true) }.ifEmpty { all }
        val rings = order.map { raw ->
            var part: JSONObject? = null
            for (item in 0 until (meals?.length() ?: 0)) {
                val candidate = meals!!.optJSONObject(item)
                if (candidate?.optString("category") == raw) part = candidate
            }
            val eaten = part?.optDouble("kcal", 0.0) ?: 0.0
            val mealTarget = part?.optDouble("target", Double.NaN) ?: (target * MEAL_SHARES.getValue(raw))
            WidgetRing(
                if (mealTarget.isNaN() || mealTarget <= 0) (if (eaten > 0) 1.0 else null) else eaten / mealTarget,
                WidgetColors.info,
                WidgetData.mealLabel(raw),
                if (eaten > 0) "${WidgetData.number(eaten)} kcal" else "＋",
                "logMeal?mahlzeit=$raw",
            )
        }
        WidgetRings.show(context, views, rings)
    }
}

class HealthWidget : CoachWidget(R.layout.widget_health, "health") {
    override fun fill(context: Context, views: RemoteViews, display: WidgetDisplay, id: Int) {
        views.show(R.id.widget_badge, if (display.healthIsOld) tr("von gestern") else null)
        val health = display.snapshot?.optJSONArray("health") ?: JSONArray()
        val titles = mapOf(
            "bodyBattery" to tr("Body Battery"),
            "sleep" to tr("Schlaf"),
            "hrv" to "HRV",
            "recovery" to tr("Erholung"),
            "restingHeartRate" to tr("Ruhepuls"),
            "stress" to "Stress",
        )
        // Gewählter Wert als Überschrift (Standard Body Battery), darunter bis zu vier Ringe.
        val chosen = WidgetSettings.string(context, id, "metric", WidgetEdition.defaultMetric)
        val main = healthItem(display, chosen)
        views.show(
            R.id.widget_headline,
            main?.let { "${titles[chosen] ?: chosen}: ${it.optString("value", "–")}" } ?: "Health",
        )
        hideRows(views)
        val items = (0 until health.length()).mapNotNull { health.optJSONObject(it) }
            .filter { WidgetEdition.offers(it.optString("metric")) }
            .sortedBy { if (it.optString("metric") == chosen) 0 else 1 }
        WidgetRings.show(
            context,
            views,
            items.take(4).map {
                val metric = it.optString("metric")
                val isBar = WidgetEdition.showsBar(metric)
                WidgetRing(
                    if (isBar) WidgetTiles.value(display, metric).fraction else gauge(it),
                    WidgetColors.status(it.optString("status")),
                    titles[metric] ?: metric,
                    it.optString("value", "–"),
                    healthRoute(metric),
                    isBar,
                )
            },
        )
        // Antippen außerhalb der Ringe: Seite des gewählten Werts.
        views.setOnClickPendingIntent(R.id.widget_root, WidgetData.open(context, healthRoute(chosen), 320))
    }

    /** Schlaf → Schlaf-Coach, Body Battery → Tagesverlauf, sonst Gesundheit. */
    private fun healthRoute(metric: String) = when (metric) {
        "sleep" -> "sleep"
        "bodyBattery" -> "bodyBattery"
        else -> "health"
    }
}

class GymWidget : CoachWidget(R.layout.widget_gym, "gym") {
    override fun fill(context: Context, views: RemoteViews, display: WidgetDisplay, id: Int) {
        val gym = display.gym
        if (gym == null) {
            views.show(R.id.widget_headline, tr("Gym – nur mit Krafttraining im Profil"))
            hideRows(views)
            WidgetRings.show(context, views, emptyList())
            return
        }
        val running = gym.optBoolean("running")
        val last = gym.optJSONObject("last")
        val lastText = last?.let {
            val day = WidgetData.day(it.optJSONObject("day"))
            val date = day?.let { value -> WidgetData.dayAndMonth(value) }
            tr("{0} · {1} · {2} Sätze", it.optString("title"), date ?: "", it.optInt("sets"))
        }
        val planned = gym.optInt("weekPlanned", 0)
        val done = gym.optInt("weekDone", 0)
        val weekText = if (planned > 0) tr("{0} von {1}", done, planned) else "$done"
        // Anzeige wie unter iOS: nächstes Training (Standard), letzte Einheit oder Wochenfortschritt.
        views.show(
            R.id.widget_headline,
            when {
                running -> tr("Läuft: {0}", gym.optString("runningTitle", tr("Einheit")))
                else -> when (WidgetSettings.string(context, id, "focus", "next")) {
                    "last" -> lastText?.let { tr("Zuletzt: {0}", it) } ?: tr("Noch keine Einheit")
                    "week" -> tr("Woche: {0}", weekText)
                    else -> gym.optString("next").ifEmpty { "Gym" }
                }
            },
        )
        hideRows(views)
        views.show(R.id.widget_row1, if (running) null else gym.optString("nextDetail").ifEmpty { null })
        WidgetRings.show(
            context,
            views,
            listOf(
                WidgetRing(
                    if (planned > 0) done.toDouble() / planned else null,
                    WidgetColors.good,
                    tr("Woche"),
                    weekText,
                    "gym",
                ),
            ),
        )
        // „Nächstes Training“ (Standard) startet die Einheit direkt; letzte Einheit und Woche öffnen den Gym-Bereich.
        val focus = WidgetSettings.string(context, id, "focus", "next")
        views.setOnClickPendingIntent(
            R.id.widget_root,
            WidgetData.open(context, if (running || focus == "next") "startWorkout" else "gym", 5),
        )
    }
}

/** Countdown bis zum Wettkampf (Gegenstück zu `RaceHomeWidget`); darunter die Wettkämpfe danach. */
class RaceWidget : CoachWidget(R.layout.widget_race, "plan") {
    override fun fill(context: Context, views: RemoteViews, display: WidgetDisplay, id: Int) {
        hideRows(views)
        WidgetRings.show(context, views, emptyList())
        val races = display.races
        // Ohne eigenen Hauptwettkampf zählt der nächste.
        val wantsMain = WidgetSettings.string(context, id, "choice", "next") == "main"
        val chosen = races.firstOrNull { wantsMain && it.second.optBoolean("main") } ?: races.firstOrNull()
        if (chosen == null) {
            views.show(R.id.widget_headline, tr("Kein Wettkampf eingetragen"))
            views.show(R.id.widget_row1, tr("Unter Ich › Wettkämpfe anlegen"))
            return
        }
        val (day, race) = chosen
        views.show(
            R.id.widget_headline,
            WidgetData.countdown(WidgetData.days(display.today, day)).replaceFirstChar { it.uppercase(Locale.GERMANY) },
        )
        views.show(R.id.widget_row1, race.optString("name"))
        views.show(R.id.widget_row2, WidgetData.date(day))
        for ((row, other) in intArrayOf(R.id.widget_row3, R.id.widget_row4).zip(races.filter { it != chosen })) {
            val days = WidgetData.countdown(WidgetData.days(display.today, other.first))
            views.show(row, "${other.second.optString("name")} · $days")
        }
    }
}

/** Heute und die nächsten Tage mit ihren Einheiten (Gegenstück zu `WeekPlanHomeWidget`). */
class WeekPlanWidget : CoachWidget(R.layout.widget_week_plan, "week") {
    override fun fill(context: Context, views: RemoteViews, display: WidgetDisplay, id: Int) {
        headerCorner(context, views, display, WidgetSettings.string(context, id, "headerRight", "week"))
        val today = display.todayPart
        // Ohne kommende Tage (älterer Stand oder lange nicht geöffnet) keine leere Woche vortäuschen.
        if (today == null || display.upcoming.isEmpty()) {
            views.show(R.id.widget_headline, tr("App öffnen, um den Plan der nächsten Tage zu laden"))
            for (line in LINES) views.show(line, null)
            return
        }
        views.show(R.id.widget_headline, null)
        val days = listOf(display.today to today) + display.upcoming
        for ((index, line) in LINES.withIndex()) {
            val entry = days.getOrNull(index)
            views.show(line, entry?.let { (day, part) -> text(display, day, part) })
        }
    }

    /** „Heute  ✓ Pull · 6 Übungen“, „Mi  frei“ */
    private fun text(display: WidgetDisplay, day: LocalDate, part: JSONObject): String {
        val array = part.optJSONArray("sessions") ?: JSONArray()
        val sessions = (0 until array.length()).mapNotNull { array.optJSONObject(it) }
        val plan = when (sessions.size) {
            0 -> null
            1 -> listOf(sessions[0].optString("title"), sessions[0].optString("target")).filter { it.isNotEmpty() }
                .joinToString(" · ")
            else -> sessions.joinToString(", ") { it.optString("title") }
        }
        val race = display.races.firstOrNull { it.first == day }?.let { "🏁 ${it.second.optString("name")}" }
        val done = if (sessions.isNotEmpty() && sessions.all { it.optBoolean("done") }) "✓ " else ""
        val label = if (day == display.today) tr("Heute") else WidgetData.weekday(day)
        return "$label:  $done${listOfNotNull(race, plan).joinToString(" · ").ifEmpty { tr("frei") }}"
    }

    private companion object {
        val LINES = intArrayOf(
            R.id.widget_row1, R.id.widget_row2, R.id.widget_row3, R.id.widget_row4,
            R.id.widget_row5, R.id.widget_row6, R.id.widget_row7,
        )
    }
}

/** Eintrag im Einstellungsmenü eines Widgets. */
sealed class ConfigEntry {
    /** Frei wählbare Anzeige (Katalog `WidgetTiles`). */
    data class Tile(val key: String, val default: String, val label: String) : ConfigEntry()

    /** Auswahl aus festen Werten (z. B. Darstellung, Wert des Health-Widgets). */
    data class Choice(val key: String, val default: String, val label: String, val options: List<Pair<String, String>>) :
        ConfigEntry()

    /** Ein/Aus. */
    data class Toggle(val key: String, val label: String) : ConfigEntry()
}

/**
 * Einstellung eines Widgets beim Hinzufügen und über „Widget bearbeiten“ (wie die Widget-Optionen unter iOS): ein
 * Menü mit allen Einstellungen des Widgets (Anzeigen, Darstellung …); Antippen ändert einen Eintrag, „Fertig“
 * speichert je Widget und zeichnet die Widgets neu.
 */
class WidgetConfigActivity : Activity() {
    private var widgetID = AppWidgetManager.INVALID_APPWIDGET_ID

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        NativeText.refresh(this)
        widgetID = intent?.extras?.getInt(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID)
            ?: AppWidgetManager.INVALID_APPWIDGET_ID
        // Abbrechen fügt das Widget mit der Standard-Anzeige hinzu (Einstellung ist optional).
        setResult(RESULT_OK, Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetID))
        if (widgetID == AppWidgetManager.INVALID_APPWIDGET_ID) {
            finish()
            return
        }
        val provider = AppWidgetManager.getInstance(this).getAppWidgetInfo(widgetID)?.provider?.className ?: ""
        val (title, entries) = entriesFor(provider.substringAfterLast('.')) ?: run {
            finish()
            return
        }
        menu(title, entries)
    }

    /** Einstellungen je Widget (Schlüssel wie bisher, damit gespeicherte Werte gelten). */
    private fun entriesFor(provider: String): Pair<String, List<ConfigEntry>>? {
        val style = ConfigEntry.Choice("style", "automatic", tr("Darstellung"), WidgetStyles.withoutDark)
        val ringStyle = ConfigEntry.Choice("style", "automatic", tr("Darstellung"), WidgetStyles.all)
        val corners = listOf(
            ConfigEntry.Tile("topLeft", "streak", tr("Oben links")),
            ConfigEntry.Tile("topRight", WidgetEdition.defaultTile, tr("Oben rechts")),
        )
        return when (provider) {
            "TodayWidget" -> tr("Heute") to TodayWidget.TODAY_SLOTS.mapIndexed { index, (key, default) ->
                ConfigEntry.Tile(key, default, tr("Anzeige {0}", index + 1))
            } + ConfigEntry.Tile("headerLeft", "dayStatus", tr("Überschrift")) +
                ConfigEntry.Tile("headerRight", "streak", tr("Kopfzeile rechts")) + style
            "VitalsWidget" -> tr("Übersicht") to listOf(
                ConfigEntry.Tile("outerRing", "recovery", tr("Ring außen")),
                ConfigEntry.Tile("innerRing", "strain", tr("Ring innen")),
                ConfigEntry.Tile("leftDetail", "hrv", tr("Zusatzwert links")),
                ConfigEntry.Tile("rightDetail", "activeCalories", tr("Zusatzwert rechts")),
                ConfigEntry.Toggle("showsDetails", tr("Zusatzwerte zeigen")),
            ) + corners + ringStyle
            "RingsOverviewWidget" -> tr("Drei Ringe") to RingsOverviewWidget.SLOTS.mapIndexed { index, (key, default) ->
                ConfigEntry.Tile(key, default, WidgetEdition.slotLabel(index))
            } + ConfigEntry.Toggle("showsTitle", tr("Titel zeigen")) + corners + ringStyle
            "SleepRingWidget" -> tr("Schlaf") to listOf(ConfigEntry.Tile("tile", "sleep", tr("Anzeige"))) + corners + ringStyle
            "RecoveryRingWidget" -> tr("Erholung") to
                listOf(ConfigEntry.Tile("tile", "recovery", tr("Anzeige"))) + corners + ringStyle
            "StrainRingWidget" -> tr("Belastung") to listOf(ConfigEntry.Tile("tile", "strain", tr("Anzeige"))) + corners + ringStyle
            "FitnessAgeWidget" -> tr("Fitnessalter") to corners + ringStyle
            "NutritionWidget" -> tr("Ernährung") to listOf(
                ConfigEntry.Choice(
                    "display",
                    "remaining",
                    tr("Anzeige"),
                    listOf(
                        "remaining" to tr("Verbleibende Kalorien"),
                        "eaten" to tr("Tageskalorien"),
                        "protein" to "Protein",
                        "carbs" to tr("Kohlenhydrate"),
                        "fat" to tr("Fett"),
                        "lastMeal" to tr("Letzte Mahlzeit"),
                    ),
                ),
            ) + NutritionWidget.SLOTS.mapIndexed { index, (key, default) ->
                ConfigEntry.Tile(key, default, WidgetEdition.slotLabel(index))
            } + ConfigEntry.Tile("headerRight", "mealStreak", tr("Kopfzeile rechts")) + style
            "MealsWidget" -> tr("Mahlzeiten") to listOf(
                ConfigEntry.Toggle("meal.fruehstueck", tr("Frühstück")),
                ConfigEntry.Toggle("meal.mittagessen", tr("Mittagessen")),
                ConfigEntry.Toggle("meal.abendessen", tr("Abendessen")),
                ConfigEntry.Toggle("meal.snack", "Snacks"),
                ConfigEntry.Tile("headerRight", "mealStreak", tr("Kopfzeile rechts")),
                style,
            )
            "HealthWidget" -> "Health" to listOf(
                ConfigEntry.Choice(
                    "metric",
                    WidgetEdition.defaultMetric,
                    tr("Wert"),
                    listOf(
                        "bodyBattery" to tr("Body Battery"),
                        "sleep" to tr("Schlaf"),
                        "hrv" to "HRV",
                        "recovery" to tr("Erholung"),
                        "restingHeartRate" to tr("Ruhepuls"),
                        "stress" to "Stress",
                    ).filter { WidgetEdition.offers(it.first) },
                ),
                style,
            )
            "RaceWidget" -> tr("Wettkampf") to listOf(
                ConfigEntry.Choice(
                    "choice",
                    "next",
                    tr("Wettkampf"),
                    listOf("next" to tr("Nächster Wettkampf"), "main" to tr("Hauptwettkampf")),
                ),
                style,
            )
            "WeekPlanWidget" -> tr("Wochenplan") to
                listOf(ConfigEntry.Tile("headerRight", "week", tr("Kopfzeile rechts")), style)
            "GymWidget" -> "Gym" to listOf(
                ConfigEntry.Choice(
                    "focus",
                    "next",
                    tr("Anzeige"),
                    listOf("next" to tr("Nächste Einheit"), "last" to tr("Letzte Einheit"), "week" to tr("Wochenfortschritt")),
                ),
                style,
            )
            else -> null
        }
    }

    private fun done() {
        WidgetData.updateAll(this)
        finish()
    }

    private val tileOptions get() = WidgetTiles.optionsFor(WidgetData.showsFluidOunces(WidgetData.snapshot(this)))

    private fun summary(entry: ConfigEntry): String = when (entry) {
        is ConfigEntry.Tile -> {
            val current = WidgetSettings.string(this, widgetID, entry.key, entry.default)
            "${entry.label}: ${tileOptions.toMap()[current] ?: current}"
        }
        is ConfigEntry.Choice -> {
            val current = WidgetSettings.string(this, widgetID, entry.key, entry.default)
            "${entry.label}: ${entry.options.toMap()[current] ?: current}"
        }
        is ConfigEntry.Toggle ->
            "${entry.label}: ${if (WidgetSettings.bool(this, widgetID, entry.key, true)) tr("an") else tr("aus")}"
    }

    /** Menü aller Einstellungen; nach jeder Änderung erscheint es wieder, „Fertig“ schließt. */
    private fun menu(title: String, entries: List<ConfigEntry>) {
        var reopening = false
        AlertDialog.Builder(this)
            .setTitle(title)
            .setItems(entries.map { summary(it) }.toTypedArray()) { dialog, which ->
                reopening = true
                dialog.dismiss()
                when (val entry = entries[which]) {
                    is ConfigEntry.Tile ->
                        choose(entry.label, entry.key, entry.default, tileOptions) { menu(title, entries) }
                    is ConfigEntry.Choice ->
                        choose(entry.label, entry.key, entry.default, entry.options) { menu(title, entries) }
                    is ConfigEntry.Toggle -> {
                        val on = WidgetSettings.bool(this, widgetID, entry.key, true)
                        WidgetSettings.put(this, widgetID, entry.key, !on)
                        menu(title, entries)
                    }
                }
            }
            .setPositiveButton(tr("Fertig")) { dialog, _ -> dialog.dismiss() }
            .setOnDismissListener { if (!reopening) done() }
            .show()
    }

    /** Auswahl eines Werts; danach zurück zum Menü. */
    private fun choose(title: String, key: String, default: String, options: List<Pair<String, String>>, then: () -> Unit) {
        val current = WidgetSettings.string(this, widgetID, key, default)
        AlertDialog.Builder(this)
            .setTitle(title)
            .setSingleChoiceItems(
                options.map { it.second }.toTypedArray(),
                options.indexOfFirst { it.first == current }.coerceAtLeast(0),
            ) { dialog, which ->
                WidgetSettings.put(this, widgetID, key, options[which].first)
                dialog.dismiss()
            }
            .setOnDismissListener { then() }
            .show()
    }
}

class WaterReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != ACTION) return
        WidgetData.addWater(context, if (WidgetData.showsFluidOunces(WidgetData.snapshot(context))) 237.0 else 250.0)
        WidgetData.updateAll(context)
    }

    companion object {
        fun pending(context: Context): PendingIntent = PendingIntent.getBroadcast(
            context,
            250,
            Intent(context, WaterReceiver::class.java).setAction(ACTION),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        const val ACTION = "io.github.hkrb7p794w.aironludi.ADD_WATER"
    }
}
