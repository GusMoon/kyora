package com.kyora.kyora_chat

import android.content.Context
import android.os.Bundle
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

// La voz de las respuestas de los comandos de voz: el TextToSpeech de Android en español de México (o el español que haya), sin plugin.
// Canal `kyora/tts`: speak(text) → true si se pudo decir, stop(). Se prepara al primer uso y se suelta con `dispose`.
class KyoraTts(private val context: Context) {
    private var tts: TextToSpeech? = null
    private var ready = false
    private var pending: String? = null

    fun configure(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "kyora/tts").setMethodCallHandler { call, result ->
            when (call.method) {
                "speak" -> result.success(speak(call.argument<String>("text") ?: ""))
                "stop" -> {
                    tts?.stop()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun speak(text: String): Boolean {
        if (text.isBlank()) return false
        val engine = tts
        if (engine == null) {
            pending = text
            tts = TextToSpeech(context.applicationContext) { status ->
                ready = status == TextToSpeech.SUCCESS
                if (ready) {
                    val t = tts ?: return@TextToSpeech
                    val mx = Locale.Builder().setLanguage("es").setRegion("MX").build()
                    val lang = t.setLanguage(mx)
                    if (lang == TextToSpeech.LANG_MISSING_DATA || lang == TextToSpeech.LANG_NOT_SUPPORTED) t.setLanguage(Locale.Builder().setLanguage("es").build())
                    t.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                        override fun onStart(utteranceId: String?) {}
                        override fun onDone(utteranceId: String?) {}
                        @Deprecated("Deprecated in Java")
                        override fun onError(utteranceId: String?) {}
                    })
                    pending?.let { say(t, it) }
                }
                pending = null
            }
            return true
        }
        if (!ready) {
            pending = text
            return true
        }
        say(engine, text)
        return true
    }

    private fun say(engine: TextToSpeech, text: String) {
        engine.speak(text, TextToSpeech.QUEUE_FLUSH, Bundle(), "kyora-${System.currentTimeMillis()}")
    }

    fun dispose() {
        tts?.stop()
        tts?.shutdown()
        tts = null
        ready = false
    }
}
