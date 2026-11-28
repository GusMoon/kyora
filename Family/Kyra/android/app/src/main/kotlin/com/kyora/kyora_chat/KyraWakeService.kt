package com.kyora.kyora_chat

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.media.AudioManager
import android.media.ToneGenerator
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import org.json.JSONObject
import org.vosk.Model
import org.vosk.Recognizer
import org.vosk.android.RecognitionListener
import org.vosk.android.SpeechService
import java.io.File
import java.io.IOException
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.util.zip.ZipInputStream

// La escucha de «Kyra» (solo KyraAdmin): un servicio en primer plano (con su notificación fija y el permiso de micrófono) que, con el
// reconocedor offline Vosk y una gramática de solo unas palabras («kira», «kaira», «oye kira»), espera a oír su nombre. Al oírlo trae Kyra
// al frente con el extra `KyraSpeech.EXTRA_COMMAND`, y la app abre el comando de voz. Nada sale del teléfono.
// Se activa en Configuración → Voz (que descarga el modelo la primera vez, ~40 MB) y se vuelve a poner en marcha cada vez que se abre Kyra.
// Con «solo con la pantalla encendida» deja de escuchar al apagarla. Mientras KyraSpeech escucha un comando, suelta el micrófono.
class KyraWakeService : Service(), RecognitionListener {
    private var model: Model? = null
    private var speech: SpeechService? = null
    private var recognizer: Recognizer? = null
    private var paused = false
    private var screenOff = false
    private var lastWake = 0L
    private val main = Handler(Looper.getMainLooper())

