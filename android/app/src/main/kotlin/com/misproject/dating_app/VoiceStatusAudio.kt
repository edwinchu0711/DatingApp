package com.misproject.datingApp

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.speech.tts.TextToSpeech
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

/** Explicitly offline status audio: never fall back to the system cloud recognizer. */
class VoiceStatusAudio(private val activity: Activity) {
    private var recognizer: SpeechRecognizer? = null
    private var listenResult: MethodChannel.Result? = null
    private var tts: TextToSpeech? = null
    private var ready = false
    private var generation = 0
    private var pendingSpeech: MethodChannel.Result? = null

    fun speak(text: String, locale: String, result: MethodChannel.Result) {
        stop()
        val token = generation
        pendingSpeech = result
        if (ready) {
            finishSpeak(text, locale, token)
            return
        }
        tts?.shutdown()
        tts = TextToSpeech(activity) { status ->
            activity.runOnUiThread {
                if (token != generation) return@runOnUiThread
                ready = status == TextToSpeech.SUCCESS
                finishSpeak(text, locale, token)
            }
        }
    }

    private fun finishSpeak(text: String, locale: String, token: Int) {
        if (token != generation) return
        val result = pendingSpeech ?: return
        pendingSpeech = null
        val engine = tts
        val requested = Locale.forLanguageTag(locale)
        val voice = if (ready) engine?.voices?.firstOrNull {
            !it.isNetworkConnectionRequired && it.locale.language == requested.language
        } else null
        if (voice == null || engine == null || engine.setVoice(voice) != TextToSpeech.SUCCESS) {
            result.success(false)
            return
        }
        result.success(engine.speak(text.take(1200), TextToSpeech.QUEUE_FLUSH, null,
            "voice-status-$token") == TextToSpeech.SUCCESS)
    }

    fun listen(locale: String, result: MethodChannel.Result) {
        stop()
        if (Build.VERSION.SDK_INT < 31 ||
            activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED ||
            !SpeechRecognizer.isOnDeviceRecognitionAvailable(activity)) {
            result.success(null)
            return
        }
        listenResult = result
        val token = generation
        try {
            val engine = SpeechRecognizer.createOnDeviceSpeechRecognizer(activity)
            recognizer = engine
            engine.setRecognitionListener(object : RecognitionListener {
                override fun onReadyForSpeech(params: Bundle?) {}
                override fun onBeginningOfSpeech() {}
                override fun onRmsChanged(rmsdB: Float) {}
                override fun onBufferReceived(buffer: ByteArray?) {}
                override fun onEndOfSpeech() {}
                override fun onPartialResults(results: Bundle?) {}
                override fun onEvent(eventType: Int, params: Bundle?) {}
                override fun onError(error: Int) { if (token == generation) finishListen(null) }
                override fun onResults(results: Bundle?) {
                    if (token == generation) finishListen(results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull())
                }
            })
            engine.startListening(Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                putExtra(RecognizerIntent.EXTRA_LANGUAGE, locale)
                putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
            })
        } catch (_: RuntimeException) { finishListen(null) }
    }

    private fun finishListen(text: String?) {
        val result = listenResult
        listenResult = null
        val engine = recognizer
        recognizer = null
        engine?.destroy()
        result?.success(text)
    }

    fun stop() {
        generation++
        pendingSpeech?.success(false)
        pendingSpeech = null
        tts?.stop()
        val engine = recognizer
        recognizer = null
        val result = listenResult
        listenResult = null
        try { engine?.cancel(); engine?.destroy() } catch (_: RuntimeException) {}
        result?.success(null)
    }

    fun shutdown() { stop(); tts?.shutdown(); tts = null; ready = false }
}
