package com.kinonn.coffee_timer

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Build
import android.util.Log
import io.github.cayde6.tinyasr.Model
import io.github.cayde6.tinyasr.RecognitionEvent
import io.github.cayde6.tinyasr.StreamingRecognizer
import io.github.cayde6.tinyasr.Word
import java.io.File
import java.io.IOException

/**
 * Owns the bundled tinyasr model and microphone capture. All model, recognizer,
 * and AudioRecord work happens on a single worker thread; start/stop/release
 * only flip flags so the main thread never blocks.
 */
class VoiceController(
    context: Context,
    private val onEvent: (String, String?) -> Unit,
) {
    private val appContext = context.applicationContext
    private val cacheDir = File(appContext.filesDir, "tinyasr/en-es-it-pt-v1")
    private val lock = Object()

    @Volatile private var available: Boolean? = null
    @Volatile private var running = false
    private var startPending = false
    @Volatile private var stopRequested = false
    private var releasePending = false
    private var worker: Thread? = null

    // Owned exclusively by the worker thread.
    private var model: Model? = null

    fun isAvailable(): Boolean {
        available?.let { return it }
        synchronized(lock) {
            available?.let { return it }
            val result = checkAvailable()
            available = result
            return result
        }
    }

    private fun checkAvailable(): Boolean = try {
        val supported = Build.SUPPORTED_ABIS.any { it == "arm64-v8a" || it == "x86_64" }
        if (!supported) {
            false
        } else {
            val version = Model.nativeVersion
            Log.d(TAG, "tinyasr native version $version")
            appContext.assets.open(ASSET_ASR).close()
            appContext.assets.open(ASSET_VAD).close()
            true
        }
    } catch (error: Throwable) {
        Log.w(TAG, "Voice commands unavailable", error)
        false
    }

    fun start(): Boolean {
        if (!isAvailable()) return false
        if (appContext.checkSelfPermission(Manifest.permission.RECORD_AUDIO) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            return false
        }
        synchronized(lock) {
            if (running || releasePending) return false
            running = true
            startPending = true
            stopRequested = false
            if (worker == null) {
                val thread = Thread({ workerLoop() }, "VoiceController")
                thread.isDaemon = true
                worker = thread
                try {
                    thread.start()
                } catch (error: Throwable) {
                    Log.e(TAG, "Couldn't start voice worker", error)
                    worker = null
                    running = false
                    startPending = false
                    return false
                }
            }
            lock.notifyAll()
        }
        return true
    }

    fun stop() {
        synchronized(lock) {
            if (running) stopRequested = true
            lock.notifyAll()
        }
    }

    fun release() {
        synchronized(lock) {
            if (worker == null) return
            releasePending = true
            if (running) stopRequested = true
            lock.notifyAll()
        }
    }

    private fun workerLoop() {
        while (true) {
            var runSessionNow = false
            var releaseNow = false
            synchronized(lock) {
                while (!startPending && !releasePending) {
                    try {
                        lock.wait()
                    } catch (_: InterruptedException) {
                        // The controller owns this thread; re-check flags.
                    }
                }
                if (startPending) {
                    startPending = false
                    runSessionNow = true
                } else {
                    releaseNow = true
                }
            }
            if (runSessionNow) {
                runSession()
            } else if (releaseNow) {
                closeModelQuietly()
                synchronized(lock) {
                    releasePending = false
                    lock.notifyAll()
                    if (!startPending) {
                        worker = null
                        return
                    }
                }
            }
        }
    }

    private fun runSession() {
        var recorder: AudioRecord? = null
        var recognizer: StreamingRecognizer? = null
        var micStage = false
        var errorMessage: String? = null
        try {
            run {
                if (stopRequested) return@run
                val asr = ensureAsset(ASSET_ASR, ASR_NAME)
                if (stopRequested) return@run
                val vad = ensureAsset(ASSET_VAD, VAD_NAME)
                if (stopRequested) return@run

                var loaded = model
                if (loaded == null) {
                    loaded = Model(asr, vad)
                    model = loaded
                }
                if (stopRequested) return@run

                val rec = loaded.makeStreamingRecognizer(LANGUAGE)
                recognizer = rec
                rec.setContextPhrases(HOTWORDS)
                if (stopRequested) return@run

                micStage = true
                val minBuffer = AudioRecord.getMinBufferSize(
                    SAMPLE_RATE,
                    AudioFormat.CHANNEL_IN_MONO,
                    AudioFormat.ENCODING_PCM_16BIT,
                )
                val record = AudioRecord(
                    MediaRecorder.AudioSource.VOICE_RECOGNITION,
                    SAMPLE_RATE,
                    AudioFormat.CHANNEL_IN_MONO,
                    AudioFormat.ENCODING_PCM_16BIT,
                    maxOf(minBuffer, 12800),
                )
                recorder = record
                if (record.state != AudioRecord.STATE_INITIALIZED) {
                    throw IllegalStateException("AudioRecord did not initialize")
                }
                record.startRecording()
                if (record.recordingState != AudioRecord.RECORDSTATE_RECORDING) {
                    throw IllegalStateException("AudioRecord did not start")
                }
                if (stopRequested) return@run
                emit("voiceReady", null)

                val shorts = ShortArray(CHUNK_FRAMES)
                val floats = FloatArray(CHUNK_FRAMES)
                val maxFrames = SAMPLE_RATE.toLong() * MAX_SESSION_MS / 1000L
                var processed = 0L
                while (!stopRequested && processed < maxFrames) {
                    val read = record.read(shorts, 0, CHUNK_FRAMES)
                    if (read < 0) {
                        if (stopRequested) break
                        throw IllegalStateException("AudioRecord read failed ($read)")
                    }
                    if (read == 0) continue
                    if (stopRequested) break
                    for (i in 0 until read) floats[i] = shorts[i] / 32768f
                    processed += read
                    val pcm = if (read == CHUNK_FRAMES) floats else floats.copyOf(read)
                    for (event in rec.push(pcm)) {
                        when (event) {
                            is RecognitionEvent.Partial -> {
                                val text = Word.render(event.open + event.tail)
                                if (text.isNotBlank()) emit("voicePartial", text)
                            }
                            is RecognitionEvent.Commit -> {
                                val text = Word.render(event.words)
                                if (text.isNotBlank()) emit("voiceFinal", text)
                            }
                            else -> Unit
                        }
                    }
                }
            }
        } catch (error: Throwable) {
            Log.e(TAG, "Voice session failed", error)
            errorMessage = if (micStage) {
                "Microphone unavailable."
            } else {
                "Couldn't load voice commands."
            }
        } finally {
            try {
                recorder?.let { record ->
                    try {
                        if (record.recordingState == AudioRecord.RECORDSTATE_RECORDING) {
                            record.stop()
                        }
                    } catch (_: Throwable) {
                    }
                    record.release()
                }
            } catch (_: Throwable) {
            }
            try {
                recognizer?.close()
            } catch (_: Throwable) {
            }
            if (errorMessage != null) {
                closeModelQuietly()
            }
            synchronized(lock) {
                running = false
                stopRequested = false
            }
        }
        if (errorMessage != null) {
            emit("voiceError", errorMessage)
        } else {
            emit("voiceStopped", null)
        }
    }

    private fun ensureAsset(assetPath: String, fileName: String): File {
        val target = File(cacheDir, fileName)
        if (target.isFile && target.length() > 0L) return target
        if (!cacheDir.isDirectory && !cacheDir.mkdirs()) {
            throw IOException("Couldn't create voice model cache")
        }
        if (target.exists()) target.delete()
        val temp = File(cacheDir, "$fileName.tmp")
        if (temp.exists()) temp.delete()
        try {
            appContext.assets.open(assetPath).use { input ->
                temp.outputStream().use { output ->
                    input.copyTo(output)
                }
            }
            if (temp.length() <= 0L) throw IOException("Empty voice asset $assetPath")
            if (!temp.renameTo(target)) throw IOException("Couldn't move $fileName into cache")
        } catch (error: Throwable) {
            temp.delete()
            throw error
        }
        return target
    }

    private fun closeModelQuietly() {
        try {
            model?.close()
        } catch (error: Throwable) {
            Log.w(TAG, "Couldn't close voice model", error)
        }
        model = null
    }

    private fun emit(method: String, argument: String?) {
        try {
            onEvent(method, argument)
        } catch (error: Throwable) {
            Log.e(TAG, "Voice event callback failed", error)
        }
    }

    private companion object {
        const val TAG = "VoiceController"
        const val ASSET_ASR = "tinyasr/en-es-it-pt.tzf"
        const val ASSET_VAD = "tinyasr/silero_vad.onnx"
        const val ASR_NAME = "en-es-it-pt.tzf"
        const val VAD_NAME = "silero_vad.onnx"
        const val LANGUAGE = "en"
        const val SAMPLE_RATE = 16000
        const val CHUNK_FRAMES = 3200
        const val MAX_SESSION_MS = 60_000
        val HOTWORDS = listOf("grams", "start", "start timer", "start brewing", "coffee", "timer")
    }
}
