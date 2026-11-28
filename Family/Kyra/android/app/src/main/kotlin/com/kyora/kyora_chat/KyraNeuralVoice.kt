package com.kyora.kyora_chat

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import com.k2fsa.sherpa.onnx.OfflineTts
import com.k2fsa.sherpa.onnx.OfflineTtsConfig
import com.k2fsa.sherpa.onnx.OfflineTtsModelConfig
import com.k2fsa.sherpa.onnx.OfflineTtsVitsModelConfig
import org.json.JSONObject
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.text.Normalizer
import java.util.concurrent.Executors

// La voz propia de Kyra: un modelo Piper (VITS) entrenado con la voz grabada (ver tools/voice), que corre en el teléfono con sherpa-onnx,
// sin internet. Las frases que coinciden con una grabación (assets/kyra_voice/clips.json) se dicen con esa grabación tal cual. Solo está
// en KyraAdmin (los assets van en src/admin); si falta el modelo o no carga, Kyra usa las voces de Android.
object KyraNeuralVoice {
    private const val DIR = "kyra_voice"
    private const val MODEL = "$DIR/kyra_voice.onnx"
    private const val TOKENS = "$DIR/tokens.txt"
    private const val ESPEAK = "espeak-ng-data"
    private const val CLIPS = "$DIR/clips.json"

    private class Pcm(val samples: FloatArray, val sampleRate: Int)

    /// Uno genera (el modelo es lento comparado con reproducir) y otro reproduce: la parte siguiente se prepara mientras suena la actual.
    private val synth = Executors.newSingleThreadExecutor()
    private val player = Executors.newSingleThreadExecutor()

    /// Sube con cada [stop]: lo pendiente de antes ya no se dice.
    @Volatile private var generation = 0

    @Volatile private var failed = false
    private var tts: OfflineTts? = null
    private var clips: Map<String, String> = emptyMap()
    @Volatile private var track: AudioTrack? = null

    /// ¿Viene el modelo en la app (y no falló al cargarlo)?
    fun isAvailable(context: Context): Boolean = !failed && try {
        context.assets.list(DIR)?.contains(File(MODEL).name) == true
    } catch (e: Exception) {
        false
    }

    /// Carga el modelo ya, en segundo plano, para que el primer mensaje no espere.
    fun warmUp(context: Context) {
        if (!isAvailable(context)) return
        val app = context.applicationContext
        synth.execute { load(app) }
    }

    /// Dice [parts] una tras otra con la pausa de siempre entre ellas, a la velocidad [rate]. Con [flush] corta lo que estuviera diciendo.
    /// Si el modelo no se puede cargar llama a [onFailed] (en otro hilo) para que se diga con la voz de Android.
    fun speak(context: Context, parts: List<String>, rate: Float, flush: Boolean = false, onFailed: () -> Unit = {}) {
        val clean = parts.map { it.trim() }.filter { it.isNotEmpty() }
        if (clean.isEmpty()) return
        if (flush) stop()
        val gen = generation
        val app = context.applicationContext
        // mientras habla, lo demás se pausa (se suelta al terminar la última parte, al callarse o si falla)
        KyraFocus.acquire(app)
        speaking++
        synth.execute {
            val engine = load(app)
            if (engine == null) {
                finished()
                if (gen == generation) onFailed()
                return@execute
            }
            clean.forEachIndexed { i, part ->
                if (gen != generation) return@execute
                val pcm = clip(app, part) ?: try {
                    engine.generate(part, 0, rate).let { Pcm(it.samples, it.sampleRate) }
                } catch (e: Exception) {
                    null
                } ?: return@forEachIndexed
                val pause = if (i > 0) KyraVoice.PAUSE_MS else 0L
                val last = i == clean.lastIndex
                player.execute { play(gen, pcm, pause, last) }
            }
            // lo que se pidió ya se dijo (o se cortó): se suelta el foco cuando acabe de sonar
            player.execute { finished() }
        }
    }

    /// Las frases pedidas que todavía no acabaron (para soltar el foco del audio una vez por cada una).
    @Volatile private var speaking = 0

    @Synchronized
    private fun finished() {
        if (speaking > 0) {
            speaking--
            KyraFocus.release()
        }
    }

    /// Se calla ya y olvida lo pendiente.
    fun stop() {
        generation++
        track?.let {
            try {
                it.pause()
                it.flush()
            } catch (e: Exception) {
                // ya estaba parada
            }
        }
    }

    @Synchronized
    private fun load(context: Context): OfflineTts? {
        tts?.let { return it }
        if (failed) return null
        return try {
            val vits = OfflineTtsVitsModelConfig(model = MODEL, tokens = TOKENS, dataDir = copyEspeak(context))
            val config = OfflineTtsConfig(model = OfflineTtsModelConfig(vits = vits, numThreads = 2), maxNumSentences = 1)
            clips = readClips(context)
            OfflineTts(assetManager = context.assets, config = config).also { tts = it }
        } catch (e: Throwable) {
            failed = true
            null
        }
    }

