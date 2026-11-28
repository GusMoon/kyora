package com.kyora.kyora_chat

import android.app.Notification
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import android.speech.tts.TextToSpeech

// La voz de KyraAdmin: lee en voz alta las notificaciones de las apps elegidas en Configuración → Voz (o de todas)
// («Mensaje de WhatsApp. Ana dice: ya llegué»; en el chat de Kyra, «Ana te escribió: …»; un recordatorio, «Recordatorio: …»).
// Por defecto solo con la PANTALLA APAGADA (al encenderla se calla); con «Leer siempre», también con ella encendida. Mientras habla, lo
// demás que suene se pausa y luego se reanuda (KyraFocus).
// Android mantiene vivo este servicio mientras tenga el «acceso a notificaciones» (lo concede la persona en los ajustes del teléfono).
// La configuración (encendida, qué apps, y el motor, la voz, la velocidad y el tono: ver KyraVoice) la escribe la app con el canal `kyora/voice` en las preferencias `kyra_voice`.
class KyraNotificationListener : NotificationListenerService(), TextToSpeech.OnInitListener {
    private var tts: TextToSpeech? = null
    private var ready = false

    /// El motor con el que se creó [tts] (`null`: el del sistema) y lo que llegó antes de que estuviera lista (se dice al estarlo).
    private var engineName: String? = null
    private val pending = mutableListOf<Pair<List<String>, String>>()
    private var screenOff = false
    private var receiverOn = false

    /// Lo que ya se dijo hace poco (para no repetir la misma notificación cuando la app la actualiza).
    private val recent = LinkedHashMap<String, Long>()

