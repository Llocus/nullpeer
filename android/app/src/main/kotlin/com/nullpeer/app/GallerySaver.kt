package com.nullpeer.app

import android.Manifest
import android.app.Activity
import android.content.ContentValues
import android.content.Context
import android.content.pm.PackageManager
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

class GallerySaver(private val context: Context, private val activity: () -> Activity?) : MethodChannel.MethodCallHandler {
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "save") {
            result.notImplemented()
            return
        }
        val source = File(call.argument<String>("path") ?: "")
        val name = call.argument<String>("name") ?: ""
        val mime = call.argument<String>("mime") ?: ""
        val takenAt = call.argument<Number>("takenAt")?.toLong() ?: System.currentTimeMillis()
        val video = mime.startsWith("video/")
        if (name.isEmpty() || name.contains('/') || !(video || mime.startsWith("image/"))) {
            result.success(false)
            return
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q && !allowed()) {
            activity()?.requestPermissions(arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE), REQUEST)
            result.success(false)
            return
        }
        worker.execute {
            val saved = try {
                source.isFile && if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    insert(source, name, mime, video, takenAt)
                } else {
                    copy(source, name, mime, video, takenAt)
                }
            } catch (error: Exception) {
                false
            }
            main.post { result.success(saved) }
        }
    }

    private fun allowed() =
        context.checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED

    private fun folder(video: Boolean) = if (video) Environment.DIRECTORY_MOVIES else Environment.DIRECTORY_PICTURES

    private fun insert(source: File, name: String, mime: String, video: Boolean, takenAt: Long): Boolean {
        val resolver = context.contentResolver
        val collection: Uri = if (video) {
            MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        } else {
            MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        }
        val path = "${folder(video)}/$ALBUM/"
        val known = resolver.query(
            collection,
            arrayOf(MediaStore.MediaColumns._ID),
            "${MediaStore.MediaColumns.DISPLAY_NAME} = ? AND ${MediaStore.MediaColumns.RELATIVE_PATH} = ?",
            arrayOf(name, path),
            null,
        )?.use { it.count > 0 } ?: false
        if (known) return true
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.MIME_TYPE, mime)
            put(MediaStore.MediaColumns.RELATIVE_PATH, path)
            put(MediaStore.MediaColumns.DATE_TAKEN, takenAt)
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val item = resolver.insert(collection, values) ?: return false
        try {
            val output = resolver.openOutputStream(item) ?: throw IllegalStateException("no output")
            output.use { target -> source.inputStream().use { it.copyTo(target, 1 shl 16) } }
            resolver.update(item, ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }, null, null)
            return true
        } catch (error: Exception) {
            resolver.delete(item, null, null)
            return false
        }
    }

    @Suppress("DEPRECATION")
    private fun copy(source: File, name: String, mime: String, video: Boolean, takenAt: Long): Boolean {
        val directory = File(Environment.getExternalStoragePublicDirectory(folder(video)), ALBUM)
        directory.mkdirs()
        val target = File(directory, name)
        if (target.exists()) return true
        try {
            source.copyTo(target)
        } catch (error: Exception) {
            target.delete()
            return false
        }
        target.setLastModified(takenAt)
        MediaScannerConnection.scanFile(context, arrayOf(target.path), arrayOf(mime), null)
        return true
    }

    companion object {
        private const val ALBUM = "NullPeer"
        private const val REQUEST = 7301
    }
}
