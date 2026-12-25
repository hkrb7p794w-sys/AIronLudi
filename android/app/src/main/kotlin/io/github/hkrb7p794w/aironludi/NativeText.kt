package io.github.hkrb7p794w.aironludi

import android.content.Context
import org.json.JSONObject
import java.io.File
import java.util.Locale

/**
 * Text in der Sprache der App (wie `tr` in Dart): Der deutsche Text ist der Schlüssel, `{0}`, `{1}` … werden ersetzt.
 * Die englischen Fassungen in `res/raw/native_en.json` erzeugt `dart run tool/native_texts.dart`.
 */
fun tr(german: String, vararg values: Any?): String {
    val text = NativeText.english[german] ?: german
    return Regex("\\{(\\d+)\\}").replace(text) { match ->
        val index = match.groupValues[1].toInt()
        if (index < values.size) values[index].toString() else match.value
    }
}

/** Sprache der App: Dart schreibt sie neben den Stand der Widgets (`widget-language.json`). */
object NativeText {
    private const val FILE = "widget-language.json"

    @Volatile
    var english: Map<String, String> = emptyMap()
        private set

    val isEnglish get() = english.isNotEmpty()

    /** Zahlenformat der gewählten Sprache. */
    val locale: Locale get() = if (isEnglish) Locale.UK else Locale.GERMANY

    /** Vor dem Anzeigen aufrufen: Die Sprache kann sich seit dem letzten Mal geändert haben. */
    fun refresh(context: Context) {
        val file = File(context.filesDir, FILE)
        val chosen = try {
            file.exists() && file.readText().contains("en")
        } catch (error: Exception) {
            false
        }
        if (chosen == isEnglish) return
        english = if (chosen) load(context) else emptyMap()
    }

    private fun load(context: Context): Map<String, String> {
        val json = JSONObject(context.resources.openRawResource(R.raw.native_en).bufferedReader().use { it.readText() })
        return json.keys().asSequence().associateWith { json.getString(it) }
    }
}
