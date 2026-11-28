package com.kyora.kyora_chat

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.os.Build
import android.os.Handler
import android.os.Looper

// Mientras Kyra habla, **lo demás se calla** (ronda 18): pide al sistema el foco del audio de forma pasajera (AUDIOFOCUS_GAIN_TRANSIENT),
// así la música de otras apps (Spotify, YouTube…) y la de la propia Kyra se pausan, y al soltarlo se reanudan solas. Lo usan las dos voces
// (KyraVoice con el motor de Android y KyraNeuralVoice). Se puede apagar en Configuración → Voz («Pausar lo que suena al hablar»).
object KyraFocus {
    const val KEY_PAUSE_AUDIO = "pause_audio"

    /// Lo más que se guarda el foco si nadie lo suelta (por si una voz se queda colgada).
    private const val WATCHDOG_MS = 90_000L

    /// Lo que se espera antes de soltar el foco (entre dos frases seguidas no vuelve a sonar la música).
    private const val RELEASE_DELAY_MS = 450L

    private val main = Handler(Looper.getMainLooper())
    private var request: AudioFocusRequest? = null
    private var held = false
    private var holders = 0
    private val releaseNow = Runnable { abandon() }
    private var appContext: Context? = null

    @Synchronized
    fun acquire(context: Context) {
        val app = context.applicationContext
        appContext = app
        if (!app.getSharedPreferences(KyraNotificationListener.PREFS, Context.MODE_PRIVATE).getBoolean(KEY_PAUSE_AUDIO, true)) return
        holders++
        main.removeCallbacks(releaseNow)
        main.postDelayed(releaseNow, WATCHDOG_MS)
        if (held) return
        val audio = app.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        held = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val attributes = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ASSISTANT)
                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                .build()
            val r = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
                .setAudioAttributes(attributes)
                .setWillPauseWhenDucked(false)
                .setOnAudioFocusChangeListener { }
                .build()
            request = r
            audio.requestAudioFocus(r) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        } else {
            @Suppress("DEPRECATION")
            audio.requestAudioFocus(null, AudioManager.STREAM_MUSIC, AudioManager.AUDIOFOCUS_GAIN_TRANSIENT) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        }
    }

    @Synchronized
    fun release() {
        if (holders > 0) holders--
        if (holders == 0) {
            main.removeCallbacks(releaseNow)
            main.postDelayed(releaseNow, RELEASE_DELAY_MS)
        }
    }

    @Synchronized
    private fun abandon() {
        holders = 0
        if (!held) return
        held = false
        val app = appContext ?: return
        val audio = app.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            request?.let { audio.abandonAudioFocusRequest(it) }
            request = null
        } else {
            @Suppress("DEPRECATION")
            audio.abandonAudioFocus(null)
        }
    }
}
