package com.kyora.kyora_chat

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.BatteryManager
import android.os.Build
import android.speech.tts.TextToSpeech

// Los **avisos de batería** de Kyra (ronda 18, KyraAdmin): al bajar del nivel elegido sin cargar («Batería baja: 20 %») y, mientras se carga,
// al llegar al **máximo de carga** elegido («La batería llegó al 80 %: ya puedes desconectar el cargador»); también, si se pide, al conectar y
// desconectar el cargador. Cada aviso sale una sola vez por cruce (con un margen de 2 puntos para no repetirse) como notificación y, si se
// activó, en voz alta (pausando lo que suene, ver KyraFocus).
//
// Android ya no deja escuchar la batería desde el manifiesto: se escucha mientras viva el proceso de Kyra (lo registra KyraApp al arrancar
// y KyraWakeService, que lo mantiene vivo). Siendo la pantalla de inicio del teléfono, el proceso casi nunca muere.
object KyraBattery {
    const val KEY_LOW_ON = "battery_low_on"
    const val KEY_LOW = "battery_low"
    const val KEY_FULL_ON = "battery_full_on"
    const val KEY_FULL = "battery_full"
    const val KEY_SPEAK = "battery_speak"
    const val KEY_PLUG = "battery_plug"

    const val DEFAULT_LOW = 20
    const val DEFAULT_FULL = 80

    private const val CHANNEL = "kyra_battery"
    private const val NOTIFICATION_ID = 4730
    private const val MARGIN = 2

    private var registered = false
    private var lowAlerted = false
    private var fullAlerted = false
    private var lastCharging: Boolean? = null
    private var tts: TextToSpeech? = null
    private var ttsReady = false
    private val pending = mutableListOf<String>()

