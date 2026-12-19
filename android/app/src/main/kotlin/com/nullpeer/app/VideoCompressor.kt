package com.nullpeer.app

import android.content.Context
import android.graphics.Bitmap
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.Presentation
import androidx.media3.transformer.Composition
import androidx.media3.transformer.DefaultEncoderFactory
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.EditedMediaItemSequence
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.ProgressHolder
import androidx.media3.transformer.Transformer
import androidx.media3.transformer.VideoEncoderSettings
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.ByteBuffer
import java.util.concurrent.Executors

@androidx.annotation.OptIn(markerClass = [UnstableApi::class])
class VideoCompressor(private val context: Context) {
    private val main = Handler(Looper.getMainLooper())
    private val running = HashMap<String, Transformer>()
    private val answers = HashMap<String, (Boolean) -> Unit>()
    private val holder = ProgressHolder()
    private val encoders = Executors.newFixedThreadPool(3)

    fun handle(call: MethodCall, result: MethodChannel.Result): Boolean {
        when (call.method) {
            "compress" -> compress(call, result)
            "encodeJpeg" -> encodeJpeg(call, result)
            "compressProgress" -> {
                val transformer = running[call.argument<String>("id") ?: ""]
                if (transformer == null) {
                    result.success(null)
                } else {
                    val state = transformer.getProgress(holder)
                    result.success(if (state == Transformer.PROGRESS_STATE_AVAILABLE) holder.progress / 100.0 else null)
                }
            }
            "compressCancel" -> {
                val id = call.argument<String>("id") ?: ""
                running[id]?.cancel()
                answers[id]?.invoke(false)
                result.success(null)
            }
            else -> return false
        }
        return true
    }

    private fun encodeJpeg(call: MethodCall, result: MethodChannel.Result) {
        val rgba = call.argument<ByteArray>("rgba")
        val width = call.argument<Int>("width") ?: 0
        val height = call.argument<Int>("height") ?: 0
        val quality = (call.argument<Int>("quality") ?: 80).coerceIn(1, 100)
        if (rgba == null || width <= 0 || height <= 0 || rgba.size < width * height * 4) {
            result.success(null)
            return
        }
        encoders.execute {
            val encoded = try {
                val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
                try {
                    bitmap.copyPixelsFromBuffer(ByteBuffer.wrap(rgba, 0, width * height * 4))
                    val stream = ByteArrayOutputStream(width * height / 4)
                    if (bitmap.compress(Bitmap.CompressFormat.JPEG, quality, stream)) stream.toByteArray() else null
                } finally {
                    bitmap.recycle()
                }
            } catch (_: Throwable) {
                null
            }
            main.post { result.success(encoded) }
        }
    }

    private fun compress(call: MethodCall, result: MethodChannel.Result) {
        val id = call.argument<String>("id") ?: ""
        val input = call.argument<String>("input") ?: ""
        val output = call.argument<String>("output") ?: ""
        val side = call.argument<Int>("side") ?: 720
        val bitrate = call.argument<Int>("bitrate") ?: 1_600_000
        if (id.isEmpty() || input.isEmpty() || output.isEmpty() || running.containsKey(id)) {
            result.success(false)
            return
        }
        var answered = false
        val answer = { value: Boolean ->
            if (!answered) {
                answered = true
                running.remove(id)
                answers.remove(id)
                if (!value) File(output).delete()
                result.success(value)
            }
        }
        answers[id] = answer
        try {
            val item = EditedMediaItem.Builder(MediaItem.fromUri(Uri.fromFile(File(input))))
                .setEffects(Effects(listOf(), listOf(Presentation.createForShortSide(side))))
                .build()
            val composition = Composition.Builder(EditedMediaItemSequence.Builder(item).build())
                .setHdrMode(Composition.HDR_MODE_TONE_MAP_HDR_TO_SDR_USING_OPEN_GL)
                .build()
            val encoders = DefaultEncoderFactory.Builder(context)
                .setRequestedVideoEncoderSettings(VideoEncoderSettings.Builder().setBitrate(bitrate).build())
                .build()
            val transformer = Transformer.Builder(context)
                .setVideoMimeType(MimeTypes.VIDEO_H264)
                .setAudioMimeType(MimeTypes.AUDIO_AAC)
                .setEncoderFactory(encoders)
                .setLooper(Looper.getMainLooper())
                .addListener(object : Transformer.Listener {
                    override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                        answer(true)
                    }

                    override fun onError(composition: Composition, exportResult: ExportResult, exportException: ExportException) {
                        answer(false)
                    }
                })
                .build()
            running[id] = transformer
            main.post {
                try {
                    transformer.start(composition, output)
                } catch (error: Exception) {
                    answer(false)
                }
            }
        } catch (error: Exception) {
            answer(false)
        }
    }
}
