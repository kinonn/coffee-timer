package com.kinonn.coffee_timer

import android.content.Context
import android.media.AudioAttributes
import android.media.SoundPool
import android.util.Log

/** Short bell confirmation with a brief tail when the brew timer starts. */
object StartSound {
    private const val TAG = "StartSound"
    private const val VOLUME = 0.5f

    private var pool: SoundPool? = null
    private var soundId = 0
    @Volatile private var loaded = false

    fun init(context: Context) {
        if (pool != null) return
        val soundPool = SoundPool.Builder()
            .setMaxStreams(1)
            .setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
            )
            .build()
        soundPool.setOnLoadCompleteListener { _, sampleId, status ->
            if (sampleId == soundId && status == 0) {
                loaded = true
            }
        }
        pool = soundPool
        soundId = try {
            soundPool.load(context.applicationContext, R.raw.timer_start, 1)
        } catch (error: Exception) {
            Log.w(TAG, "Unable to load the timer start sound", error)
            0
        }
    }

    fun play() {
        val soundPool = pool ?: return
        if (!loaded || soundId == 0) return
        soundPool.play(soundId, VOLUME, VOLUME, 1, 0, 1f)
    }

    fun release() {
        pool?.release()
        pool = null
        soundId = 0
        loaded = false
    }
}
