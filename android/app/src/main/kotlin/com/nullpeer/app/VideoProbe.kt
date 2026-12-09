package com.nullpeer.app

import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors

class VideoProbe : MethodChannel.MethodCallHandler {
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "probe") {
            result.notImplemented()
            return
        }
        val path = call.argument<String>("path")
        val side = call.argument<Int>("side") ?: 320
        val limit = call.argument<Int>("limit") ?: 24_000
        if (path.isNullOrEmpty()) {
            result.success(null)
            return
        }
        worker.execute {
            val info = try {
                probe(path, side, limit)
            } catch (error: Exception) {
                null
            }
            main.post { result.success(info) }
        }
    }

    private fun probe(path: String, side: Int, limit: Int): Map<String, Any>? {
        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(path)
            val duration = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L
            val rawWidth = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: 0
            val rawHeight = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: 0
            val rotation = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull() ?: 0
            val turned = rotation == 90 || rotation == 270
            val width = if (turned) rawHeight else rawWidth
            val height = if (turned) rawWidth else rawHeight
            val at = minOf(duration / 10, 1_000L) * 1_000L
            val frame = retriever.getFrameAtTime(at, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
            val result = mutableMapOf<String, Any>("durationMs" to duration, "width" to width, "height" to height)
            if (frame != null) {
                encode(frame, side, limit)?.let { result["jpeg"] = it }
                frame.recycle()
            }
            return result
        } finally {
            retriever.release()
        }
    }

    private fun encode(frame: Bitmap, side: Int, limit: Int): ByteArray? {
        val scale = minOf(1f, side.toFloat() / maxOf(frame.width, frame.height))
        val scaled = Bitmap.createScaledBitmap(frame, maxOf(1, (frame.width * scale).toInt()), maxOf(1, (frame.height * scale).toInt()), true)
        try {
            for (quality in intArrayOf(75, 60, 45, 30)) {
                val out = ByteArrayOutputStream()
                scaled.compress(Bitmap.CompressFormat.JPEG, quality, out)
                if (out.size() <= limit) return out.toByteArray()
            }
            return null
        } finally {
            if (scaled !== frame) scaled.recycle()
        }
    }
}
