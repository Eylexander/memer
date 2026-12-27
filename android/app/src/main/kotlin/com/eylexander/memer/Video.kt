package com.eylexander.memer

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Movie
import android.graphics.SurfaceTexture
import android.media.MediaCodec
import android.media.MediaCodec.BUFFER_FLAG_CODEC_CONFIG
import android.media.MediaCodec.BUFFER_FLAG_END_OF_STREAM
import android.media.MediaCodec.BUFFER_FLAG_KEY_FRAME
import android.media.MediaCodec.INFO_OUTPUT_FORMAT_CHANGED
import android.media.MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface
import android.media.MediaCodecInfo.CodecProfileLevel.AACObjectLC
import android.media.MediaCodecList
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.media.MediaMuxer
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.EGLExt
import android.opengl.GLES11Ext.GL_TEXTURE_EXTERNAL_OES
import android.opengl.GLES20.*
import android.opengl.GLUtils
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.view.Surface
import java.io.Closeable
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.Semaphore
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference
import kotlin.concurrent.thread
import kotlin.math.max
import kotlin.math.min

private const val FPS = 30
private const val AVC = MediaFormat.MIMETYPE_VIDEO_AVC
private const val AAC = MediaFormat.MIMETYPE_AUDIO_AAC

/** GIFs are heavy: small and 12.5 images a second, which their clock (1/100 s) can count. */
private const val GIF_DELAY = 8

/**
 * A video in one of the meme's cells. [cell] and [cover] (the whole picture, partly hidden) are left, top, right,
 * bottom as fractions of the page. [colors] is a 4×5 matrix. It plays from [from] to [to] (ms), again and again.
 */
class Clip(m: Map<*, *>) {
    val path = m["path"] as String
    val from = (m["from"] as Int) * 1000L
    val to = (m["to"] as Int) * 1000L
    val flip = m["flip"] as Boolean
    val cell = floats(m["cell"])
    val cover = floats(m["cover"])
    val colors = m["colors"]?.let(::floats)
    val length = to - from

    private fun floats(list: Any?) = FloatArray((list as List<*>).size) { (list[it] as Number).toFloat() }
}

/** What the editor must know: [length] in ms, and whether there is a [sound] this phone can read. */
fun describe(video: File): Map<String, Any> {
    val length = MediaMetadataRetriever().use {
        it.setDataSource(video.path)
        it.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)!!.toInt()
    }
    val extractor = MediaExtractor()
    try {
        extractor.setDataSource(video.path)
        val sound = extractor.open("audio/")
        val readable = sound != null &&
            MediaCodecList(MediaCodecList.REGULAR_CODECS).findDecoderForFormat(sound) != null
        return mapOf("length" to length, "sound" to readable)
    } finally {
        extractor.release()
    }
}

/** The picture that stands for [video] wherever it doesn't play. */
fun still(video: File, to: File) {
    val image = MediaMetadataRetriever().use {
        it.setDataSource(video.path)
        it.getFrameAtTime(0, MediaMetadataRetriever.OPTION_CLOSEST)
    } ?: error("no picture")
    to.outputStream().use { image.compress(Bitmap.CompressFormat.JPEG, 92, it) }
}

/** A GIF becomes a video, so that everything that moves is one. Returns false when [gif] doesn't move. */
@Suppress("DEPRECATION")
fun gifToVideo(gif: ByteArray, to: File): Boolean {
    val movie = Movie.decodeByteArray(gif, 0, gif.size) ?: return false
    val length = movie.duration()
    if (length <= 0 || movie.width() <= 0 || movie.height() <= 0) return false
    // Video keeps less detail in colors than in light: small GIFs are enlarged not to lose any.
    val scale = (720f / max(movie.width(), movie.height())).coerceIn(.5f, 4f)
    val image = Bitmap.createBitmap(
        max(2, (movie.width() * scale).toInt()),
        max(2, (movie.height() * scale).toInt()),
        Bitmap.Config.ARGB_8888,
    )
    val canvas = Canvas(image).apply { scale(scale, scale) }
    encode(to, image.width, image.height, max(1, length * FPS / 1000), null) { frame ->
        canvas.drawColor(Color.WHITE)
        movie.setTime(frame * 1000 / FPS)
        movie.draw(canvas, 0f, 0f)
        draw(image)
    }
    return true
}