    private val screen = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            when (intent?.action) {
                Intent.ACTION_SCREEN_OFF -> {
                    screenOff = true
                    refresh()
                }
                Intent.ACTION_SCREEN_ON -> {
                    screenOff = false
                    refresh()
                }
            }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        instance = this
        // mientras escucha, el proceso sigue vivo: los avisos de batería también
        KyraBattery.register(this)
        val filter = IntentFilter(Intent.ACTION_SCREEN_OFF).apply { addAction(Intent.ACTION_SCREEN_ON) }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) registerReceiver(screen, filter, Context.RECEIVER_NOT_EXPORTED) else registerReceiver(screen, filter)
        screenOff = !(getSystemService(Context.POWER_SERVICE) as PowerManager).isInteractive
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        startInForeground()
        if (model == null) {
            val dir = modelDir(this)
            if (!isModelReady(this)) {
                stopSelf()
                return START_NOT_STICKY
            }
            // cargar el modelo tarda un poco: fuera del hilo principal
            Thread {
                try {
                    val loaded = Model(dir.absolutePath)
                    main.post {
                        model = loaded
                        refresh()
                    }
                } catch (e: Throwable) {
                    // un modelo dañado (una descarga a medias) se borra para bajarlo otra vez; un error de la librería (no es del modelo), no
                    if (e !is LinkageError) dir.deleteRecursively()
                    main.post { stopSelf() }
                }
            }.start()
        } else {
            refresh()
        }
        return START_STICKY
    }

    override fun onDestroy() {
        instance = null
        try {
            unregisterReceiver(screen)
        } catch (e: Exception) {
            // ya no estaba
        }
        stopListening()
        try {
            model?.close()
        } catch (e: Throwable) {
            // ya liberado
        }
        model = null
        super.onDestroy()
    }

    private fun startInForeground() {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(NotificationChannel(CHANNEL, "Escuchar «Kyra»", NotificationManager.IMPORTANCE_MIN))
        }
        val open = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        @Suppress("DEPRECATION")
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) Notification.Builder(this, CHANNEL) else Notification.Builder(this)
        val notification = builder
            .setSmallIcon(applicationInfo.icon)
            .setContentTitle("Kyra te escucha")
            .setContentText("Di «Kira» para dar un comando de voz.")
            .setOngoing(true)
            .setContentIntent(open)
            .build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE)
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    /// Escucha o no según toque: con el modelo listo, sin un comando en curso y (si se pidió) con la pantalla encendida.
    private fun refresh() {
        val loaded = model ?: return
        val prefs = getSharedPreferences(KyraNotificationListener.PREFS, Context.MODE_PRIVATE)
        val screenOnly = prefs.getBoolean(KEY_SCREEN_ONLY, true)
        val should = !paused && !(screenOnly && screenOff)
        if (should && speech == null) {
            try {
                val created = Recognizer(loaded, SAMPLE_RATE, GRAMMAR)
                recognizer = created
                speech = SpeechService(created, SAMPLE_RATE).also { it.startListening(this) }
            } catch (e: Throwable) {
                stopListening()
            }
        } else if (!should && speech != null) {
            stopListening()
        }
    }

    private fun pause() {
        paused = true
        refresh()
    }

    private fun resume() {
        paused = false
        refresh()
    }

    private fun heard(json: String?, partial: Boolean) {
        val text = try {
            JSONObject(json ?: return).let { it.optString("partial").ifEmpty { it.optString("text") } }
        } catch (e: Exception) {
            return
        }
        val sensitivity = getSharedPreferences(KyraNotificationListener.PREFS, Context.MODE_PRIVATE).getInt(KEY_SENSITIVITY, 1)
        if (partial && sensitivity < 2) return
        val words = text.trim().split(' ').filter { it.isNotEmpty() && it != "[unk]" }
        if (words.none { it in NAMES }) return
        // estricta: la frase es solo el nombre («kira», «oye kira»), no una palabra suelta en medio de una conversación
        if (sensitivity == 0 && words.any { it !in NAMES && it != "oye" && it != "hey" }) return
        val now = System.currentTimeMillis()
        if (now - lastWake < 2500) return
        lastWake = now
        main.post { wake() }
    }

    /// Se oyó «Kyra»: se suelta el micrófono (lo usará el comando) y se trae la app al frente.
    private fun wake() {
        pause()
        if (getSharedPreferences(KyraNotificationListener.PREFS, Context.MODE_PRIVATE).getBoolean(KEY_BEEP, true)) beep()
        val intent = Intent(this, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            .putExtra(KyraSpeech.EXTRA_COMMAND, true)
        try {
            startActivity(intent)
        } catch (e: Exception) {
            // sin el permiso de «mostrar sobre otras apps», Android no deja abrirla desde aquí
        }
        // si el comando no llega a empezar (no se pudo abrir la app), se vuelve a escuchar
        main.postDelayed({ if (paused && !commandActive) resume() }, 6000)
    }

    /// El pitido de «te escucho»: corto y suave, por el canal de los avisos.
    private fun beep() {
        try {
            val tone = ToneGenerator(AudioManager.STREAM_NOTIFICATION, 70)
            tone.startTone(ToneGenerator.TONE_PROP_ACK, 160)
            main.postDelayed({ tone.release() }, 400)
        } catch (e: Exception) {
            // sin sonido: no pasa nada
        }
    }

    override fun onPartialResult(hypothesis: String?) = heard(hypothesis, partial = true)
    override fun onResult(hypothesis: String?) = heard(hypothesis, partial = false)
    override fun onFinalResult(hypothesis: String?) = heard(hypothesis, partial = false)
    override fun onError(exception: Exception?) {
        stopListening()
        main.postDelayed({ refresh() }, 2000)
    }

    override fun onTimeout() {
        stopListening()
        refresh()
    }

    /// Para de escuchar **en orden**: primero se detiene el hilo que lee el micrófono (si no, al soltar el micrófono ese hilo lanza una excepción y
    /// la app se cierra), después se suelta el micrófono y al final el reconocedor. Nada de esto debe tumbar la app.
    private fun stopListening() {
        val service = speech
        speech = null
        try {
            service?.stop()
        } catch (e: Throwable) {
            // ya estaba parado
        }
        try {
            service?.shutdown()
        } catch (e: Throwable) {
            // ya estaba suelto
        }
        val rec = recognizer
        recognizer = null
        try {
            rec?.close()
        } catch (e: Throwable) {
            // ya estaba liberado
        }
    }

    companion object {
        private const val CHANNEL = "kyra_wake"
        private const val NOTIFICATION_ID = 4720
        private const val SAMPLE_RATE = 16000.0f

        /// Las palabras que despiertan a Kyra **como suenan en español** («Kira» o «Quira»; ronda 18) y la gramática del reconocedor: solo eso
        /// y «lo demás». Vosk ignora (con un aviso en el registro) las formas que no están en el vocabulario de su modelo, así que se ponen
        /// todas las escrituras posibles y vale la que exista.
        private val NAMES = setOf("kira", "quira", "kyra", "kaira", "kiara")
        private const val GRAMMAR = "[\"kira\", \"quira\", \"kyra\", \"kaira\", \"kiara\", \"oye kira\", \"oye quira\", \"hey kira\", \"[unk]\"]"

        const val KEY_WAKE = "wake"
        const val KEY_SCREEN_ONLY = "wake_screen_only"

        /// Lo exigente que es con lo que oye: 0 estricta (solo frases ya cerradas y que sean solo el nombre), 1 normal (frases cerradas que lo
        /// contengan), 2 sensible (también lo que va oyendo a medias). Más sensible despierta antes pero se equivoca más.
        const val KEY_SENSITIVITY = "wake_sensitivity"

        /// Un pitido corto al oír su nombre (para saber que ya escucha el comando).
        const val KEY_BEEP = "wake_beep"

        /// El modelo de español pequeño de Vosk: dónde se descarga y dónde queda.
        private const val MODEL_URL = "https://alphacephei.com/vosk/models/vosk-model-small-es-0.42.zip"
        private const val MODEL_NAME = "vosk-model-small-es-0.42"

        private var instance: KyraWakeService? = null

        /// Hay un comando de voz en curso (KyraSpeech tiene el micrófono).
        private var commandActive = false

        fun pauseListening() {
            commandActive = true
            instance?.pause()
        }

        fun resumeListening() {
            commandActive = false
            instance?.resume()
        }

        val running: Boolean get() = instance != null

        fun modelDir(context: Context) = File(context.filesDir, "vosk/$MODEL_NAME")

        fun isModelReady(context: Context) = File(modelDir(context), "am").isDirectory || File(modelDir(context), "conf").isDirectory

        /// ¿Está declarado el servicio en esta app? (solo KyraAdmin lo trae en su manifiesto)
        fun isAvailable(context: Context): Boolean = try {
            context.packageManager.getServiceInfo(android.content.ComponentName(context, KyraWakeService::class.java), 0)
            true
        } catch (e: PackageManager.NameNotFoundException) {
            false
        }

        /// ¿Puede Kyra abrirse sola desde segundo plano? (el permiso de «mostrar sobre otras apps»)
        fun canOpenFromBackground(context: Context) = Build.VERSION.SDK_INT < Build.VERSION_CODES.M || Settings.canDrawOverlays(context)

        /// Descarga y descomprime el modelo (en el hilo desde el que se llame: nunca el principal).
        fun downloadModel(context: Context) {
            if (isModelReady(context)) return
            val root = File(context.filesDir, "vosk").apply { mkdirs() }
            // se extrae en una carpeta aparte y solo al terminar bien pasa a su sitio: una descarga cortada no deja un modelo a medias
            val base = File(root, "descarga").apply {
                deleteRecursively()
                mkdirs()
            }
            val connection = URL(MODEL_URL).openConnection() as HttpURLConnection
            connection.connectTimeout = 15000
            connection.readTimeout = 30000
            try {
                ZipInputStream(connection.inputStream.buffered()).use { zip ->
                    var entry = zip.nextEntry
                    while (entry != null) {
                        val out = File(base, entry.name)
                        if (!out.canonicalPath.startsWith(base.canonicalPath)) throw SecurityException("ruta fuera del modelo")
                        if (entry.isDirectory) {
                            out.mkdirs()
                        } else {
                            out.parentFile?.mkdirs()
                            FileOutputStream(out).use { zip.copyTo(it) }
                        }
                        entry = zip.nextEntry
                    }
                }
                val done = File(base, MODEL_NAME)
                if (!done.isDirectory) throw IOException("El modelo descargado no es el esperado.")
                modelDir(context).deleteRecursively()
                if (!done.renameTo(modelDir(context))) throw IOException("No se pudo guardar el modelo.")
            } finally {
                connection.disconnect()
                base.deleteRecursively()
            }
        }

        /// Pone en marcha la escucha si está activada (y se puede): al abrir Kyra y al activarla.
        fun startIfEnabled(context: Context) {
            if (!isAvailable(context)) return
            val prefs = context.getSharedPreferences(KyraNotificationListener.PREFS, Context.MODE_PRIVATE)
            if (!prefs.getBoolean(KyraNotificationListener.KEY_MASTER, true)) return
            if (!prefs.getBoolean(KEY_WAKE, false) || !isModelReady(context)) return
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
                context.checkSelfPermission(android.Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED
            ) {
                return
            }
            val intent = Intent(context, KyraWakeService::class.java)
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) context.startForegroundService(intent) else context.startService(intent)
            } catch (e: Exception) {
                // Android no deja empezarlo ahora (la app no está delante): se intentará al volver a abrirla
            }
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, KyraWakeService::class.java))
        }

        /// Cambió «solo con la pantalla encendida»: que lo tenga en cuenta ya.
        fun settingsChanged() {
            instance?.refresh()
        }
    }
}
