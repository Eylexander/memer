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
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.nio.ByteBuffer
import java.util.UUID
import kotlin.concurrent.thread
import kotlin.math.max

/** Everything Flutter can't do by itself: pick, shoot, receive, save and share pictures. */
class MainActivity : FlutterActivity() {
    private lateinit var channel: MethodChannel
    private var picking: MethodChannel.Result? = null
    private var limit = 1
    private val photos by lazy { File(filesDir, "photos").apply { mkdirs() } }
    private val shared by lazy { File(cacheDir, "shared").apply { mkdirs() } }
    private val shot by lazy { File(shared, "camera.jpg") }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "memer/app")
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "dir" -> result.success(filesDir.path)
                "version" -> result.success(packageManager.getPackageInfo(packageName, 0).versionName)
                "pick" -> pick(call.argument<Int>("max")!!, result)
                "camera" -> camera(result)
                "takeShared" -> takeShared(result)
                "export" -> background(result) { export(call) }
                "share" -> share(call.arguments as String, result)
                else -> result.notImplemented()
            }
        }
    }

    private fun background(result: MethodChannel.Result, work: () -> Any?) {
        thread {
            val done = runCatching(work)
            runOnUiThread {
                done.fold({ result.success(it) }, { result.error("failed", it.message, null) })
            }
        }
    }

    private fun pick(max: Int, result: MethodChannel.Result) {
        val intent = if (Build.VERSION.SDK_INT >= 33) {
            Intent(MediaStore.ACTION_PICK_IMAGES).apply {
                // The extra refuses 1: leaving it out means a single picture.
                if (max > 1) putExtra(MediaStore.EXTRA_PICK_IMAGES_MAX, max)
            }
        } else {
            Intent(Intent.ACTION_GET_CONTENT).addCategory(Intent.CATEGORY_OPENABLE)
                .putExtra(Intent.EXTRA_ALLOW_MULTIPLE, max > 1)
        }
        start(intent.setType("image/*"), PICK, max, result)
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
        background(result) { uris.take(limit).map(::import) }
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
        background(result) { uris.filter { it.scheme == "content" }.take(9).map(::import) }
    }

    @Suppress("DEPRECATION")
    private fun streams(intent: Intent): List<Uri> =
        if (intent.action == Intent.ACTION_SEND) listOfNotNull(intent.getParcelableExtra(Intent.EXTRA_STREAM))
        else intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM).orEmpty()

    /** Copies a picture into the app, upright and at most 2048 px, so memes outlive the original. */
    private fun import(uri: Uri): String {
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

    /** Writes the raw pixels drawn by Flutter as a JPEG, to [path], the gallery or a file to share. */
    private fun export(call: MethodCall): String {
        val width = call.argument<Int>("width")!!
        val height = call.argument<Int>("height")!!
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        bitmap.copyPixelsFromBuffer(ByteBuffer.wrap(call.argument<ByteArray>("pixels")!!))
        val name = "memer-${System.currentTimeMillis()}.jpg"
        val path = call.argument<String>("path")
        if (call.argument<Boolean>("gallery") != true) {
            if (path == null) shared.listFiles()?.forEach { it.delete() }
            val file = path?.let(::File) ?: File(shared, name)
            file.outputStream().use { bitmap.compress(Bitmap.CompressFormat.JPEG, 92, it) }
            return file.path
        }
        val images = MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        val uri = contentResolver.insert(images, ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.MIME_TYPE, "image/jpeg")
            put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_PICTURES + "/Memer")
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }) ?: error("no gallery")
        try {
            contentResolver.openOutputStream(uri)!!.use { check(bitmap.compress(Bitmap.CompressFormat.JPEG, 95, it)) }
            contentResolver.update(uri, ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }, null, null)
        } catch (e: Exception) {
            contentResolver.delete(uri, null, null)
            throw e
        }
        return uri.toString()
    }

    private fun share(path: String, result: MethodChannel.Result) {
        val uri = provide(File(path))
        val intent = Intent(Intent.ACTION_SEND).setType("image/jpeg").putExtra(Intent.EXTRA_STREAM, uri)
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