/**
 * Writes the finished meme to [out], as an MP4 or a [gif]. [page] is everything that doesn't move, drawn by Flutter,
 * with a hole where each of the [clips] shows. [sound] is the one that is heard.
 */
fun exportVideo(page: Bitmap, clips: List<Clip>, sound: Clip?, gif: Boolean, out: File, progress: (Double) -> Unit) {
    // The longest one gives its length, the others start again meanwhile.
    val length = clips.maxOf { it.length }
    val readers = arrayOfNulls<Reader>(clips.size)
    fun Gl.compose(time: Long) {
        for ((i, clip) in clips.withIndex()) {
            val reader = readers[i] ?: Reader(clip).also { readers[i] = it }
            reader.show(clip.from + time % clip.length)
            draw(reader, clip)
        }
        draw(page)
        progress(time / length.toDouble())
    }
    try {
        if (!gif) {
            val frames = max(1, (length * FPS / 1_000_000).toInt())
            encode(out, page.width, page.height, frames, sound?.let { record(it, length, progress) }) {
                compose(it * 1_000_000L / FPS)
            }
            return
        }
        Gl(null, page.width, page.height).use { gl ->
            Gif(out.outputStream().buffered(), page.width, page.height).use { file ->
                for (frame in 0 until max(1, (length / (GIF_DELAY * 10_000)).toInt())) {
                    gl.compose(frame * GIF_DELAY * 10_000L)
                    file.add(gl.read(), GIF_DELAY)
                }
            }
        }
    } finally {
        readers.forEach { it?.close() }
    }
}

private fun MediaExtractor.open(kind: String): MediaFormat? {
    for (track in 0 until trackCount) {
        val format = getTrackFormat(track)
        if (!format.getString(MediaFormat.KEY_MIME)!!.startsWith(kind)) continue
        selectTrack(track)
        return format
    }
    return null
}

/** Decodes one track. [next] gives its outputs in order, until the end. */
private class Decoder(path: String, kind: String, surface: Surface?) : Closeable {
    private val extractor = MediaExtractor()
    val codec: MediaCodec
    val info = MediaCodec.BufferInfo()
    private var used = false
    private var fed = false
    private var ended = false

    init {
        extractor.setDataSource(path)
        val format = extractor.open(kind) ?: error("no $kind track")
        val transfer = if (format.containsKey(MediaFormat.KEY_COLOR_TRANSFER)) {
            format.getInteger(MediaFormat.KEY_COLOR_TRANSFER)
        } else {
            MediaFormat.COLOR_TRANSFER_SDR_VIDEO
        }
        // HDR videos would look washed out.
        if (Build.VERSION.SDK_INT >= 31 && transfer != MediaFormat.COLOR_TRANSFER_SDR_VIDEO) {
            format.setInteger(MediaFormat.KEY_COLOR_TRANSFER_REQUEST, MediaFormat.COLOR_TRANSFER_SDR_VIDEO)
        }
        codec = MediaCodec.createDecoderByType(format.getString(MediaFormat.KEY_MIME)!!)
        codec.configure(format, surface, null, 0)
        codec.start()
    }

