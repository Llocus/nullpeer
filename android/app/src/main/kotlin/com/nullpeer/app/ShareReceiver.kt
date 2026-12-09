package com.nullpeer.app

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

object ShareReceiver : MethodChannel.MethodCallHandler {
    private const val MAX_ITEMS = 30
    private const val MAX_TEXT = 8000
    private const val MAX_FILE_BYTES = 512L * 1024 * 1024
    private const val KEEP_MILLIS = 24L * 60 * 60 * 1000

    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private val pending = mutableListOf<Map<String, Any>>()
    private var channel: MethodChannel? = null
    private var ready = false

    fun attach(channel: MethodChannel) {
        this.channel = channel
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pending" -> {
                ready = true
                result.success(pending.toList())
                pending.clear()
            }
            else -> result.notImplemented()
        }
    }

    fun handle(context: Context, intent: Intent?): Boolean {
        if (intent == null || (intent.action != Intent.ACTION_SEND && intent.action != Intent.ACTION_SEND_MULTIPLE)) return false
        val text = intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()?.take(MAX_TEXT)
        val uris = streams(intent).take(MAX_ITEMS)
        val application = context.applicationContext
        worker.execute {
            val folder = File(application.cacheDir, "shared").apply { mkdirs() }
            sweep(folder)
            val files = uris.mapNotNull { copy(application, it, folder) }
            if (text.isNullOrBlank() && files.isEmpty()) return@execute
            val share = mutableMapOf<String, Any>("files" to files)
            if (!text.isNullOrBlank()) share["text"] = text
            main.post { deliver(share) }
        }
        return true
    }

    private fun deliver(share: Map<String, Any>) {
        val target = channel
        if (ready && target != null) target.invokeMethod("received", share) else pending.add(share)
    }

    @Suppress("DEPRECATION")
    private fun streams(intent: Intent): List<Uri> = when (intent.action) {
        Intent.ACTION_SEND -> listOfNotNull(
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
            else intent.getParcelableExtra(Intent.EXTRA_STREAM),
        )
        else ->
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
            else intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM)) ?: emptyList()
    }

    private fun copy(context: Context, uri: Uri, folder: File): Map<String, String>? {
        if (uri.scheme != "content") return null
        return try {
            var name = "file"
            var size = -1L
            context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE), null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) {
                    cursor.getString(0)?.let { name = it }
                    if (!cursor.isNull(1)) size = cursor.getLong(1)
                }
            }
            if (size > MAX_FILE_BYTES) return null
            val safe = name.replace(Regex("[\\\\/\\u0000-\\u001f]"), "_").takeLast(120).ifBlank { "file" }
            val target = File(folder, "${System.nanoTime()}_$safe")
            val input = context.contentResolver.openInputStream(uri) ?: return null
            var written = 0L
            input.use { source ->
                target.outputStream().use { sink ->
                    val buffer = ByteArray(64 * 1024)
                    while (true) {
                        val read = source.read(buffer)
                        if (read < 0) break
                        written += read
                        if (written > MAX_FILE_BYTES) {
                            sink.close()
                            target.delete()
                            return null
                        }
                        sink.write(buffer, 0, read)
                    }
                }
            }
            mapOf("path" to target.absolutePath, "name" to safe)
        } catch (error: Exception) {
            null
        }
    }

    private fun sweep(folder: File) {
        val cutoff = System.currentTimeMillis() - KEEP_MILLIS
        folder.listFiles()?.filter { it.lastModified() < cutoff }?.forEach { it.delete() }
    }
}
