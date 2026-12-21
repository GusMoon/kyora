package com.kyora.kyora_chat

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.media.projection.MediaProjectionManager
import android.net.wifi.WifiManager
import android.provider.Settings
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.net.Inet4Address
import java.net.NetworkInterface

// El canal `kyora/tv` (lib/data/tv/): lo que el Control de las televisiones necesita de Android.
//  - multicast: el «MulticastLock», sin el cual Android descarta los paquetes SSDP con que se encuentran las teles.
//  - broadcastAddress: la dirección de difusión de la Wi-Fi, para mandar el paquete de encendido (Wake-on-LAN).
//  - castSettings: el panel de «Transmitir» del sistema (Miracast / Smart View).
//  - mirrorStart / mirrorStop / mirrorState: el espejo propio de Kyora (mirrorService.kt).
class TvChannel(private val activity: Activity) {
    private var lock: WifiManager.MulticastLock? = null
    private var pendingMirror: MethodChannel.Result? = null

    fun register(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "kyora/tv").setMethodCallHandler { call, result ->
            when (call.method) {
                "multicast" -> {
                    setMulticast(call.argument<Boolean>("on") ?: false)
                    result.success(null)
                }
                "broadcastAddress" -> result.success(broadcastAddress())
                "castSettings" -> result.success(openCast())
                "mirrorStart" -> startMirror(result)
                "mirrorStop" -> {
                    MirrorService.stop(activity)
                    result.success(null)
                }
                "mirrorState" -> result.success(MirrorService.running)
                else -> result.notImplemented()
            }
        }
    }

    private fun setMulticast(on: Boolean) {
        try {
            val wifi = activity.applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
            if (on) {
                if (lock == null) {
                    lock = wifi.createMulticastLock("kyora-tv").apply { setReferenceCounted(false) }
                }
                lock?.acquire()
            } else {
                lock?.let { if (it.isHeld) it.release() }
            }
        } catch (_: Exception) {
            // sin el bloqueo puede que no se oiga a ninguna tele, pero la app sigue
        }
    }

    // La dirección de difusión de la primera interfaz con red que la tenga (la de la Wi-Fi), p. ej. 192.168.1.255.
    private fun broadcastAddress(): String? {
        return try {
            NetworkInterface.getNetworkInterfaces().toList()
                .filter { it.isUp && !it.isLoopback }
                .flatMap { it.interfaceAddresses }
                .firstOrNull { it.address is Inet4Address && it.broadcast != null }
                ?.broadcast?.hostAddress
        } catch (_: Exception) {
            null
        }
    }

    // El panel de «Transmitir» (en Samsung, Smart View; en Pixel, Transmitir). Si el teléfono no lo tiene, devuelve false.
    private fun openCast(): Boolean {
        return try {
            activity.startActivity(Intent(Settings.ACTION_CAST_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            true
        } catch (_: ActivityNotFoundException) {
            false
        } catch (_: Exception) {
            false
        }
    }

    // Pide el permiso de captura de pantalla y, si se da, arranca el servicio. Contesta con la dirección que la tele debe abrir.
    private fun startMirror(result: MethodChannel.Result) {
        if (pendingMirror != null) {
            result.error("busy", "Ya se está pidiendo el permiso de captura.", null)
            return
        }
        if (MirrorService.running) {
            result.success(MirrorService.url(activity))
            return
        }
        val manager = activity.getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
        pendingMirror = result
        try {
            @Suppress("DEPRECATION")
            activity.startActivityForResult(manager.createScreenCaptureIntent(), REQUEST_MIRROR)
        } catch (_: Exception) {
            pendingMirror = null
            result.success(null)
        }
    }

    // MainActivity le pasa aquí el resultado del permiso de captura. true si era de este canal.
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_MIRROR) return false
        val result = pendingMirror ?: return true
        pendingMirror = null
        if (resultCode != Activity.RESULT_OK || data == null) {
            result.success(null)
            return true
        }
        val url = MirrorService.url(activity)
        if (url == null) {
            result.success(null)
            return true
        }
        MirrorService.start(activity, resultCode, data)
        result.success(url)
        return true
    }

    companion object {
        const val REQUEST_MIRROR = 4720
    }
}