    /** Goes back to the last whole picture before [time]. */
    fun seek(time: Long) {
        // Flushed before its first output, it would forget the setup data it was given to start.
        if (used) codec.flush()
        extractor.seekTo(time, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
        fed = false
        ended = false
    }

    /** The index of the next output, described by [info], or -1 at the end. */
    fun next(): Int {
        var idle = 0
        while (!ended) {
            if (!fed) {
                val i = codec.dequeueInputBuffer(0)
                if (i >= 0) {
                    val size = extractor.readSampleData(codec.getInputBuffer(i)!!, 0)
                    fed = size < 0
                    if (fed) {
                        codec.queueInputBuffer(i, 0, 0, 0, BUFFER_FLAG_END_OF_STREAM)
                    } else {
                        codec.queueInputBuffer(i, 0, size, extractor.sampleTime, 0)
                        extractor.advance()
                    }
                }
            }
            val o = codec.dequeueOutputBuffer(info, 10_000)
            if (o < 0) {
                check(o == INFO_OUTPUT_FORMAT_CHANGED || ++idle < 1000) { "decoder stuck" }
                continue
            }
            used = true
            ended = info.flags and BUFFER_FLAG_END_OF_STREAM != 0
            if (!ended || info.size > 0) return o
            codec.releaseOutputBuffer(o, false)
        }
        return -1
    }

    override fun close() {
        codec.release()
        extractor.release()
    }
}

/** Shows a video's pictures in a [texture]. Must live on the thread of its [Gl]. */
private class Reader(clip: Clip) : Closeable {
    val texture = newTexture(GL_TEXTURE_EXTERNAL_OES)
    val matrix = FloatArray(16)
    private val from = clip.from
    private val arrived = Semaphore(0)
    private val listener = HandlerThread("frames").apply { start() }
    private val target = SurfaceTexture(texture)
    private val surface = Surface(target)
    private val decoder: Decoder
    private var pending = -1
    private var shown = false
    private var last = -1L

    init {
        target.setOnFrameAvailableListener({ arrived.release() }, Handler(listener.looper))
        decoder = Decoder(clip.path, "video/", surface)
        decoder.seek(from)
    }

    /** Brings the picture seen at [time]: the last one that starts before it. */
    fun show(time: Long) {
        if (time < last) {
            decoder.seek(from)
            pending = -1
            shown = false
        }
        last = time
        while (true) {
            if (pending < 0) pending = decoder.next()
            if (pending < 0 || shown && decoder.info.presentationTimeUs > time) return
            decoder.codec.releaseOutputBuffer(pending, true)
            pending = -1
            check(arrived.tryAcquire(5, TimeUnit.SECONDS)) { "picture lost" }
            target.updateTexImage()
            target.getTransformMatrix(matrix)
            shown = true
        }
    }

    override fun close() {
        decoder.close()
        surface.release()
        target.release()
        listener.quit()
    }
}

private fun newTexture(kind: Int): Int {
    val id = IntArray(1)
    glGenTextures(1, id, 0)
    glBindTexture(kind, id[0])
    glTexParameteri(kind, GL_TEXTURE_MIN_FILTER, GL_LINEAR)
    glTexParameteri(kind, GL_TEXTURE_MAG_FILTER, GL_LINEAR)
    glTexParameteri(kind, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE)
    glTexParameteri(kind, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE)
    return id[0]
}

/** Draws with the GPU, to [surface] or in memory. Belongs to the thread that creates it. */
private class Gl(surface: Surface?, private val width: Int, private val height: Int) : Closeable {
    private val display = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
    private val context: android.opengl.EGLContext
    private val target: android.opengl.EGLSurface
    private val video: Int
    private val image: Int
    private var bitmap = 0
    private var uploaded: Bitmap? = null
    private var generation = -1
    private val corners = ByteBuffer.allocateDirect(32).order(ByteOrder.nativeOrder()).asFloatBuffer()
        .apply { put(floatArrayOf(0f, 0f, 1f, 0f, 0f, 1f, 1f, 1f)).rewind() }

