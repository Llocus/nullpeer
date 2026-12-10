package com.nullpeer.app

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.DocumentsContract
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

object FolderAccess : MethodChannel.MethodCallHandler {
    private const val REQUEST = 4711
    private const val MAX_BYTES = 20 * 1024 * 1024
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var context: Context? = null
    private var activity: () -> Activity? = { null }
    private var pending: MethodChannel.Result? = null

    fun attach(application: Context, current: () -> Activity?) {
        context = application
        activity = current
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pick" -> pick(call.argument<String>("initial"), result)
            "granted" -> result.success(context?.contentResolver?.persistedUriPermissions?.filter { it.isReadPermission }?.map { it.uri.toString() } ?: emptyList<String>())
            "list" -> background(result) { list(Uri.parse(call.argument<String>("uri") ?: "")) }
            "read" -> background(result) { read(Uri.parse(call.argument<String>("uri") ?: "")) }
            else -> result.notImplemented()
        }
    }

    private fun pick(initial: String?, result: MethodChannel.Result) {
        val host = activity()
        if (host == null || pending != null) {
            result.success(null)
            return
        }
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
            if (initial != null && Build.VERSION.SDK_INT >= 26) putExtra(DocumentsContract.EXTRA_INITIAL_URI, Uri.parse(initial))
        }
        pending = result
        try {
            host.startActivityForResult(intent, REQUEST)
        } catch (error: Exception) {
            pending = null
            result.success(null)
        }
    }

    fun onResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST) return false
        val result = pending ?: return true
        pending = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return true
        }
        try {
            context?.contentResolver?.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
        } catch (error: SecurityException) {
            result.success(null)
            return true
        }
        result.success(uri.toString())
        return true
    }

    private fun list(tree: Uri): List<Map<String, Any>> {
        val resolver = context?.contentResolver ?: return emptyList()
        val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))
        val columns = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
            DocumentsContract.Document.COLUMN_SIZE,
            DocumentsContract.Document.COLUMN_LAST_MODIFIED,
        )
        val files = ArrayList<Map<String, Any>>()
        resolver.query(children, columns, null, null, null)?.use { cursor ->
            while (cursor.moveToNext()) {
                val name = cursor.getString(1) ?: continue
                val mime = cursor.getString(2) ?: ""
                val image = mime.startsWith("image/") || name.lowercase().let { it.endsWith(".webp") || it.endsWith(".png") || it.endsWith(".gif") }
                if (!image || mime == DocumentsContract.Document.MIME_TYPE_DIR) continue
                files.add(
                    mapOf(
                        "uri" to DocumentsContract.buildDocumentUriUsingTree(tree, cursor.getString(0)).toString(),
                        "name" to name,
                        "size" to cursor.getLong(3),
                        "modified" to cursor.getLong(4),
                    ),
                )
            }
        }
        return files
    }

    private fun read(uri: Uri): ByteArray? {
        val resolver = context?.contentResolver ?: return null
        resolver.openInputStream(uri)?.use { input ->
            val bytes = input.readBytes()
            return if (bytes.size > MAX_BYTES) null else bytes
        }
        return null
    }

    private fun background(result: MethodChannel.Result, work: () -> Any?) {
        worker.execute {
            val value = try {
                work()
            } catch (error: Exception) {
                null
            }
            main.post { result.success(value) }
        }
    }
}