    /// espeak-ng (de él salen los fonemas) necesita sus datos en una carpeta de verdad, no dentro del APK: se copian una vez por versión.
    private fun copyEspeak(context: Context): String {
        val target = File(context.filesDir, "$DIR/$ESPEAK")
        val stamp = File(context.filesDir, "$DIR/espeak.stamp")
        val version = context.packageManager.getPackageInfo(context.packageName, 0).lastUpdateTime.toString()
        if (target.isDirectory && stamp.isFile && stamp.readText() == version) return target.absolutePath
        target.deleteRecursively()
        copyAssetDir(context, "$DIR/$ESPEAK", target)
        stamp.writeText(version)
        return target.absolutePath
    }

    private fun copyAssetDir(context: Context, path: String, to: File) {
        val children = context.assets.list(path) ?: emptyArray()
        if (children.isEmpty()) {
            to.parentFile?.mkdirs()
            context.assets.open(path).use { input -> to.outputStream().use { input.copyTo(it) } }
            return
        }
        to.mkdirs()
        for (child in children) copyAssetDir(context, "$path/$child", File(to, child))
    }

    private fun readClips(context: Context): Map<String, String> = try {
        val json = JSONObject(context.assets.open(CLIPS).bufferedReader().use { it.readText() })
        json.keys().asSequence().associateWith { json.getString(it) }
    } catch (e: Exception) {
        emptyMap()
    }

    /// La grabación de [text], si la hay (un WAV PCM de 16 bits mono).
    private fun clip(context: Context, text: String): Pcm? {
        val file = clips[normalize(text)] ?: return null
        return try {
            readWav(context.assets.open("$DIR/$file").use { it.readBytes() })
        } catch (e: Exception) {
            null
        }
    }

    /// Igual que `normalize` en tools/voice: sin acentos, sin puntuación y en minúsculas.
    fun normalize(text: String): String = Normalizer.normalize(text, Normalizer.Form.NFD)
        .replace(Regex("\\p{Mn}+"), "")
        .lowercase()
        .replace(Regex("[^a-z0-9]+"), " ")
        .trim()

    private fun readWav(bytes: ByteArray): Pcm? {
        val buf = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)
        if (bytes.size < 12 || String(bytes, 0, 4) != "RIFF" || String(bytes, 8, 4) != "WAVE") return null
        var rate = 0
        var bits = 0
        var pos = 12
        while (pos + 8 <= bytes.size) {
            val id = String(bytes, pos, 4)
            val size = buf.getInt(pos + 4)
            val body = pos + 8
            when (id) {
                "fmt " -> {
                    rate = buf.getInt(body + 4)
                    bits = buf.getShort(body + 14).toInt()
                }
                "data" -> {
                    if (bits != 16 || rate == 0) return null
                    val count = minOf(size, bytes.size - body) / 2
                    return Pcm(FloatArray(count) { buf.getShort(body + it * 2) / 32768f }, rate)
                }
            }
            pos = body + size + (size and 1)
        }
        return null
    }

    private fun play(gen: Int, pcm: Pcm, pauseMs: Long, last: Boolean) {
        if (gen != generation) return
        val t = trackFor(pcm.sampleRate)
        if (t.playState != AudioTrack.PLAYSTATE_PLAYING) t.play()
        if (pauseMs > 0) {
            val silence = FloatArray((pcm.sampleRate * pauseMs / 1000).toInt())
            t.write(silence, 0, silence.size, AudioTrack.WRITE_BLOCKING)
        }
        if (gen != generation) return
        t.write(pcm.samples, 0, pcm.samples.size, AudioTrack.WRITE_BLOCKING)
        // stop() deja sonar lo que queda en el búfer y luego libera el audio (no se queda «sonando» silencio)
        if (last && gen == generation) t.stop()
    }

    private fun trackFor(sampleRate: Int): AudioTrack {
        track?.let { if (it.sampleRate == sampleRate) return it }
        track?.release()
        val format = AudioFormat.Builder()
            .setEncoding(AudioFormat.ENCODING_PCM_FLOAT)
            .setSampleRate(sampleRate)
            .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
            .build()
        val attributes = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_ASSISTANT)
            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
            .build()
        val min = AudioTrack.getMinBufferSize(sampleRate, AudioFormat.CHANNEL_OUT_MONO, AudioFormat.ENCODING_PCM_FLOAT)
        return AudioTrack.Builder()
            .setAudioAttributes(attributes)
            .setAudioFormat(format)
            .setBufferSizeInBytes(maxOf(min, sampleRate * 4 / 2))
            .setTransferMode(AudioTrack.MODE_STREAM)
            .build()
            .also { track = it }
    }
}