    init {
        EGL14.eglInitialize(display, IntArray(1), 0, IntArray(1), 0)
        val configs = arrayOfNulls<EGLConfig>(1)
        val found = IntArray(1)
        EGL14.eglChooseConfig(
            display,
            intArrayOf(
                EGL14.EGL_RED_SIZE, 8, EGL14.EGL_GREEN_SIZE, 8, EGL14.EGL_BLUE_SIZE, 8, EGL14.EGL_ALPHA_SIZE, 8,
                EGL14.EGL_RENDERABLE_TYPE, EGL14.EGL_OPENGL_ES2_BIT,
                if (surface == null) EGL14.EGL_SURFACE_TYPE else EGLExt.EGL_RECORDABLE_ANDROID,
                if (surface == null) EGL14.EGL_PBUFFER_BIT else 1,
                EGL14.EGL_NONE,
            ),
            0, configs, 0, 1, found, 0,
        )
        check(found[0] > 0) { "no EGL config" }
        context = EGL14.eglCreateContext(
            display, configs[0], EGL14.EGL_NO_CONTEXT,
            intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 2, EGL14.EGL_NONE), 0,
        )
        target = if (surface == null) {
            val size = intArrayOf(EGL14.EGL_WIDTH, width, EGL14.EGL_HEIGHT, height, EGL14.EGL_NONE)
            EGL14.eglCreatePbufferSurface(display, configs[0], size, 0)
        } else {
            EGL14.eglCreateWindowSurface(display, configs[0], surface, intArrayOf(EGL14.EGL_NONE), 0)
        }
        check(EGL14.eglMakeCurrent(display, target, target, context)) { "EGL error ${EGL14.eglGetError()}" }
        video = program(
            """#extension GL_OES_EGL_image_external : require
            precision highp float;
            uniform samplerExternalOES picture;
            uniform vec4 colors[3];
            varying vec2 uv;
            void main() {
                vec4 c = vec4(texture2D(picture, uv).rgb, 1.0);
                gl_FragColor = vec4(dot(colors[0], c), dot(colors[1], c), dot(colors[2], c), 1.0);
            }""",
        )
        image = program(
            """precision highp float;
            uniform sampler2D picture;
            varying vec2 uv;
            void main() { gl_FragColor = texture2D(picture, uv); }""",
        )
        glEnableVertexAttribArray(0)
        glVertexAttribPointer(0, 2, GL_FLOAT, false, 0, corners)
        // Colors come already multiplied by their opacity.
        glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA)
        glViewport(0, 0, width, height)
    }

    private fun program(fragment: String): Int {
        val vertex = """
            attribute vec2 at;
            uniform vec4 box;
            uniform mat4 matrix;
            varying vec2 uv;
            void main() {
                vec2 page = box.xy + at * box.zw;
                gl_Position = vec4(page.x * 2.0 - 1.0, 1.0 - page.y * 2.0, 0.0, 1.0);
                uv = (matrix * vec4(at.x, 1.0 - at.y, 0.0, 1.0)).xy;
            }"""
        val program = glCreateProgram()
        for ((kind, source) in listOf(GL_VERTEX_SHADER to vertex, GL_FRAGMENT_SHADER to fragment)) {
            val shader = glCreateShader(kind)
            glShaderSource(shader, source)
            glCompileShader(shader)
            glAttachShader(program, shader)
        }
        glBindAttribLocation(program, 0, "at")
        glLinkProgram(program)
        val linked = IntArray(1)
        glGetProgramiv(program, GL_LINK_STATUS, linked, 0)
        check(linked[0] == GL_TRUE) { glGetProgramInfoLog(program) }
        return program
    }

    private fun quad(program: Int, box: FloatArray, matrix: FloatArray) {
        glUniform4fv(glGetUniformLocation(program, "box"), 1, box, 0)
        glUniformMatrix4fv(glGetUniformLocation(program, "matrix"), 1, false, matrix, 0)
        glDrawArrays(GL_TRIANGLE_STRIP, 0, 4)
    }

    /** The current picture of [reader], a little beyond its cell: the page drawn above has the exact, smooth edge. */
    fun draw(reader: Reader, clip: Clip) {
        val left = (clip.cell[0] * width).toInt() - 1
        val top = (clip.cell[1] * height).toInt() - 1
        val right = (clip.cell[2] * width).toInt() + 2
        val bottom = (clip.cell[3] * height).toInt() + 2
        glDisable(GL_BLEND)
        glEnable(GL_SCISSOR_TEST)
        glScissor(left, height - bottom, right - left, bottom - top)
        glUseProgram(video)
        glBindTexture(GL_TEXTURE_EXTERNAL_OES, reader.texture)
        val m = clip.colors ?: FloatArray(20) { if (it % 6 == 0) 1f else 0f }
        val rows = FloatArray(12) { m[it / 4 * 5 + if (it % 4 == 3) 4 else it % 4] / if (it % 4 == 3) 255f else 1f }
        glUniform4fv(glGetUniformLocation(video, "colors"), 3, rows, 0)
        val (l, t, r, b) = clip.cover
        // Mirrored: drawn from right to left.
        quad(video, if (clip.flip) floatArrayOf(r, t, l - r, b - t) else floatArrayOf(l, t, r - l, b - t), reader.matrix)
        glDisable(GL_SCISSOR_TEST)
    }

    /** [picture] over the whole page. */
    fun draw(picture: Bitmap) {
        glEnable(GL_BLEND)
        glUseProgram(image)
        if (bitmap == 0) bitmap = newTexture(GL_TEXTURE_2D)
        glBindTexture(GL_TEXTURE_2D, bitmap)
        if (uploaded !== picture || generation != picture.generationId) {
            GLUtils.texImage2D(GL_TEXTURE_2D, 0, picture, 0)
            uploaded = picture
            generation = picture.generationId
        }
        quad(image, floatArrayOf(0f, 0f, 1f, 1f), TOP_FIRST)
    }

    /** Sends what was drawn as the picture seen at [time] (µs). */
    fun send(time: Long) {
        EGLExt.eglPresentationTimeANDROID(display, target, time * 1000)
        check(EGL14.eglSwapBuffers(display, target)) { "EGL error ${EGL14.eglGetError()}" }
    }

    /** What was drawn, as 0xRRGGBB from the top. */
    fun read(): IntArray {
        val bytes = ByteBuffer.allocateDirect(width * height * 4).order(ByteOrder.BIG_ENDIAN)
        glReadPixels(0, 0, width, height, GL_RGBA, GL_UNSIGNED_BYTE, bytes)
        return IntArray(width * height) {
            bytes.getInt(((height - 1 - it / width) * width + it % width) * 4) ushr 8
        }
    }

    override fun close() {
        EGL14.eglMakeCurrent(display, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_CONTEXT)
        EGL14.eglDestroySurface(display, target)
        EGL14.eglDestroyContext(display, context)
        EGL14.eglReleaseThread()
    }

    private companion object {
        /** Bitmaps start with their top row, videos with the bottom one. */
        val TOP_FIRST = floatArrayOf(1f, 0f, 0f, 0f, 0f, -1f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 1f, 0f, 1f)
    }
}

