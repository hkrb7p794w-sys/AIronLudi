package io.github.hkrb7p794w.aironludi

import android.app.Activity
import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.OpenableColumns
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.InputStream
import java.io.OutputStream
import java.util.UUID

/**
 * Kanal `aironludi/files`: Dateien, die die App über „Öffnen mit“ bzw. „Teilen › AIronLudi“ bekommt (GPX-Strecken,
 * ZIP mit GPX, `.zwo`, `.erg`, `.mrc`, Trainingspläne der KI als Text). [ReceiveFileActivity] kopiert sie in einen eigenen Ordner
 * unter `cache/incoming`; Dart holt sie mit `take` ab und erfährt über `arrived` von neuen. Die Liste lebt im Prozess, so kommt auch eine Datei an, die vor dem
 * Start von Flutter eintrifft.
 */
object IncomingFiles {
    /** Wie `IndoorRouteStore.maxBytes`: Größeres wird nur bis knapp darüber kopiert, Dart meldet dann „zu groß“. */
    private const val MAX_BYTES = 30L * 1024 * 1024

    var channel: MethodChannel? = null
    private val pending = mutableListOf<Map<String, String>>()

    fun take(): List<Map<String, String>> = pending.toList().also { pending.clear() }

    fun add(files: List<Map<String, String>>) {
        if (files.isEmpty()) return
        pending.addAll(files)
        channel?.invokeMethod("arrived", null)
    }

    /** Dateien aus „Öffnen mit“ (`VIEW`) und „Teilen“ (`SEND`, `SEND_MULTIPLE`). */
    fun uris(intent: Intent?): List<Uri> {
        if (intent == null) return emptyList()
        val found = when (intent.action) {
            Intent.ACTION_VIEW -> listOfNotNull(intent.data)
            Intent.ACTION_SEND -> listOfNotNull(stream(intent))
            Intent.ACTION_SEND_MULTIPLE -> streams(intent)
            else -> emptyList()
        }
        return found.filter { it.scheme == ContentResolver.SCHEME_CONTENT || it.scheme == ContentResolver.SCHEME_FILE }
    }

    @Suppress("DEPRECATION")
    private fun stream(intent: Intent): Uri? =
        if (Build.VERSION.SDK_INT >= 33) {
            intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)
        }

    @Suppress("DEPRECATION")
    private fun streams(intent: Intent): List<Uri> =
        (
            if (Build.VERSION.SDK_INT >= 33) {
                intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
            } else {
                intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)
            }
        )?.filterNotNull() ?: emptyList()

    /** Text aus „Teilen“ (`EXTRA_TEXT`), wenn keine Datei dabei ist; leer = `null`. */
    fun sharedText(intent: Intent?): String? {
        if (intent?.action != Intent.ACTION_SEND) return null
        return intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()?.takeIf { it.isNotBlank() }
    }

    /** Geteilten Text wie eine Datei ablegen (`ki-antwort.txt`), damit Dart ihn wie eine Datei abholt. */
    fun writeText(context: Context, text: String): Map<String, String>? {
        return try {
            val folder = File(File(context.cacheDir, "incoming"), UUID.randomUUID().toString())
            if (!folder.mkdirs()) return null
            val target = File(folder, "ki-antwort.txt")
            target.writeText(text.take(MAX_BYTES.toInt()))
            mapOf("path" to target.absolutePath, "name" to target.name)
        } catch (error: Exception) {
            null
        }
    }

    /** Kopie mit dem Namen beim Absender; `null`, wenn sich die Datei nicht lesen lässt. */
    fun copy(context: Context, uri: Uri): Map<String, String>? {
        return try {
            val name = displayName(context, uri)
            val folder = File(File(context.cacheDir, "incoming"), UUID.randomUUID().toString())
            if (!folder.mkdirs()) return null
            val target = File(folder, name)
            val input = context.contentResolver.openInputStream(uri) ?: return null
            input.use { source -> target.outputStream().use { copyLimited(source, it, MAX_BYTES + 1) } }
            mapOf("path" to target.absolutePath, "name" to name)
        } catch (error: Exception) {
            null
        }
    }

    private fun displayName(context: Context, uri: Uri): String {
        val queried = try {
            context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) cursor.getString(0) else null
            }
        } catch (error: Exception) {
            null
        }
        val raw = queried ?: uri.lastPathSegment ?: ""
        return raw.substringAfterLast('/').replace(Regex("[\\\\:*?\"<>|]"), "_").ifBlank { "strecke.gpx" }
    }

    private fun copyLimited(input: InputStream, output: OutputStream, limit: Long) {
        val buffer = ByteArray(64 * 1024)
        var total = 0L
        while (total < limit) {
            val read = input.read(buffer, 0, minOf(buffer.size.toLong(), limit - total).toInt())
            if (read < 0) break
            output.write(buffer, 0, read)
            total += read
        }
    }
}

/**
 * Empfängt GPX-Dateien über „Öffnen mit“ und „Teilen“. Eigene, durchsichtige Activity statt [MainActivity]: Beim
 * Teilen startet Android das Ziel sonst im Task der teilenden App, und es liefe eine zweite Flutter-Oberfläche. Sie
 * kopiert die Dateien (solange die Leseberechtigung gilt), legt sie für Dart bereit und holt AIronLudi nach vorn.
 */
class ReceiveFileActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val uris = IncomingFiles.uris(intent)
        // Geteilter Text ohne Datei (z. B. Antwort aus der Claude-App): als Textdatei für den KI-Import.
        val text = if (uris.isEmpty()) IncomingFiles.sharedText(intent) else null
        if (savedInstanceState != null || (uris.isEmpty() && text == null)) {
            finish()
            return
        }
        val context = applicationContext
        // Kopieren im Hintergrund: Dateien aus der Cloud werden erst beim Lesen geladen.
        Thread {
            val files = uris.mapNotNull { IncomingFiles.copy(context, it) } +
                listOfNotNull(text?.let { IncomingFiles.writeText(context, it) })
            runOnUiThread {
                IncomingFiles.add(files)
                packageManager.getLaunchIntentForPackage(packageName)?.let { launch ->
                    launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED)
                    startActivity(launch)
                }
                finish()
            }
        }.start()
    }
}
