package com.misproject.datingApp

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.os.Build
import android.os.Bundle
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger
import kotlin.math.max

class MainActivity : FlutterActivity() {
    private var statusAudio: VoiceStatusAudio? = null
    private val audioExecutor = Executors.newSingleThreadExecutor()
    private val playbackGeneration = AtomicInteger(0)

    @Volatile
    private var audioTrack: AudioTrack? = null
    private var previousAudioMode: Int? = null
    private var communicationRouteRequested = false
    private var previousSpeakerphoneOn: Boolean? = null
    private var wakeRecognizer: SpeechRecognizer? = null
    private var wakeChannel: MethodChannel? = null
    private var wakeListening = false
    private var wakeUseSystemFallback = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        statusAudio = VoiceStatusAudio(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "folks/app_voice_status")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "speak" -> statusAudio?.speak(call.argument<String>("text") ?: "",
                        call.argument<String>("locale") ?: "zh-TW", result)
                    "listen" -> statusAudio?.listen(call.argument<String>("locale") ?: "zh-TW", result)
                    "stop" -> { statusAudio?.stop(); result.success(null) }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "folks/app_voice_pcm",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    val sampleRate = call.argument<Int>("sampleRate") ?: 24000
                    val speakerphone = call.argument<Boolean>("speakerphone") ?: true
                    if (sampleRate !in 8000..48000) {
                        result.error("invalid_sample_rate", null, null)
                        return@setMethodCallHandler
                    }
                    startPcm(sampleRate, speakerphone)
                    result.success(null)
                }
                "write" -> {
                    val bytes = call.arguments as? ByteArray
                    if (bytes == null) {
                        result.error("invalid_pcm", null, null)
                    } else {
                        writePcm(bytes)
                        result.success(null)
                    }
                }
                "finish" -> {
                    finishPcm()
                    result.success(null)
                }
                "stop" -> {
                    stopPcm()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        wakeChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "folks/app_voice_wake",
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> startWakeWord(
                        call.argument<String>("locale") ?: "zh-TW",
                        result,
                    )
                    "stop" -> {
                        stopWakeWord()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun onResume() {
        super.onResume()
        // Gemini Live is a duplex conversation, so hardware volume buttons
        // must control the same voice-call stream used by AudioTrack.
        volumeControlStream = AudioManager.STREAM_VOICE_CALL
    }

    private fun startPcm(sampleRate: Int, speakerphone: Boolean) {
        val generation = playbackGeneration.incrementAndGet()
        stopTrackImmediately()
        audioExecutor.execute {
            if (generation != playbackGeneration.get()) return@execute
            val audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            if (previousAudioMode == null) {
                previousAudioMode = audioManager.mode
                if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
                    @Suppress("DEPRECATION")
                    previousSpeakerphoneOn = audioManager.isSpeakerphoneOn
                }
            }
            audioManager.mode = AudioManager.MODE_IN_COMMUNICATION
            if (speakerphone) enableCommunicationSpeaker(audioManager)
            val previous = audioTrack
            audioTrack = null
            try {
                previous?.release()
            } catch (_: IllegalStateException) {
            }
            val minimum = AudioTrack.getMinBufferSize(
                sampleRate,
                AudioFormat.CHANNEL_OUT_MONO,
                AudioFormat.ENCODING_PCM_16BIT,
            )
            if (minimum <= 0) {
                restoreAudioMode(audioManager)
                return@execute
            }
            val track = AudioTrack.Builder()
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                        .build(),
                )
                .setAudioFormat(
                    AudioFormat.Builder()
                        .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                        .setSampleRate(sampleRate)
                        .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                        .build(),
                )
                .setBufferSizeInBytes(max(minimum, sampleRate / 2))
                .setTransferMode(AudioTrack.MODE_STREAM)
                .setSessionId(AudioManager.AUDIO_SESSION_ID_GENERATE)
                .build()
            if (generation != playbackGeneration.get()) {
                track.release()
                restoreAudioMode(audioManager)
                return@execute
            }
            audioTrack = track
            track.play()
        }
    }

    private fun writePcm(bytes: ByteArray) {
        val generation = playbackGeneration.get()
        audioExecutor.execute {
            if (generation != playbackGeneration.get()) return@execute
            val track = audioTrack ?: return@execute
            var offset = 0
            while (offset < bytes.size && generation == playbackGeneration.get()) {
                val written = track.write(bytes, offset, bytes.size - offset)
                if (written <= 0) break
                offset += written
            }
        }
    }

    private fun stopTrackImmediately() {
        val current = audioTrack ?: return
        try {
            current.pause()
            current.flush()
        } catch (_: IllegalStateException) {
        }
    }

    private fun stopPcm() {
        playbackGeneration.incrementAndGet()
        stopTrackImmediately()
        audioExecutor.execute {
            val current = audioTrack
            audioTrack = null
            try {
                current?.release()
            } catch (_: IllegalStateException) {
            }
            restoreAudioMode()
        }
    }

    private fun finishPcm() {
        val generation = playbackGeneration.get()
        audioExecutor.execute {
            if (generation != playbackGeneration.get()) return@execute
            val current = audioTrack
            audioTrack = null
            try {
                current?.stop()
                current?.release()
            } catch (_: IllegalStateException) {
            }
            restoreAudioMode()
        }
    }

    private fun restoreAudioMode(manager: AudioManager? = null) {
        val previous = previousAudioMode ?: return
        previousAudioMode = null
        val audioManager = manager ?: getSystemService(Context.AUDIO_SERVICE) as AudioManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            if (communicationRouteRequested) {
                audioManager.clearCommunicationDevice()
                communicationRouteRequested = false
            }
        } else {
            val wasSpeakerphoneOn = previousSpeakerphoneOn
            previousSpeakerphoneOn = null
            if (wasSpeakerphoneOn != null) {
                @Suppress("DEPRECATION")
                audioManager.isSpeakerphoneOn = wasSpeakerphoneOn
            }
        }
        audioManager.mode = previous
    }

    private fun enableCommunicationSpeaker(audioManager: AudioManager) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val speaker = audioManager.availableCommunicationDevices.firstOrNull {
                it.type == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER
            }
            if (speaker != null) {
                communicationRouteRequested = audioManager.setCommunicationDevice(speaker)
            }
        } else {
            @Suppress("DEPRECATION")
            audioManager.isSpeakerphoneOn = true
        }
    }

    private fun startWakeWord(locale: String, result: MethodChannel.Result) {
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            result.error("microphone_permission_denied", null, null)
            return
        }
        if (!SpeechRecognizer.isRecognitionAvailable(this)) {
            result.error("recognizer_unavailable", null, null)
            return
        }
        stopWakeWord()
        try {
            val onDevice = !wakeUseSystemFallback &&
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                SpeechRecognizer.isOnDeviceRecognitionAvailable(this)
            wakeRecognizer = if (onDevice) {
                SpeechRecognizer.createOnDeviceSpeechRecognizer(this)
            } else {
                SpeechRecognizer.createSpeechRecognizer(this)
            }.also { recognizer ->
                recognizer.setRecognitionListener(object : RecognitionListener {
                    override fun onReadyForSpeech(params: Bundle?) {
                        wakeListening = true
                        wakeChannel?.invokeMethod("state", mapOf("listening" to true))
                    }

                    override fun onBeginningOfSpeech() = Unit
                    override fun onRmsChanged(rmsdB: Float) = Unit
                    override fun onBufferReceived(buffer: ByteArray?) = Unit
                    override fun onEndOfSpeech() = Unit

                    override fun onError(error: Int) {
                        if (!wakeListening) return
                        wakeListening = false
                        if (
                            onDevice &&
                            Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                            (
                                error == SpeechRecognizer.ERROR_LANGUAGE_NOT_SUPPORTED ||
                                    error == SpeechRecognizer.ERROR_LANGUAGE_UNAVAILABLE
                            )
                        ) {
                            wakeUseSystemFallback = true
                        }
                        wakeChannel?.invokeMethod("error", mapOf("code" to error))
                    }

                    override fun onResults(results: Bundle?) {
                        sendWakeResult(results, true)
                        wakeListening = false
                        wakeChannel?.invokeMethod("state", mapOf("listening" to false))
                    }

                    override fun onPartialResults(partialResults: Bundle?) {
                        sendWakeResult(partialResults, false)
                    }

                    override fun onEvent(eventType: Int, params: Bundle?) = Unit
                })
            }
            val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                putExtra(
                    RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                    RecognizerIntent.LANGUAGE_MODEL_FREE_FORM,
                )
                putExtra(RecognizerIntent.EXTRA_LANGUAGE, locale)
                putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
                putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 5)
                putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
            }
            wakeListening = true
            wakeRecognizer?.startListening(intent)
            result.success(true)
        } catch (error: Exception) {
            stopWakeWord()
            result.error("wake_start_failed", error.message, null)
        }
    }

    private fun sendWakeResult(results: Bundle?, finalResult: Boolean) {
        val matches = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
            ?.filter { it.isNotBlank() }
            .orEmpty()
        if (matches.isEmpty()) return
        wakeChannel?.invokeMethod(
            "result",
            mapOf("alternatives" to matches, "final" to finalResult),
        )
    }

    private fun stopWakeWord() {
        wakeListening = false
        try {
            wakeRecognizer?.cancel()
            wakeRecognizer?.destroy()
        } catch (_: RuntimeException) {
        }
        wakeRecognizer = null
    }

    override fun onDestroy() {
        statusAudio?.shutdown()
        statusAudio = null
        stopWakeWord()
        wakeChannel?.setMethodCallHandler(null)
        wakeChannel = null
        stopPcm()
        audioExecutor.shutdown()
        super.onDestroy()
    }
}