    private val screen = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            when (intent?.action) {
                Intent.ACTION_SCREEN_OFF -> screenOff = true
                Intent.ACTION_SCREEN_ON -> {
                    screenOff = false
                    // al encender la pantalla se calla (salvo que se lea siempre)
                    val always = getSharedPreferences(PREFS, Context.MODE_PRIVATE).getBoolean(KEY_ALWAYS, false)
                    if (!always) {
                        tts?.stop()
                        KyraNeuralVoice.stop()
                    }
                }
            }
        }
    }

    override fun onListenerConnected() {
        super.onListenerConnected()
        val power = getSystemService(Context.POWER_SERVICE) as PowerManager
        screenOff = !power.isInteractive
        if (!receiverOn) {
            val filter = IntentFilter(Intent.ACTION_SCREEN_OFF).apply { addAction(Intent.ACTION_SCREEN_ON) }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                registerReceiver(screen, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                registerReceiver(screen, filter)
            }
            receiverOn = true
        }
        ensureEngine()
    }

    /// Crea la voz con el motor elegido (o la vuelve a crear si se eligió otro en Configuración). La voz de Kyra no usa [tts].
    private fun ensureEngine() {
        val wanted = KyraVoice.engineOf(this, getSharedPreferences(PREFS, Context.MODE_PRIVATE))
        if (wanted == KyraVoice.NEURAL_ENGINE) {
            if (engineName != wanted) {
                tts?.shutdown()
                tts = null
                ready = false
                engineName = wanted
                KyraNeuralVoice.warmUp(this)
            }
            return
        }
        if (tts != null && wanted == engineName) return
        tts?.shutdown()
        ready = false
        engineName = wanted
        tts = if (wanted == null) TextToSpeech(this, this) else TextToSpeech(this, this, wanted)
    }

    override fun onListenerDisconnected() {
        release()
        super.onListenerDisconnected()
    }

    override fun onDestroy() {
        release()
        super.onDestroy()
    }

    private fun release() {
        if (receiverOn) {
            try {
                unregisterReceiver(screen)
            } catch (e: Exception) {
                // ya no estaba
            }
            receiverOn = false
        }
        tts?.shutdown()
        tts = null
        engineName = null
        ready = false
        pending.clear()
        KyraNeuralVoice.stop()
    }

    override fun onInit(status: Int) {
        val engine = tts ?: return
        ready = status == TextToSpeech.SUCCESS
        if (!ready) {
            pending.clear()
            return
        }
        KyraVoice.applyFrom(engine, getSharedPreferences(PREFS, Context.MODE_PRIVATE))
        val waiting = pending.toList()
        pending.clear()
        for ((parts, id) in waiting) speak(parts, id)
    }

    override fun onNotificationPosted(sbn: StatusBarNotification) {
        val prefs = getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (!prefs.getBoolean(KEY_MASTER, true)) return
        val pkg = sbn.packageName
        val n = sbn.notification
        val kyra = pkg.startsWith(KYRA_PREFIX)
        // los recordatorios y hábitos de Kyra, si se pidió (tienen su propia opción: valen aunque la lectura de mensajes esté apagada)
        val reminder = kyra && (n.channelId == KYRA_REMINDERS_CHANNEL || n.channelId == KYRA_HABITS_CHANNEL)
        if (reminder && !prefs.getBoolean(KEY_READ_REMINDERS, false)) return
        if (!reminder && !prefs.getBoolean(KEY_ENABLED, false)) return
        val power = getSystemService(Context.POWER_SERVICE) as PowerManager
        val always = prefs.getBoolean(KEY_ALWAYS, false)
        if (!always && !screenOff && power.isInteractive) return // solo con la pantalla apagada
        if (n.flags and Notification.FLAG_ONGOING_EVENT != 0 || n.flags and Notification.FLAG_GROUP_SUMMARY != 0) return
        val kyraChat = kyra && n.channelId == KYRA_CHAT_CHANNEL
        if (!reminder) {
            // de Kyra solo los mensajes del chat (no la música ni los avisos de batería, que ya se dicen solos)
            if (kyra && !kyraChat) return
            val packages = prefs.getStringSet(KEY_PACKAGES, emptySet()) ?: emptySet()
            val all = prefs.getBoolean(KEY_ALL_APPS, false)
            if (!all && pkg !in packages && !(kyraChat && KYRA_CHAT in packages)) return
            // con «todas las apps», las que no son de mensajes y no dicen nada útil (cargas, descargas, servicios) ya se quitaron arriba
        }
        val extras = n.extras
        var title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString()?.trim()
        var text = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString()?.trim()
        // apps de mensajería (WhatsApp, Telegram…): el último mensaje con quién lo manda
        @Suppress("DEPRECATION")
        val messages = extras.getParcelableArray(Notification.EXTRA_MESSAGES)
        val last = messages?.lastOrNull() as? Bundle
        if (last != null) {
            last.getCharSequence("text")?.toString()?.trim()?.takeIf { it.isNotEmpty() }?.let { text = it }
            last.getCharSequence("sender")?.toString()?.trim()?.takeIf { it.isNotEmpty() }?.let { title = it }
        }
        val body = text ?: ""
        // un recordatorio puede no traer texto (solo su título); un mensaje sin texto no se lee
        if (body.isEmpty() && !(reminder && !title.isNullOrEmpty())) return
        val key = "$pkg|$title|$body"
        val now = System.currentTimeMillis()
        recent.entries.removeAll { now - it.value > 120_000 }
        if (recent.containsKey(key)) return
        recent[key] = now
        // por partes, con una pausa corta entre ellas: suena más a una persona que avisa que a una lectura de corrido
        val parts = if (reminder) {
            listOf("Recordatorio:", title ?: "", body)
        } else if (kyraChat) {
            listOf("${title ?: "Alguien"} te escribió.", body)
        } else {
            val app = appLabel(pkg)
            if (title.isNullOrEmpty()) listOf("Mensaje de $app.", body) else listOf("Mensaje de $app.", "$title dice:", body)
        }
        speak(parts, sbn.key)
    }

    private fun speak(parts: List<String>, id: String) {
        ensureEngine()
        if (engineName == KyraVoice.NEURAL_ENGINE) {
            val prefs = getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            // si el modelo no carga, ya no cuenta como disponible: al volver a llamar se usa la voz de Android
            KyraNeuralVoice.speak(this, parts, prefs.getFloat(KyraVoice.KEY_RATE, KyraVoice.DEFAULT_RATE)) {
                Handler(Looper.getMainLooper()).post { speak(parts, id) }
            }
            return
        }
        val engine = tts ?: return
        if (!ready) {
            pending.add(parts to id)
            return
        }
        // la voz, la velocidad y el tono de ahora (se pueden haber cambiado en Configuración desde la última vez)
        KyraVoice.applyFrom(engine, getSharedPreferences(PREFS, Context.MODE_PRIVATE))
        KyraVoice.speak(this, engine, parts, id)
    }

    private fun appLabel(pkg: String): String = try {
        packageManager.getApplicationLabel(packageManager.getApplicationInfo(pkg, PackageManager.GET_META_DATA)).toString()
    } catch (e: Exception) {
        pkg
    }

    companion object {
        const val PREFS = "kyra_voice"
        const val KEY_ENABLED = "enabled"

        /// El interruptor general de la voz de Kyra (Configuración → Voz, arriba): apagado, no se escucha «Kyra», no se leen avisos y no se avisa
        /// de la batería. Encendido de serie.
        const val KEY_MASTER = "master"
        const val KEY_PACKAGES = "packages"

        /// Leer también con la pantalla encendida, leer las de todas las apps y leer los recordatorios de Kyra (ronda 18).
        const val KEY_ALWAYS = "read_always"
        const val KEY_ALL_APPS = "read_all_apps"
        const val KEY_READ_REMINDERS = "read_reminders"

        /// La opción fija «Chat de Kyra» (vale para KyraAdmin y KyraFamily) y el canal de sus avisos de mensajes.
        const val KYRA_CHAT = "kyra.chat"
        const val KYRA_PREFIX = "com.kyora.kyora_chat"
        const val KYRA_CHAT_CHANNEL = "com.kyora.kyora_chat.dm"
        const val KYRA_REMINDERS_CHANNEL = "com.kyora.kyora_chat.reminders"
        const val KYRA_HABITS_CHANNEL = "com.kyora.kyora_chat.habits"
    }
}