    /// Lo último que se leyó: el nivel (0 a 100) y si se está cargando.
    var level = -1
        private set
    var charging = false
        private set

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            when (intent.action) {
                Intent.ACTION_BATTERY_CHANGED -> changed(context, intent)
                Intent.ACTION_POWER_CONNECTED -> plugged(context, true)
                Intent.ACTION_POWER_DISCONNECTED -> plugged(context, false)
            }
        }
    }

    /// Empieza a escuchar la batería (una vez por proceso).
    fun register(context: Context) {
        if (registered) return
        val app = context.applicationContext
        val filter = IntentFilter(Intent.ACTION_BATTERY_CHANGED).apply {
            addAction(Intent.ACTION_POWER_CONNECTED)
            addAction(Intent.ACTION_POWER_DISCONNECTED)
        }
        try {
            val sticky = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) app.registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED) else app.registerReceiver(receiver, filter)
            registered = true
            // el primer valor (el de ahora) no avisa de nada que ya estuviera así: solo se apunta
            sticky?.let { read(it) }
            lowAlerted = level in 0..prefs(app).getInt(KEY_LOW, DEFAULT_LOW) && !charging
            fullAlerted = charging && level >= prefs(app).getInt(KEY_FULL, DEFAULT_FULL)
            lastCharging = charging
        } catch (e: Exception) {
            registered = false
        }
    }

    private fun prefs(context: Context) = context.getSharedPreferences(KyraNotificationListener.PREFS, Context.MODE_PRIVATE)

    private fun read(intent: Intent) {
        val raw = intent.getIntExtra(BatteryManager.EXTRA_LEVEL, -1)
        val scale = intent.getIntExtra(BatteryManager.EXTRA_SCALE, 100)
        if (raw >= 0 && scale > 0) level = raw * 100 / scale
        val status = intent.getIntExtra(BatteryManager.EXTRA_STATUS, -1)
        val plug = intent.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0)
        charging = status == BatteryManager.BATTERY_STATUS_CHARGING || status == BatteryManager.BATTERY_STATUS_FULL || plug != 0
    }

    private fun changed(context: Context, intent: Intent) {
        read(intent)
        if (level < 0) return
        val p = prefs(context)
        if (!p.getBoolean(KyraNotificationListener.KEY_MASTER, true)) return
        val low = p.getInt(KEY_LOW, DEFAULT_LOW)
        val full = p.getInt(KEY_FULL, DEFAULT_FULL)
        // batería baja: sin cargar y en el nivel o por debajo
        if (charging || level > low + MARGIN) lowAlerted = false
        if (p.getBoolean(KEY_LOW_ON, false) && !charging && level <= low && !lowAlerted) {
            lowAlerted = true
            alert(context, "Batería baja", "Batería al $level %. Conecta el cargador.")
        }
        // máximo de carga: cargando y en el nivel o por encima
        if (!charging || level < full - MARGIN) fullAlerted = false
        if (p.getBoolean(KEY_FULL_ON, false) && charging && level >= full && !fullAlerted) {
            fullAlerted = true
            alert(context, "Carga al $level %", "La batería llegó al $level %. Ya puedes desconectar el cargador.")
        }
    }

    private fun plugged(context: Context, on: Boolean) {
        if (lastCharging == on) return
        lastCharging = on
        if (!prefs(context).getBoolean(KyraNotificationListener.KEY_MASTER, true)) return
        if (!prefs(context).getBoolean(KEY_PLUG, false)) return
        val text = if (on) "Cargando." else "Cargador desconectado."
        val tail = if (level >= 0) " Batería al $level %." else ""
        say(context, text + tail)
    }

    private fun alert(context: Context, title: String, text: String) {
        notify(context, title, text)
        if (prefs(context).getBoolean(KEY_SPEAK, true)) say(context, text)
    }

    private fun notify(context: Context, title: String, text: String) {
        val app = context.applicationContext
        if (Build.VERSION.SDK_INT >= 33 && app.checkSelfPermission("android.permission.POST_NOTIFICATIONS") != PackageManager.PERMISSION_GRANTED) return
        val manager = app.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(NotificationChannel(CHANNEL, "Avisos de batería", NotificationManager.IMPORTANCE_HIGH))
        }
        val open = PendingIntent.getActivity(
            app,
            NOTIFICATION_ID,
            Intent(app, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        @Suppress("DEPRECATION")
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) Notification.Builder(app, CHANNEL) else Notification.Builder(app)
        val notification = builder
            .setSmallIcon(app.applicationInfo.icon)
            .setContentTitle(title)
            .setContentText(text)
            .setAutoCancel(true)
            .setContentIntent(open)
            .build()
        try {
            manager.notify(NOTIFICATION_ID, notification)
        } catch (e: Exception) {
            // sin permiso de avisos
        }
    }

    /// Dice [text] con la voz elegida (la de Kyra o la de Android), pausando lo que suene.
    fun say(context: Context, text: String) {
        val app = context.applicationContext
        val p = prefs(app)
        val engine = KyraVoice.engineOf(app, p)
        val parts = KyraVoice.split(text)
        if (engine == KyraVoice.NEURAL_ENGINE) {
            KyraNeuralVoice.speak(app, parts, p.getFloat(KyraVoice.KEY_RATE, KyraVoice.DEFAULT_RATE)) { systemSay(app, text) }
            return
        }
        systemSay(app, text)
    }

    private fun systemSay(app: Context, text: String) {
        val existing = tts
        if (existing != null && ttsReady) {
            KyraVoice.applyFrom(existing, prefs(app))
            KyraVoice.speak(app, existing, KyraVoice.split(text), "kyra-battery")
            return
        }
        pending.add(text)
        if (existing != null) return
        val engine = KyraVoice.engineOf(app, prefs(app))?.takeIf { it != KyraVoice.NEURAL_ENGINE }
        var created: TextToSpeech? = null
        val listener = TextToSpeech.OnInitListener { status ->
            ttsReady = status == TextToSpeech.SUCCESS
            val t = created ?: return@OnInitListener
            if (!ttsReady) {
                pending.clear()
                return@OnInitListener
            }
            KyraVoice.applyFrom(t, prefs(app))
            val waiting = pending.toList()
            pending.clear()
            for (line in waiting) KyraVoice.speak(app, t, KyraVoice.split(line), "kyra-battery")
        }
        created = if (engine == null) TextToSpeech(app, listener) else TextToSpeech(app, listener, engine)
        tts = created
    }
}
