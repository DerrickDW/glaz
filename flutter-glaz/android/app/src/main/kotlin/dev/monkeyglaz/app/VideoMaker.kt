package dev.monkeyglaz.app

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.Image
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.media.MediaMuxer
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * "glaz/video": an MP4 of the frames of Halo's Video
 * (lib/services/videos.dart), made with Android's own H.264 encoder
 * (MediaCodec) and MediaMuxer, so the APK carries no encoder of its own.
 *
 *   make(frames, times, end, out, rotation)  true once out is written
 *
 * frames: JPEG files; times: when each is shown, microseconds from the
 * start, the last until end. The picture goes in as it came, and the
 * rotation (clockwise degrees) goes in the MP4 as a hint to players, as
 * Exif does for the photos. The work is done on a thread of its own.
 */
class VideoMaker(messenger: BinaryMessenger) : MethodChannel.MethodCallHandler {

    private val main = Handler(Looper.getMainLooper())

    init {
        MethodChannel(messenger, "glaz/video").setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "make" -> {
                val frames = call.argument<List<String>>("frames") ?: emptyList()
                val times = call.argument<List<Number>>("times")
                    ?.map { it.toLong() } ?: emptyList()
                val end = call.argument<Number>("end")?.toLong() ?: 0L
                val out = call.argument<String>("out")
                val rotation = call.argument<Number>("rotation")?.toInt() ?: 0
                if (out == null || frames.isEmpty() || frames.size != times.size) {
                    result.success(false)
                    return
                }
                Thread({
                    val ok = try {
                        make(frames, times, end, out, rotation)
                    } catch (e: Exception) {
                        Log.w(TAG, "make $out", e)
                        false
                    }
                    if (!ok) File(out).delete()
                    main.post { result.success(ok) }
                }, "glaz-video").start()
            }
            else -> result.notImplemented()
        }
    }

    private fun make(
        frames: List<String>,
        times: List<Long>,
        end: Long,
        out: String,
        rotation: Int,
    ): Boolean {
        val size = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(frames[0], size)
        if (size.outWidth <= 0 || size.outHeight <= 0) return false
        // whole macroblocks: some encoders take nothing else
        val width = maxOf(16, size.outWidth / 16 * 16)
        val height = maxOf(16, size.outHeight / 16 * 16)

        val format = MediaFormat.createVideoFormat(MIME, width, height).apply {
            setInteger(
                MediaFormat.KEY_COLOR_FORMAT,
                MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible,
            )
            setInteger(MediaFormat.KEY_BIT_RATE, width * height * 4)
            // a nominal rate for the encoder's budget; each frame keeps its
            // own time
            setInteger(MediaFormat.KEY_FRAME_RATE, 10)
            setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
        }
        val codec = MediaCodec.createEncoderByType(MIME)
        val muxer = MediaMuxer(out, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        muxer.setOrientationHint(((rotation % 360) + 360) % 360)
        val info = MediaCodec.BufferInfo()
        var track = -1
        var samples = 0

        // What the encoder has made, into the MP4; at the end, all of it.
        fun drain(last: Boolean) {
            val giveUp = System.nanoTime() + 10_000_000_000L
            while (true) {
                val i = codec.dequeueOutputBuffer(info, WAIT_US)
                when {
                    i == MediaCodec.INFO_TRY_AGAIN_LATER -> {
                        if (!last || System.nanoTime() > giveUp) return
                    }
                    i == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                        track = muxer.addTrack(codec.outputFormat)
                        muxer.start()
                    }
                    i >= 0 -> {
                        val buf = codec.getOutputBuffer(i)
                        val config = info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0
                        if (buf != null && track >= 0 && info.size > 0 && !config) {
                            buf.position(info.offset)
                            buf.limit(info.offset + info.size)
                            muxer.writeSampleData(track, buf, info)
                            samples++
                        }
                        codec.releaseOutputBuffer(i, false)
                        if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) return
                    }
                }
            }
        }

        // One picture in, at [at]; null: the end of the stream.
        fun feed(picture: Bitmap?, at: Long) {
            val giveUp = System.nanoTime() + 10_000_000_000L
            while (true) {
                val i = codec.dequeueInputBuffer(WAIT_US)
                if (i < 0) {
                    check(System.nanoTime() < giveUp) { "encoder takes no input" }
                    drain(false)
                    continue
                }
                if (picture == null) {
                    codec.queueInputBuffer(i, 0, 0, at, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                    return
                }
                val image = codec.getInputImage(i) ?: error("no input image")
                fill(image, picture)
                codec.queueInputBuffer(i, 0, width * height * 3 / 2, at, 0)
                drain(false)
                return
            }
        }

        try {
            codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            codec.start()
            var shown: Bitmap? = null
            var lastAt = -1L
            for (n in frames.indices) {
                val at = times[n]
                if (at <= lastAt) continue   // one time, one frame
                val picture = decode(frames[n], width, height) ?: continue
                shown?.recycle()
                shown = picture
                feed(picture, at)
                lastAt = at
            }
            val held = shown ?: return false
            // the last frame again at the end, so it is shown until then
            if (end > lastAt) {
                feed(held, end)
                lastAt = end
            }
            held.recycle()
            feed(null, lastAt + 1)
            drain(true)
        } finally {
            try {
                codec.stop()
            } catch (_: IllegalStateException) {
            }
            codec.release()
            if (track >= 0) {
                try {
                    muxer.stop()
                } catch (e: IllegalStateException) {
                    Log.w(TAG, "muxer stop", e)
                    samples = 0
                }
            }
            muxer.release()
        }
        return samples > 0
    }

    /** The JPEG at [path], [width] by [height]; null when it is no JPEG. */
    private fun decode(path: String, width: Int, height: Int): Bitmap? {
        val b = BitmapFactory.decodeFile(path) ?: return null
        if (b.width == width && b.height == height) return b
        val scaled = Bitmap.createScaledBitmap(b, width, height, true)
        if (scaled !== b) b.recycle()
        return scaled
    }

    /** [picture] into the encoder's YUV 4:2:0 [image], BT.601 video range. */
    private fun fill(image: Image, picture: Bitmap) {
        val w = picture.width
        val h = picture.height
        val argb = IntArray(w * h)
        picture.getPixels(argb, 0, w, 0, 0, w, h)
        val (yp, up, vp) = image.planes
        val y = yp.buffer
        val u = up.buffer
        val v = vp.buffer
        for (row in 0 until h) {
            for (col in 0 until w) {
                val c = argb[row * w + col]
                val r = c shr 16 and 0xFF
                val g = c shr 8 and 0xFF
                val b = c and 0xFF
                y.put(
                    row * yp.rowStride + col * yp.pixelStride,
                    (((66 * r + 129 * g + 25 * b + 128) shr 8) + 16).toByte(),
                )
                if (row % 2 == 0 && col % 2 == 0) {
                    val cu = ((-38 * r - 74 * g + 112 * b + 128) shr 8) + 128
                    val cv = ((112 * r - 94 * g - 18 * b + 128) shr 8) + 128
                    u.put((row / 2) * up.rowStride + (col / 2) * up.pixelStride, cu.toByte())
                    v.put((row / 2) * vp.rowStride + (col / 2) * vp.pixelStride, cv.toByte())
                }
            }
        }
    }

    private companion object {
        const val TAG = "GlazVideo"
        const val MIME = MediaFormat.MIMETYPE_VIDEO_AVC
        const val WAIT_US = 10_000L
    }
}
