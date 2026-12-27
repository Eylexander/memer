package com.eylexander.memer

import android.media.MediaMetadataRetriever
import android.media.MediaPlayer
import android.os.Handler
import android.os.Looper
import io.flutter.view.TextureRegistry

/**
 * Plays the video at [path] in the editor, in a Flutter texture, between two moments and again. [ready] is called once,
 * with the quarter turns the texture needs, or null when the video can't be played.
 */
class Player(path: String, private val texture: TextureRegistry.SurfaceProducer, ready: (Int?) -> Unit) {
    val id get() = texture.id()
    private val player = MediaPlayer()
    private val clock = Handler(Looper.getMainLooper())
    private var answer: ((Int?) -> Unit)? = ready
    private var from = 0
    private var to = Int.MAX_VALUE
    private var seeking = false

    /** Held still while the start or the end is being chosen, or while the app is hidden. */
    private var held = false

    init {
        try {
            val turns = MediaMetadataRetriever().use {
                it.setDataSource(path)
                fun number(key: Int) = it.extractMetadata(key)?.toInt() ?: 0
                texture.setSize(
                    number(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH),
                    number(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT),
                )
                if (texture.handlesCropAndRotation()) 0
                else number(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION) / 90
            }
            texture.setCallback(object : TextureRegistry.SurfaceProducer.Callback {
                override fun onSurfaceAvailable() = player.setSurface(texture.surface)
                override fun onSurfaceCleanup() = player.setSurface(null)
            })
            player.setSurface(texture.surface)
            player.setDataSource(path)
            player.isLooping = true
            player.setOnSeekCompleteListener { seeking = false }
            player.setOnPreparedListener {
                if (from > 0) seek(from)
                if (!held) it.start()
                watch()
            }
            player.setOnInfoListener { _, what, _ ->
                if (what == MediaPlayer.MEDIA_INFO_VIDEO_RENDERING_START) reply(turns)
                false
            }
            player.setOnErrorListener { _, _, _ ->
                reply(null)
                true
            }
            player.prepareAsync()
        } catch (e: Exception) {
            clock.post { reply(null) }
        }
    }

    private fun reply(turns: Int?) {
        answer?.invoke(turns)
        answer = null
    }

    fun set(from: Int, to: Int, sound: Boolean) {
        this.from = from
        this.to = to
        val volume = if (sound) 1f else 0f
        player.setVolume(volume, volume)
    }

    fun seek(time: Int) {
        seeking = true
        player.seekTo(time.toLong(), MediaPlayer.SEEK_CLOSEST)
    }

    fun hold(still: Boolean) {
        held = still
        // Not ready yet: it will start, or not, when it is.
        runCatching { if (still) player.pause() else player.start() }
    }

    private fun watch() {
        if (!seeking && !held && (player.currentPosition < from - 300 || player.currentPosition >= to)) seek(from)
        clock.postDelayed(::watch, 30)
    }

    fun close() {
        clock.removeCallbacksAndMessages(null)
        reply(null)
        player.release()
        texture.release()
    }
}
