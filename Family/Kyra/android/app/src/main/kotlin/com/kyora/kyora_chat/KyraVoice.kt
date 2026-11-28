package com.kyora.kyora_chat

import android.content.Context
import android.content.SharedPreferences
import android.media.AudioAttributes
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.speech.tts.Voice
import java.util.Locale

// La voz de Kyra: lo común entre el servicio que lee las notificaciones (KyraNotificationListener) y «Probar voz» (MainActivity), para que
// las dos suenen igual. La persona elige en Configuración → Voz el motor (Google, Samsung…), la voz (de las que hay en español), la velocidad
// y el tono; se guardan en las preferencias `kyra_voice`. Para sonar más natural, cada frase se dice por partes con una pausa corta entre
// ellas («Mensaje de WhatsApp.» … «Ana dice:» … «ya llegué»), en lugar de todo de corrido.
object KyraVoice {
    const val KEY_VOICE = "voice"
    const val KEY_ENGINE = "engine"
    const val KEY_RATE = "rate"
    const val KEY_PITCH = "pitch"

    /// Un poco más despacio que la velocidad normal: suena menos robótico.
    const val DEFAULT_RATE = 0.95f
    const val DEFAULT_PITCH = 1.0f

    /// La pausa entre las partes de una frase (ms).
    const val PAUSE_MS = 280L

    /// La voz propia de Kyra (KyraNeuralVoice), que no es un motor de Android.
    const val NEURAL_ENGINE = "kyra.neural"

    /// Lo que se guarda cuando la persona elige el motor del sistema estando la voz de Kyra (sin nada guardado sería la de Kyra).
    private const val SYSTEM_ENGINE = "system"

    /// El motor elegido (su paquete), [NEURAL_ENGINE] o `null` para el del sistema. Sin nada guardado es la voz de Kyra, si viene en la
    /// app; si se eligió la voz de Kyra y no está (o no cargó), el del sistema.
    fun engineOf(context: Context, prefs: SharedPreferences): String? {
        val saved = prefs.getString(KEY_ENGINE, null)?.takeIf { it.isNotEmpty() }
        val neural = KyraNeuralVoice.isAvailable(context)
        return when {
            saved == null -> if (neural) NEURAL_ENGINE else null
            saved == SYSTEM_ENGINE -> null
            saved == NEURAL_ENGINE && !neural -> null
            else -> saved
        }
    }

    /// Guarda el motor [engine] (`null`: el del sistema).
    fun saveEngine(context: Context, edit: SharedPreferences.Editor, engine: String?) {
        when {
            !engine.isNullOrEmpty() -> edit.putString(KEY_ENGINE, engine)
            KyraNeuralVoice.isAvailable(context) -> edit.putString(KEY_ENGINE, SYSTEM_ENGINE)
            else -> edit.remove(KEY_ENGINE)
        }
    }

    /// Pone en [tts] la voz, la velocidad y el tono guardados.
    fun applyFrom(tts: TextToSpeech, prefs: SharedPreferences) = apply(
        tts,
        prefs.getString(KEY_VOICE, null),
        prefs.getFloat(KEY_RATE, DEFAULT_RATE),
        prefs.getFloat(KEY_PITCH, DEFAULT_PITCH),
    )

    /// Pone en [tts] la voz [voiceName] (si existe; si no, español de México o, si falta, español), la velocidad y el tono.
    fun apply(tts: TextToSpeech, voiceName: String?, rate: Float, pitch: Float) {
        var set = false
        if (!voiceName.isNullOrEmpty()) {
            val voice = try {
                tts.voices?.firstOrNull { it.name == voiceName }
            } catch (e: Exception) {
                null
            }
            if (voice != null) set = tts.setVoice(voice) == TextToSpeech.SUCCESS
        }
        if (!set) {
            val mx = tts.setLanguage(Locale("es", "MX"))
            if (mx == TextToSpeech.LANG_MISSING_DATA || mx == TextToSpeech.LANG_NOT_SUPPORTED) tts.setLanguage(Locale("es"))
        }
        tts.setSpeechRate(rate)
        tts.setPitch(pitch)
        tts.setAudioAttributes(
            AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ASSISTANT)
                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                .build(),
        )
    }

    /// Dice [parts] una tras otra con una pausa corta entre ellas. Con [flush] corta lo que estuviera diciendo. Mientras habla, lo demás que
    /// suene se pausa (KyraFocus) y se reanuda al acabar.
    fun speak(context: Context, tts: TextToSpeech, parts: List<String>, id: String, flush: Boolean = false) {
        val clean = parts.map { it.trim() }.filter { it.isNotEmpty() }
        if (clean.isEmpty()) return
        val lastId = "$id-${clean.lastIndex}"
        KyraFocus.acquire(context)
        tts.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
            override fun onStart(utteranceId: String?) {}

            override fun onDone(utteranceId: String?) {
                if (utteranceId == lastId) KyraFocus.release()
            }

            @Deprecated("Deprecated in Java")
            override fun onError(utteranceId: String?) {
                KyraFocus.release()
            }

            override fun onStop(utteranceId: String?, interrupted: Boolean) {
                KyraFocus.release()
            }
        })
        clean.forEachIndexed { i, part ->
            if (i > 0) tts.playSilentUtterance(PAUSE_MS, TextToSpeech.QUEUE_ADD, "$id-pause-$i")
            tts.speak(part, if (i == 0 && flush) TextToSpeech.QUEUE_FLUSH else TextToSpeech.QUEUE_ADD, null, "$id-$i")
        }
    }

    /// Parte un texto en frases (después de «.», «:», «!» o «?»), para decirlo con pausas.
    fun split(text: String): List<String> = text.split(Regex("(?<=[.:!?])\\s+"))

    /// Las voces en español de [tts]: primero las de más calidad (las «neuronales» suenan más humanas), las que ya están descargadas y las de
    /// México; cada una con lo que la app necesita para enseñarla.
    fun voices(tts: TextToSpeech): List<Map<String, Any?>> {
        val all: Set<Voice> = try {
            tts.voices ?: emptySet()
        } catch (e: Exception) {
            emptySet()
        }
        return all
            .filter { it.locale.language == "es" }
            .sortedWith(
                compareByDescending<Voice> { it.quality }
                    .thenBy { it.features?.contains(TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED) == true }
                    .thenBy { if (it.locale.country == "MX") 0 else if (it.locale.country == "US") 1 else 2 }
                    .thenBy { it.name },
            )
            .map {
                mapOf(
                    "name" to it.name,
                    "locale" to it.locale.toLanguageTag(),
                    "quality" to it.quality,
                    "network" to it.isNetworkConnectionRequired,
                    "installed" to (it.features?.contains(TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED) != true),
                )
            }
    }
}
