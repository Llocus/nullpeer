package com.nullpeer.app

import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors

class VideoProbe(context: android.content.Context) : MethodChannel.MethodCallHandler {
    private val compressor = VideoCompressor(context)
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (compressor.handle(call, result)) return
        if (call.method == "frames") {
            frames(call, result)
            return
        }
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

    private fun frames(call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<String>("path")
        val start = call.argument<Number>("startMs")?.toLong() ?: 0L
        val length = call.argument<Number>("lengthMs")?.toLong() ?: 0L
        val fps = (call.argument<Int>("fps") ?: 10).coerceIn(1, 30)
        val side = (call.argument<Int>("side") ?: 320).coerceIn(16, 1024)
        if (path.isNullOrEmpty() || length <= 0L) {
            result.success(null)
            return
        }
        worker.execute {
            val frames = try {
                grab(path, start, length, fps, side)
            } catch (error: Exception) {
                null
            }
            main.post { result.success(frames) }
        }
    }

    private fun grab(path: String, start: Long, length: Long, fps: Int, side: Int): List<ByteArray> {
        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(path)
            val count = maxOf(1, (length * fps / 1000L).toInt()).coerceAtMost(180)
            val frames = ArrayList<ByteArray>(count)
            for (index in 0 until count) {
                val at = (start + index * 1000L / fps) * 1000L
                val frame = if (Build.VERSION.SDK_INT >= 27) {
                    retriever.getScaledFrameAtTime(at, MediaMetadataRetriever.OPTION_CLOSEST, side, side)
                } else {
                    retriever.getFrameAtTime(at, MediaMetadataRetriever.OPTION_CLOSEST)
                } ?: continue
                val scale = minOf(1f, side.toFloat() / maxOf(frame.width, frame.height))
                val scaled = Bitmap.createScaledBitmap(frame, maxOf(1, (frame.width * scale).toInt()), maxOf(1, (frame.height * scale).toInt()), true)
                val out = ByteArrayOutputStream()
                scaled.compress(Bitmap.CompressFormat.JPEG, 90, out)
                frames.add(out.toByteArray())
                if (scaled !== frame) scaled.recycle()
                frame.recycle()
            }
            return frames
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
