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

// Dictar un prompt: el reconocimiento de voz del teléfono (SpeechRecognizer, en español de México, con lo que va entendiendo y el nivel de la
// voz). Canal `kyora/speech` (isAvailable, start, stop) y eventos en `kyora/speech/events`: {type: level|partial|final|error}. No guarda el
// audio: la app solo recibe el texto. Pide el permiso del micrófono la primera vez.
class SpeechChannel(private val activity: Activity) : RecognitionListener {
    private var recognizer: SpeechRecognizer? = null

    /// Se pidió escuchar sin tener el permiso del micrófono: se escucha al concederlo.
    private var waitingPermission = false

    private val main = Handler(Looper.getMainLooper())

    /// Los reintentos que se llevan (el micrófono ocupado, el idioma no disponible) y el idioma con el que se escucha.
    private var retries = 0
    private var language: String? = "es-MX"

    /// Los comandos de voz piden el reconocimiento **sin internet** (más rápido y privado) si el teléfono tiene el paquete de español; si no
    /// lo tiene (falla por red o por idioma), se reintenta normal.
    private var preferOffline = false

    /// Con internet falló la red: se pasó a escuchar **sin internet** (el dictado de Notes y del Chat sin conexión).
    private var networkFallback = false

    /// Escuchar con el reconocedor que va en el propio teléfono (Android 12+), que no usa la red para nada.
    private var onDevice = false

    fun configure(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "kyora/speech").setMethodCallHandler { call, result ->
            when (call.method) {
                "isAvailable" -> result.success(SpeechRecognizer.isRecognitionAvailable(activity))
                "start" -> {
                    preferOffline = call.argument<Boolean>("offline") ?: false
                    result.success(start())
                }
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
            }

            override fun onCancel(arguments: Any?) {
                sink = null
            }
        })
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

    private fun listenNow() {
        retries = 0
        language = "es-MX"
        networkFallback = false
        onDevice = preferOffline && canListenOnDevice()
        startRecognizer()
    }

    /// ¿Tiene el teléfono reconocimiento de voz que funciona sin internet? (Android 12+)
    private fun canListenOnDevice(): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && try {
            SpeechRecognizer.isOnDeviceRecognitionAvailable(activity)
        } catch (e: Exception) {
            false
        }

    private fun recognizeIntent(): Intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
        putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
        // sin idioma, el del teléfono (si el español de México no está disponible)
        language?.let { putExtra(RecognizerIntent.EXTRA_LANGUAGE, it) }
        putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
        putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 5)
        putExtra(RecognizerIntent.EXTRA_CALLING_PACKAGE, activity.packageName)
        if (preferOffline && Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
    }

    private fun startRecognizer() {
        recognizer?.destroy()
        recognizer = null
        val created = try {
            if (onDevice && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) SpeechRecognizer.createOnDeviceSpeechRecognizer(activity)
            else SpeechRecognizer.createSpeechRecognizer(activity)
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
        val intent = recognizeIntent()
        try {
            created.startListening(intent)
        } catch (e: Exception) {
            emit(mapOf("type" to "error", "code" to "error", "detail" to "START"))
            release()
        }
    }

    fun stop() {
        waitingPermission = false
        // lo que estuviera por arrancar (un reintento) ya no arranca
        main.removeCallbacksAndMessages(null)
        recognizer?.cancel()
        release()
    }

    private fun release() {
        recognizer?.destroy()
        recognizer = null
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
        // el micrófono ocupado (por un instante) o el idioma que no hay: se reintenta, con el idioma del teléfono si hace falta
        val busy = error == SpeechRecognizer.ERROR_AUDIO || error == SpeechRecognizer.ERROR_CLIENT || error == SpeechRecognizer.ERROR_RECOGNIZER_BUSY
        val noLanguage = error == ERROR_LANGUAGE_NOT_SUPPORTED || error == ERROR_LANGUAGE_UNAVAILABLE
        val network = error == SpeechRecognizer.ERROR_NETWORK || error == SpeechRecognizer.ERROR_NETWORK_TIMEOUT || error == SpeechRecognizer.ERROR_SERVER || error == ERROR_SERVER_DISCONNECTED
        if (!preferOffline && network && !networkFallback) {
            // sin internet: otra vez, ahora sin conexión (en el propio teléfono si se puede)
            networkFallback = true
            preferOffline = true
            onDevice = canListenOnDevice()
            recognizer?.destroy()
            recognizer = null
            main.postDelayed({ startRecognizer() }, 200)
            return
        }
        val offlineFailed = preferOffline && (noLanguage || network)
        if (offlineFailed && networkFallback) {
            // ni internet ni el español sin conexión: en Android 13+ se pide descargarlo para la próxima vez
            if (onDevice && Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                try {
                    recognizer?.triggerModelDownload(recognizeIntent())
                } catch (e: Exception) {
                    // no se pudo pedir: queda el aviso
                }
            }
            emit(mapOf("type" to "error", "code" to "offline_missing", "detail" to "SIN_RED"))
            release()
            return
        }
        if (offlineFailed) {
            // sin el paquete sin conexión: otra vez, con el reconocimiento normal (y el mismo idioma)
            preferOffline = false
            onDevice = false
            recognizer?.destroy()
            recognizer = null
            main.postDelayed({ startRecognizer() }, 200)
            return
        }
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
        /// Por dónde llegan los eventos a la app. Es del proceso y no de la actividad: si Android vuelve a crear la actividad (al girar o al
        /// volver de unos ajustes), el canal que la app abrió al principio sigue siendo el mismo.
        @Volatile private var sink: EventChannel.EventSink? = null

        const val ASK_SPEECH = 4716

        // (SpeechRecognizer.ERROR_LANGUAGE_* existen desde Android 12: aquí con sus números para compilar con cualquier versión)
        private const val ERROR_LANGUAGE_NOT_SUPPORTED = 12
        private const val ERROR_LANGUAGE_UNAVAILABLE = 13
        private const val ERROR_SERVER_DISCONNECTED = 11
    }
}