/** Encodes [frames] pictures drawn by [draw] into [out], with [sound]. */
private fun encode(out: File, width: Int, height: Int, frames: Int, sound: Sound?, draw: Gl.(Int) -> Unit) {
    val codec = MediaCodec.createEncoderByType(AVC)
    val able = codec.codecInfo.getCapabilitiesForType(AVC).videoCapabilities
    var w = width
    var h = height
    fun align() {
        w = max(able.widthAlignment, w / able.widthAlignment * able.widthAlignment)
        h = max(able.heightAlignment, h / able.heightAlignment * able.heightAlignment)
    }
    align()
    while (!able.isSizeSupported(w, h) && min(w, h) > 64) {
        w = w * 3 / 4
        h = h * 3 / 4
        align()
    }
    val muxer = MediaMuxer(out.path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
    val failure = AtomicReference<Throwable>()
    val stop = AtomicBoolean()
    var writer: Thread? = null
    var surface: Surface? = null
    try {
        codec.configure(
            MediaFormat.createVideoFormat(AVC, w, h).apply {
                setInteger(MediaFormat.KEY_COLOR_FORMAT, COLOR_FormatSurface)
                setInteger(MediaFormat.KEY_BIT_RATE, able.bitrateRange.clamp(max(1_000_000, w * h * FPS * 15 / 100)))
                setInteger(MediaFormat.KEY_FRAME_RATE, FPS)
                setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
                setInteger(MediaFormat.KEY_COLOR_STANDARD, MediaFormat.COLOR_STANDARD_BT709)
                setInteger(MediaFormat.KEY_COLOR_RANGE, MediaFormat.COLOR_RANGE_LIMITED)
                setInteger(MediaFormat.KEY_COLOR_TRANSFER, MediaFormat.COLOR_TRANSFER_SDR_VIDEO)
            },
            null, null, MediaCodec.CONFIGURE_FLAG_ENCODE,
        )
        surface = codec.createInputSurface()
        codec.start()
        writer = thread {
            // Even once writing failed, the encoder must be emptied, or sending it pictures would block forever.
            val info = MediaCodec.BufferInfo()
            var track = -1
            var heard = -1
            while (!stop.get()) {
                val o = codec.dequeueOutputBuffer(info, 10_000)
                try {
                    if (o == INFO_OUTPUT_FORMAT_CHANGED) {
                        track = muxer.addTrack(codec.outputFormat)
                        if (sound != null) heard = muxer.addTrack(sound.format)
                        muxer.start()
                    }
                    if (o < 0) continue
                    val end = info.flags and BUFFER_FLAG_END_OF_STREAM != 0
                    if (failure.get() == null) {
                        if (info.size > 0 && info.flags and BUFFER_FLAG_CODEC_CONFIG == 0) {
                            muxer.writeSampleData(track, codec.getOutputBuffer(o)!!, info)
                        }
                        sound?.write(muxer, heard, if (end) Long.MAX_VALUE else info.presentationTimeUs)
                    }
                } catch (e: Exception) {
                    failure.compareAndSet(null, e)
                }
                codec.releaseOutputBuffer(o, false)
                if (info.flags and BUFFER_FLAG_END_OF_STREAM != 0) break
            }
        }
        Gl(surface, w, h).use { gl ->
            for (frame in 0 until frames) {
                failure.get()?.let { throw it }
                gl.draw(frame)
                gl.send(frame * 1_000_000L / FPS)
            }
        }
        codec.signalEndOfInputStream()
        writer.join()
        failure.get()?.let { throw it }
        muxer.stop()
    } finally {
        stop.set(true)
        writer?.join()
        codec.release()
        surface?.release()
        runCatching { muxer.release() }
    }
}

/** Sound ready to be written along with the pictures. */
private class Sound(val format: MediaFormat, private val packets: List<Pair<Long, ByteArray>>) {
    private var next = 0

    fun write(muxer: MediaMuxer, track: Int, until: Long) {
        while (next < packets.size && packets[next].first <= until) {
            val (time, bytes) = packets[next++]
            val info = MediaCodec.BufferInfo().apply { set(0, bytes.size, time, BUFFER_FLAG_KEY_FRAME) }
            muxer.writeSampleData(track, ByteBuffer.wrap(bytes), info)
        }
    }
}

/** The sound of [clip], repeated during [length] µs like its pictures. */
private fun record(clip: Clip, length: Long, progress: (Double) -> Unit): Sound? {
    Decoder(clip.path, "audio/", null).use { decoder ->
        var voice: Voice? = null
        try {
            var start = 0L
            while (start < length) {
                val end = min(length, start + clip.length)
                decoder.seek(clip.from)
                while (true) {
                    val o = decoder.next()
                    if (o < 0) break
                    val format = decoder.codec.getOutputFormat(o)
                    val to = voice ?: Voice(
                        format.getInteger(MediaFormat.KEY_SAMPLE_RATE),
                        format.getInteger(MediaFormat.KEY_CHANNEL_COUNT),
                    ).also { voice = it }
                    val full = to.say(
                        decoder.codec.getOutputBuffer(o)!!,
                        decoder.info,
                        start + decoder.info.presentationTimeUs - clip.from,
                        start, end,
                    )
                    decoder.codec.releaseOutputBuffer(o, false)
                    if (full) break
                }
                // The sound may stop before the pictures.
                (voice ?: return null).silence(end)
                start = end
                progress(0.0)
            }
            return voice?.finish()
        } finally {
            voice?.close()
        }
    }
}

/** Encodes sound of [rate] samples a second. Beyond two [channels], keeps the first two. */
private class Voice(private val rate: Int, private val channels: Int) : Closeable {
    private val kept = min(2, channels)
    private val codec = MediaCodec.createEncoderByType(AAC)
    private val info = MediaCodec.BufferInfo()
    private val packets = mutableListOf<Pair<Long, ByteArray>>()
    private lateinit var format: MediaFormat
    private var written = 0L

    init {
        codec.configure(
            MediaFormat.createAudioFormat(AAC, rate, kept).apply {
                setInteger(MediaFormat.KEY_AAC_PROFILE, AACObjectLC)
                setInteger(MediaFormat.KEY_BIT_RATE, 80_000 * kept)
            },
            null, null, MediaCodec.CONFIGURE_FLAG_ENCODE,
        )
        codec.start()
    }

    private fun samples(time: Long) = time * rate / 1_000_000

    /** Adds the part of [pcm] (16-bit, heard at [time]) between [start] and [end]. Returns true once at the [end]. */
    fun say(pcm: ByteBuffer, info: MediaCodec.BufferInfo, time: Long, start: Long, end: Long): Boolean {
        val frame = channels * 2
        val count = info.size / frame
        val skip = (samples(start) - samples(time)).coerceIn(0, count.toLong()).toInt()
        // A gap in the video's own sound, or a track that starts late. Not mere rounding, which would crackle.
        if (skip < count && samples(time) - written > rate / 50) silence(min(end, time))
        val room = min((count - skip).toLong(), samples(end) - written).toInt()
        if (room <= 0) return written >= samples(end)
        val bytes = ByteArray(room * kept * 2)
        for (i in 0 until room) {
            pcm.position(info.offset + (skip + i) * frame)
            pcm.get(bytes, i * kept * 2, kept * 2)
        }
        push(bytes)
        return written >= samples(end)
    }

    fun silence(until: Long) {
        while (written < samples(until)) push(ByteArray(min(4096, samples(until) - written).toInt() * kept * 2))
    }

    private fun push(bytes: ByteArray) {
        var at = 0
        while (at < bytes.size) {
            val i = codec.dequeueInputBuffer(10_000)
            if (i >= 0) {
                val buffer = codec.getInputBuffer(i)!!
                val size = min(buffer.remaining() / (kept * 2) * kept * 2, bytes.size - at)
                buffer.put(bytes, at, size)
                codec.queueInputBuffer(i, 0, size, written * 1_000_000 / rate, 0)
                at += size
                written += size / (kept * 2)
            }
            drain(false)
        }
    }

    private fun drain(end: Boolean) {
        while (true) {
            val o = codec.dequeueOutputBuffer(info, if (end) 1_000_000 else 0)
            if (o == INFO_OUTPUT_FORMAT_CHANGED) format = codec.outputFormat
            if (o < 0) {
                if (o == MediaCodec.INFO_TRY_AGAIN_LATER) return check(!end) { "encoder stuck" }
                continue
            }
            if (info.size > 0 && info.flags and BUFFER_FLAG_CODEC_CONFIG == 0) {
                val bytes = ByteArray(info.size)
                codec.getOutputBuffer(o)!!.apply { position(info.offset) }.get(bytes)
                packets += info.presentationTimeUs to bytes
            }
            codec.releaseOutputBuffer(o, false)
            if (info.flags and BUFFER_FLAG_END_OF_STREAM != 0) return
        }
    }

    fun finish(): Sound {
        var i: Int
        do {
            drain(false)
            i = codec.dequeueInputBuffer(10_000)
        } while (i < 0)
        codec.queueInputBuffer(i, 0, 0, written * 1_000_000 / rate, BUFFER_FLAG_END_OF_STREAM)
        drain(true)
        return Sound(format, packets)
    }

    override fun close() = codec.release()
}
