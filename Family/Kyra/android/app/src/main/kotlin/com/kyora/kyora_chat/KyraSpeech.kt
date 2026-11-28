package com.kyora.kyora_chat

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

// Los comandos de voz de Kyra («abre WhatsApp»): el reconocimiento de voz del teléfono (SpeechRecognizer, en español de México, con lo que va
// entendiendo y el nivel de la voz). Canal `kyora/speech` (start, stop, isAvailable) y eventos en `kyora/speech/events`:
// {type: level|partial|final|error|wake}. La búsqueda de la app y lo que se enseña lo hace la app (Dart).
// Mientras escucha, la escucha de «Kyra» (KyraWakeService) suelta el micrófono.
class KyraSpeech(private val activity: Activity) : RecognitionListener {
    private var recognizer: SpeechRecognizer? = null

    /// Se pidió escuchar sin tener el permiso del micrófono: se escucha al concederlo.
    private var waitingPermission = false

    fun configure(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "kyora/speech").setMethodCallHandler { call, result ->
            when (call.method) {
                "isAvailable" -> result.success(SpeechRecognizer.isRecognitionAvailable(activity))
                "start" -> result.success(start())
                "stop" -> {
                    stop()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
        EventChannel(engine.dartExecutor.binaryMessenger, "kyora/speech/events").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                sink = events
                if (pendingWake) {
                    pendingWake = false
                    emit(mapOf("type" to "wake"))
                }
            }

            override fun onCancel(arguments: Any?) {
                sink = null
            }
        })
    }

    /// Se oyó «Kyra» (lo trae KyraWakeService al abrir la app): que la app abra el comando de voz.
    fun wake() {
        if (sink == null) pendingWake = true else emit(mapOf("type" to "wake"))
    }

    /// ¿Viene [intent] de haber oído «Kyra»?
    fun handleIntent(intent: Intent?) {
        if (intent?.getBooleanExtra(EXTRA_COMMAND, false) == true) {
            intent.removeExtra(EXTRA_COMMAND)
            wake()
        }
    }

    private fun start(): Boolean {
        if (!SpeechRecognizer.isRecognitionAvailable(activity)) return false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            waitingPermission = true
            activity.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), ASK_SPEECH)
            return true
        }
        listenNow()
        return true
    }

    /// La respuesta al permiso del micrófono.
    fun onPermission(granted: Boolean) {
        if (!waitingPermission) return
        waitingPermission = false
        if (granted) listenNow() else emit(mapOf("type" to "error", "code" to "permission"))
    }

    private val main = Handler(Looper.getMainLooper())

    /// Los reintentos que se llevan con este comando (el micrófono ocupado, el idioma no disponible) y el idioma con el que se escucha.
    private var retries = 0
    private var language: String? = "es-MX"

    private fun listenNow() {
        retries = 0
        language = "es-MX"
        KyraWakeService.pauseListening()
        // la escucha de «Kyra» (Vosk) suelta el micrófono al pausarse, pero tarda un instante: si arranca el reconocedor justo entonces, falla
        main.postDelayed({ startRecognizer() }, if (KyraWakeService.running) MIC_HANDOFF_MS else 0L)
    }

    private fun startRecognizer() {
        recognizer?.destroy()
        recognizer = null
        val created = try {
            SpeechRecognizer.createSpeechRecognizer(activity)
        } catch (e: Exception) {
            null
        }
        if (created == null) {
            emit(mapOf("type" to "error", "code" to "unavailable", "detail" to "SERVICE"))
            release()
            return
        }
        created.setRecognitionListener(this)
        recognizer = created
        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            // sin idioma, el del teléfono (si el español de México no está disponible)
            language?.let { putExtra(RecognizerIntent.EXTRA_LANGUAGE, it) }
            putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
            putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 5)
            putExtra(RecognizerIntent.EXTRA_CALLING_PACKAGE, activity.packageName)
        }
        try {
            created.startListening(intent)
        } catch (e: Exception) {
            emit(mapOf("type" to "error", "code" to "error", "detail" to "START"))
            release()
        }
    }

    fun stop() {
        waitingPermission = false
        // lo que estuviera por arrancar (la espera del micrófono, un reintento) ya no arranca
        main.removeCallbacksAndMessages(null)
        recognizer?.cancel()
        release()
    }

    private fun release() {
        recognizer?.destroy()
        recognizer = null
        KyraWakeService.resumeListening()
    }

    private fun emit(event: Map<String, Any?>) {
        activity.runOnUiThread { sink?.success(event) }
    }

    private fun texts(bundle: Bundle?): List<String> = bundle?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.filterNotNull() ?: emptyList()

    override fun onRmsChanged(rmsdB: Float) {
        // de unos -2 dB (silencio) a 10 dB (fuerte)
        emit(mapOf("type" to "level", "value" to ((rmsdB + 2f) / 12f).coerceIn(0f, 1f).toDouble()))
    }

    override fun onPartialResults(partialResults: Bundle?) {
        texts(partialResults).firstOrNull()?.let { emit(mapOf("type" to "partial", "text" to it)) }
    }

    override fun onResults(results: Bundle?) {
        emit(mapOf("type" to "final", "alternatives" to texts(results)))
        release()
    }

    override fun onError(error: Int) {
        // el micrófono ocupado (por un instante) o el idioma que no hay: se reintenta una vez, con el idioma del teléfono
        val busy = error == SpeechRecognizer.ERROR_AUDIO || error == SpeechRecognizer.ERROR_CLIENT || error == SpeechRecognizer.ERROR_RECOGNIZER_BUSY
        val noLanguage = error == ERROR_LANGUAGE_NOT_SUPPORTED || error == ERROR_LANGUAGE_UNAVAILABLE
        if ((busy || noLanguage) && retries < 2) {
            retries++
            if (noLanguage) language = null
            recognizer?.destroy()
            recognizer = null
            main.postDelayed({ startRecognizer() }, 500)
            return
        }
        val detail = when (error) {
            SpeechRecognizer.ERROR_AUDIO -> "AUDIO"
            SpeechRecognizer.ERROR_CLIENT -> "CLIENT"
            SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "PERMISOS"
            SpeechRecognizer.ERROR_NETWORK, SpeechRecognizer.ERROR_NETWORK_TIMEOUT -> "RED"
            SpeechRecognizer.ERROR_NO_MATCH -> "SIN_COINCIDENCIA"
            SpeechRecognizer.ERROR_RECOGNIZER_BUSY -> "OCUPADO"
            SpeechRecognizer.ERROR_SERVER -> "SERVIDOR"
            SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> "SIN_VOZ"
            ERROR_LANGUAGE_NOT_SUPPORTED, ERROR_LANGUAGE_UNAVAILABLE -> "IDIOMA"
            else -> "$error"
        }
        val code = when (error) {
            SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "permission"
            SpeechRecognizer.ERROR_NO_MATCH, SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> "no_match"
            SpeechRecognizer.ERROR_NETWORK, SpeechRecognizer.ERROR_NETWORK_TIMEOUT, SpeechRecognizer.ERROR_SERVER -> "network"
            else -> "error"
        }
        emit(mapOf("type" to "error", "code" to code, "detail" to detail))
        release()
    }

    override fun onReadyForSpeech(params: Bundle?) {}
    override fun onBeginningOfSpeech() {}
    override fun onBufferReceived(buffer: ByteArray?) {}
    override fun onEndOfSpeech() {}
    override fun onEvent(eventType: Int, params: Bundle?) {}

    fun dispose() {
        main.removeCallbacksAndMessages(null)
        recognizer?.destroy()
        recognizer = null
    }

    companion object {
        /// Por dónde llegan los eventos a la app. **Es del proceso, no de la actividad**: el motor de Flutter (el de audio_service) sobrevive a
        /// la actividad, y cuando Android la vuelve a crear (al volver de unos ajustes, al encender la pantalla con «Kyra», al girar) se crea
        /// otro KyraSpeech, pero la app sigue escuchando el canal que abrió al principio: si cada KyraSpeech tuviera el suyo, el nuevo no
        /// tendría ninguno y todo lo que se oye se perdería (el panel se quedaba en «escuchando»).
        @Volatile private var sink: EventChannel.EventSink? = null

        /// Se oyó «Kyra» antes de que la app estuviera lista para enterarse: se le avisa al conectarse.
        @Volatile private var pendingWake = false

        const val ASK_SPEECH = 4716

        /// Lo que se espera a que la escucha de «Kyra» suelte el micrófono antes de arrancar el reconocedor (ms).
        private const val MIC_HANDOFF_MS = 400L

        // (SpeechRecognizer.ERROR_LANGUAGE_* existen desde Android 12: aquí con sus números para compilar con cualquier versión)
        private const val ERROR_LANGUAGE_NOT_SUPPORTED = 12
        private const val ERROR_LANGUAGE_UNAVAILABLE = 13

        /// El extra con el que KyraWakeService abre la app al oír «Kyra».
        const val EXTRA_COMMAND = "kyra_voice_command"
    }
}
