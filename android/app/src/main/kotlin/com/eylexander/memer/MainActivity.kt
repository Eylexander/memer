package com.eylexander.memer

import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ContentValues
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.util.Log
import android.view.WindowManager
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry
import java.io.DataInputStream
import java.io.File
import java.nio.ByteBuffer
import java.util.UUID
import java.util.concurrent.CancellationException
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.concurrent.thread
import kotlin.math.max

/** Everything Flutter can't do by itself: pick, shoot, receive, play, save and share pictures. */
class MainActivity : FlutterActivity() {
    private lateinit var channel: MethodChannel
    private var picking: MethodChannel.Result? = null
    private var limit = 1
    private var videos = false
    private lateinit var textures: TextureRegistry
    private val players = mutableMapOf<Long, Player>()
    private val cancelled = AtomicBoolean()
    private val photos by lazy { File(filesDir, "photos").apply { mkdirs() } }
    private val shared by lazy { File(cacheDir, "shared").apply { mkdirs() } }
    private val shot by lazy { File(shared, "camera.jpg") }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        textures = flutterEngine.renderer
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "memer/app")
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "dir" -> result.success(filesDir.path)
                "version" -> result.success(packageManager.getPackageInfo(packageName, 0).versionName)
                "pick" -> pick(call.argument<Int>("max")!!, call.argument<Boolean>("video")!!, result)
                "camera" -> camera(result)
                "import" -> background(result) {
                    val file = File(call.arguments as String)
                    import(Uri.fromFile(file), false).also { file.delete() }
                }
                "takeShared" -> takeShared(result)
                "export" -> background(result) { export(call) }
                "exportVideo" -> exportVideo(call, result)
                "cancel" -> {
                    cancelled.set(true)
                    result.success(null)
                }
                "share" -> share(call.arguments as String, result)
                "describe" -> background(result) { describe(File(call.arguments as String)) }
                "play" -> play(call.arguments as String, result)
                "tune" -> {
                    players[id(call)]?.set(call.argument("from")!!, call.argument("to")!!, call.argument("sound")!!)
                    result.success(null)
                }
                "seek" -> {
                    players[id(call)]?.hold(true)
                    players[id(call)]?.seek(call.argument("time")!!)
                    result.success(null)
                }
                "resume" -> {
                    players[id(call)]?.hold(false)
                    result.success(null)
                }
                "stop" -> {
                    players.remove(id(call))?.close()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun id(call: MethodCall) = call.argument<Number>("id")!!.toLong()

    private fun play(path: String, result: MethodChannel.Result) {
        var player: Player? = null
        player = Player(path, textures.createSurfaceProducer()) { turns ->
            val id = player!!.id
            if (turns == null) {
                players.remove(id)?.close()
                result.error("failed", "unplayable", null)
            } else {
                result.success(mapOf("id" to id, "turns" to turns))
            }
        }
        players[player.id] = player
    }

    override fun onPause() {
        super.onPause()
        players.values.forEach { it.hold(true) }
    }

    override fun onResume() {
        super.onResume()
        players.values.forEach { it.hold(false) }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        players.values.forEach { it.close() }
        players.clear()
        cancelled.set(true)
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private fun background(result: MethodChannel.Result, work: () -> Any?) {
        thread {
            val done = runCatching(work)
            runOnUiThread {
                done.fold({ result.success(it) }, { fail(result, it) })
            }
        }
    }

    private fun fail(result: MethodChannel.Result, why: Throwable) {
        Log.e("Memer", "Failed", why)
        result.error("failed", why.message, null)
    }

    private fun pick(max: Int, video: Boolean, result: MethodChannel.Result) {
        val intent = if (Build.VERSION.SDK_INT >= 33) {
            Intent(MediaStore.ACTION_PICK_IMAGES).apply {
                // The extra refuses 1: leaving it out means a single picture.
                if (max > 1) putExtra(MediaStore.EXTRA_PICK_IMAGES_MAX, max)
            }
        } else {
            Intent(Intent.ACTION_GET_CONTENT).addCategory(Intent.CATEGORY_OPENABLE)
                .putExtra(Intent.EXTRA_ALLOW_MULTIPLE, max > 1)
        }
        videos = video
        when {
            !video -> intent.type = "image/*"
            // The photo picker offers both when nothing is asked.
            Build.VERSION.SDK_INT < 33 ->
                intent.setType("*/*").putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("image/*", "video/*"))
        }
        start(intent, PICK, max, result)
    }

    private fun camera(result: MethodChannel.Result) {
        shot.delete()
        val target = provide(shot)
        val intent = Intent(MediaStore.ACTION_IMAGE_CAPTURE).putExtra(MediaStore.EXTRA_OUTPUT, target)
            .addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
        intent.clipData = ClipData.newRawUri(null, target)
        start(intent, CAMERA, 1, result)
    }

    private fun start(intent: Intent, code: Int, max: Int, result: MethodChannel.Result) {
        picking?.success(emptyList<String>())
        picking = result
        limit = max
        try {
            startActivityForResult(intent, code)
        } catch (e: ActivityNotFoundException) {
            picking = null
            result.error("missing", e.message, null)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != PICK && requestCode != CAMERA) {
            @Suppress("DEPRECATION")
            return super.onActivityResult(requestCode, resultCode, data)
        }
        val result = picking ?: return
        picking = null
        val uris = when {
            resultCode != RESULT_OK -> emptyList()
            requestCode == CAMERA -> listOf(Uri.fromFile(shot))
            else -> data?.clipData?.let { clip -> List(clip.itemCount) { clip.getItemAt(it).uri } }
                ?: listOfNotNull(data?.data)
        }
        // Copying a long video takes a few seconds.
        if (videos && uris.isNotEmpty()) channel.invokeMethod("opening", null)
        background(result) {
            uris.take(limit).map { import(it, videos) }.also {
                runOnUiThread { channel.invokeMethod("opened", null) }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        channel.invokeMethod("shared", null)
    }

    /** The pictures another app sent, once: the intent is then forgotten. */
    private fun takeShared(result: MethodChannel.Result) {
        val uris = when (intent?.action) {
            Intent.ACTION_SEND, Intent.ACTION_SEND_MULTIPLE ->
                // Reopening from the recent apps replays the old intent.
                if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) emptyList() else streams(intent)
            else -> emptyList()
        }
        intent = Intent(Intent.ACTION_MAIN)
        // Only content: a file:// address could point another app's request at our own private files.
        background(result) { uris.filter { it.scheme == "content" }.take(9).map { import(it, true) } }
    }

    @Suppress("DEPRECATION")
    private fun streams(intent: Intent): List<Uri> =
        if (intent.action == Intent.ACTION_SEND) listOfNotNull(intent.getParcelableExtra(Intent.EXTRA_STREAM))
        else intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM).orEmpty()

    /**
     * Copies a picture into the app, upright and at most 2048 px, so memes outlive the original. With [video], what
     * moves is kept as an MP4, next to a still picture of it (same name + ".jpg").
     */
    private fun import(uri: Uri, video: Boolean): String {
        if (video && uri.scheme == "content") {
            val file = File(photos, UUID.randomUUID().toString() + ".mp4")
            val poster = File(file.path + ".jpg")
            try {
                if (copyMoving(uri, file)) {
                    still(file, poster)
                    return file.path
                }
            } catch (e: Exception) {
                file.delete()
                poster.delete()
                throw e
            }
        }
        val source = if (uri.scheme == "file") ImageDecoder.createSource(File(uri.path!!))
        else ImageDecoder.createSource(contentResolver, uri)
        val bitmap = ImageDecoder.decodeBitmap(source) { decoder, info, _ ->
            decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
            val scale = 2048f / max(info.size.width, info.size.height)
            if (scale < 1) {
                decoder.setTargetSize(
                    max(1, (info.size.width * scale).toInt()),
                    max(1, (info.size.height * scale).toInt()),
                )
            }
        }
        val alpha = bitmap.hasAlpha()
        val file = File(photos, UUID.randomUUID().toString() + if (alpha) ".png" else ".jpg")
        file.outputStream().use {
            bitmap.compress(if (alpha) Bitmap.CompressFormat.PNG else Bitmap.CompressFormat.JPEG, 95, it)
        }
        bitmap.recycle()
        return file.path
    }

    /** Copies the video, or the GIF turned into one, at [uri]. Returns false when it's a still picture. */
    private fun copyMoving(uri: Uri, file: File): Boolean {
        val input = contentResolver.openInputStream(uri) ?: error("unreadable")
        if (contentResolver.getType(uri)?.startsWith("video/") == true) {
            input.use { from -> file.outputStream().use { from.copyTo(it, 1 shl 16) } }
            return true
        }
        val gif = input.use {
            val start = ByteArray(4)
            // Its first bytes say it better than what the other app claims.
            DataInputStream(it).readFully(start)
            if (String(start, Charsets.ISO_8859_1) == "GIF8") start + it.readBytes() else null
        }
        return gif != null && gifToVideo(gif, file)
    }

    /** The raw pixels drawn by Flutter. */
    private fun bitmap(call: MethodCall): Bitmap {
        val bitmap = Bitmap.createBitmap(
            call.argument<Int>("width")!!, call.argument<Int>("height")!!, Bitmap.Config.ARGB_8888,
        )
        bitmap.copyPixelsFromBuffer(ByteBuffer.wrap(call.argument<ByteArray>("pixels")!!))
        return bitmap
    }

    /** An empty place for a file made to be shared, or to be moved to the gallery. */
    private fun fresh(extension: String): File {
        shared.listFiles()?.forEach { it.delete() }
        return File(shared, "memer-${System.currentTimeMillis()}.$extension")
    }

    /** Writes a picture as a JPEG, to [path], the gallery or a file to share. */
    private fun export(call: MethodCall): String {
        val file = call.argument<String>("path")?.let(::File) ?: fresh("jpg")
        file.outputStream().use { check(bitmap(call).compress(Bitmap.CompressFormat.JPEG, 95, it)) }
        return if (call.argument<Boolean>("gallery") == true) toGallery(file) else file.path
    }

    /** Writes a meme that moves. Answers null when it was cancelled. */
    private fun exportVideo(call: MethodCall, result: MethodChannel.Result) {
        cancelled.set(false)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        val gif = call.argument<Boolean>("gif")!!
        val clips = call.argument<List<Map<*, *>>>("clips")!!.map(::Clip)
        val sound = call.argument<Int>("sound")?.let(clips::get)
        thread {
            var file: File? = null
            var told = 0L
            val done = runCatching {
                file = fresh(if (gif) "gif" else "mp4")
                exportVideo(bitmap(call), clips, sound, gif, file) { progress ->
                    if (cancelled.get()) throw CancellationException()
                    if (System.nanoTime() - told > 100_000_000) {
                        told = System.nanoTime()
                        runOnUiThread { channel.invokeMethod("progress", progress) }
                    }
                }
                if (call.argument<Boolean>("gallery") == true) toGallery(file) else file.path
            }
            if (done.isFailure) file?.delete()
            runOnUiThread {
                window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                done.fold({ result.success(it) }, {
                    if (it is CancellationException) result.success(null) else fail(result, it)
                })
            }
        }
    }

    private fun mime(file: File) = when (file.extension) {
        "mp4" -> "video/mp4"
        "gif" -> "image/gif"
        else -> "image/jpeg"
    }

    /** Moves [file] to Pictures/Memer, and returns its address there. */
    private fun toGallery(file: File): String {
        val volume = MediaStore.VOLUME_EXTERNAL_PRIMARY
        val collection = if (file.extension == "mp4") MediaStore.Video.Media.getContentUri(volume)
        else MediaStore.Images.Media.getContentUri(volume)
        val uri = contentResolver.insert(collection, ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, file.name)
            put(MediaStore.MediaColumns.MIME_TYPE, mime(file))
            put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_PICTURES + "/Memer")
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }) ?: error("no gallery")
        try {
            contentResolver.openOutputStream(uri)!!.use { to -> file.inputStream().use { it.copyTo(to) } }
            contentResolver.update(uri, ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }, null, null)
        } catch (e: Exception) {
            contentResolver.delete(uri, null, null)
            throw e
        }
        file.delete()
        return uri.toString()
    }

    private fun share(path: String, result: MethodChannel.Result) {
        val file = File(path)
        val uri = provide(file)
        val intent = Intent(Intent.ACTION_SEND).setType(mime(file)).putExtra(Intent.EXTRA_STREAM, uri)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        intent.clipData = ClipData.newRawUri(null, uri)
        // Memer itself accepts pictures: no point in offering it here.
        startActivity(
            Intent.createChooser(intent, null)
                .putExtra(Intent.EXTRA_EXCLUDE_COMPONENTS, arrayOf(componentName)),
        )
        result.success(null)
    }

    private fun provide(file: File) = FileProvider.getUriForFile(this, "$packageName.files", file)

    private companion object {
        const val PICK = 1
        const val CAMERA = 2
    }
}
