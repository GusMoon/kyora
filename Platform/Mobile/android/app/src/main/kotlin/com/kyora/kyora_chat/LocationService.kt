package com.kyora.kyora_chat

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.BatteryManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

// La ubicación en tiempo real de HERA: SOLO para quien la aceptó, y siempre a la vista (una notificación fija dice que se está
// compartiendo). Funciona sin la app ni su sesión: escribe en Supabase (hera.sql, location_report) con una clave que solo sirve
// para eso. Declarado únicamente en HERA (src/hera/AndroidManifest.xml).
class LocationService : Service(), LocationListener {
    private val handler = Handler(Looper.getMainLooper())
    private val network = Executors.newSingleThreadExecutor()
    private var last: Location? = null
    private var sentAt = 0L
    private var sent: Location? = null
    private var listening = false

    // Aunque el teléfono no se mueva, se vuelve a mandar cada minuto: así el panel sabe que sigue ahí.
    private val beat = object : Runnable {
        override fun run() {
            last?.let { send(it) }
            handler.postDelayed(this, HEARTBEAT_MS)
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val prefs = prefs(this)
        if (prefs.getString(TOKEN, null) == null) {
            stopSelf()
            return START_NOT_STICKY
        }
        // (a arrancarlo desde fuera solo se llega con permiso: esto es un reinicio de Android tras quitarlo)
        if (!granted(this)) {
            off()
            return START_NOT_STICKY
        }
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(NOTIFICATION_ID, notification(), ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION)
            } else {
                startForeground(NOTIFICATION_ID, notification())
            }
        } catch (e: Exception) {
            // sin permiso, o Android no deja arrancarlo ahora: se intenta otra vez al abrir HERA
            Log.w(TAG, "No se pudo compartir la ubicación: ${e.message}")
            stopSelf()
            return START_NOT_STICKY
        }
        listen()
        return START_STICKY
    }

    private fun listen() {
        if (listening) return
        listening = true
        val manager = getSystemService(Context.LOCATION_SERVICE) as LocationManager
        for (provider in listOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER)) {
            try {
                if (provider !in manager.allProviders) continue
                manager.requestLocationUpdates(provider, UPDATE_MS, 0f, this, Looper.getMainLooper())
                manager.getLastKnownLocation(provider)?.let { onLocationChanged(it) }
            } catch (e: SecurityException) {
                Log.w(TAG, "Sin permiso para $provider")
            } catch (e: IllegalArgumentException) {
                Log.w(TAG, "No hay $provider")
            }
        }
        handler.postDelayed(beat, HEARTBEAT_MS)
    }

    override fun onLocationChanged(location: Location) {
        val previous = last
        // una medida mucho peor (la de la red, con el GPS funcionando) no pisa a una buena y reciente
        if (previous != null && location.accuracy > previous.accuracy * 2 && ageSeconds(previous) < 60) return
        last = location
        val moved = sent?.distanceTo(location) ?: Float.MAX_VALUE
        if (moved >= MIN_METERS || SystemClock.elapsedRealtime() - sentAt >= HEARTBEAT_MS) send(location)
    }

    // Antes de Android 11 son obligatorios.
    override fun onProviderEnabled(provider: String) = Unit
    override fun onProviderDisabled(provider: String) = Unit

    @Deprecated("Deprecated in Java")
    override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) = Unit

    private fun send(location: Location) {
        val prefs = prefs(this)
        val token = prefs.getString(TOKEN, null) ?: return
        sent = location
        sentAt = SystemClock.elapsedRealtime()
        val battery = (getSystemService(Context.BATTERY_SERVICE) as BatteryManager).getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)
        val body = JSONObject()
            .put("p_token", token)
            .put("p_lat", location.latitude)
            .put("p_lng", location.longitude)
            .put("p_accuracy", location.accuracy.toDouble())
            .put("p_battery", battery)
            .put("p_age", ageSeconds(location))
        val url = prefs.getString(URL_KEY, null) ?: return
        val key = prefs.getString(API_KEY, null) ?: return
        network.execute {
            // false: la clave ya no vale (dejó de compartir o se quitó la cuenta)
            if (rpc(url, key, "location_report", body) == "false" && prefs(this).getString(TOKEN, null) == token) {
                handler.post {
                    forget(this)
                    stopSelf()
                }
            }
        }
    }

    /// Quitaron el permiso: se avisa al servidor para que el panel no enseñe una posición vieja, y se para.
    private fun off() {
        val prefs = prefs(this)
        val token = prefs.getString(TOKEN, null)
        val url = prefs.getString(URL_KEY, null)
        val key = prefs.getString(API_KEY, null)
        forget(this)
        if (token != null && url != null && key != null) {
            network.execute { rpc(url, key, "location_off", JSONObject().put("p_token", token)) }
        }
        stopSelf()
    }

    override fun onDestroy() {
        handler.removeCallbacks(beat)
        if (listening) (getSystemService(Context.LOCATION_SERVICE) as LocationManager).removeUpdates(this)
        listening = false
        network.shutdown()
        super.onDestroy()
    }

    private fun notification(): Notification {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && manager.getNotificationChannel(CHANNEL_ID) == null) {
            val channel = NotificationChannel(CHANNEL_ID, getString(R.string.location_channel), NotificationManager.IMPORTANCE_LOW)
            channel.description = getString(R.string.location_channel_description)
            channel.setShowBadge(false)
            manager.createNotificationChannel(channel)
        }
        val open = packageManager.getLaunchIntentForPackage(packageName) ?: Intent(this, MainActivity::class.java)
        val tap = PendingIntent.getActivity(this, 1, open, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        return builder
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(getString(R.string.location_title))
            .setContentText(getString(R.string.location_text))
            .setContentIntent(tap)
            .setOngoing(true)
            .setShowWhen(false)
            .build()
    }

    companion object {
        private const val TAG = "HeraLocation"
        private const val CHANNEL_ID = "com.kyora.hera.location"
        private const val NOTIFICATION_ID = 0x4C4F
        private const val UPDATE_MS = 15_000L
        private const val HEARTBEAT_MS = 60_000L
        private const val MIN_METERS = 10f
        private const val PREFS = "hera_location"
        private const val TOKEN = "token"
        private const val URL_KEY = "url"
        private const val API_KEY = "key"

        private fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

        fun granted(context: Context): Boolean =
            context.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED ||
                context.checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED

        /// «Permitir todo el tiempo»: con él puede volver a arrancar solo tras reiniciar el teléfono.
        fun background(context: Context): Boolean =
            Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
                context.checkSelfPermission(Manifest.permission.ACCESS_BACKGROUND_LOCATION) == PackageManager.PERMISSION_GRANTED

        /// ¿Tiene clave? (es decir, ¿está compartiendo en este teléfono?)
        fun configured(context: Context) = prefs(context).getString(TOKEN, null) != null

        fun configure(context: Context, url: String, key: String, token: String) {
            prefs(context).edit().putString(URL_KEY, url).putString(API_KEY, key).putString(TOKEN, token).apply()
        }

        fun forget(context: Context) {
            prefs(context).edit().clear().apply()
        }

        /// Arranca el envío si está configurado y hay permiso.
        fun start(context: Context) {
            if (!configured(context)) return
            val intent = Intent(context, LocationService::class.java)
            try {
                if (!granted(context)) return
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) context.startForegroundService(intent) else context.startService(intent)
            } catch (e: Exception) {
                Log.w(TAG, "No se pudo arrancar: ${e.message}")
            }
        }

        fun stop(context: Context) {
            forget(context)
            context.stopService(Intent(context, LocationService::class.java))
        }

        /// Llama a una función de Supabase sin sesión; devuelve lo que respondió, o null si no se pudo.
        private fun rpc(url: String, key: String, name: String, body: JSONObject): String? {
            var connection: HttpURLConnection? = null
            return try {
                connection = URL("${url.trimEnd('/')}/rest/v1/rpc/$name").openConnection() as HttpURLConnection
                connection.requestMethod = "POST"
                connection.connectTimeout = 10_000
                connection.readTimeout = 10_000
                connection.doOutput = true
                connection.setRequestProperty("apikey", key)
                connection.setRequestProperty("Content-Type", "application/json")
                connection.outputStream.use { it.write(body.toString().toByteArray()) }
                if (connection.responseCode in 200..299) connection.inputStream.bufferedReader().use { it.readText().trim() } else null
            } catch (e: Exception) {
                null // sin red: la siguiente posición lo vuelve a intentar
            } finally {
                connection?.disconnect()
            }
        }

        private fun ageSeconds(location: Location): Int =
            ((SystemClock.elapsedRealtimeNanos() - location.elapsedRealtimeNanos) / 1_000_000_000L).toInt().coerceAtLeast(0)
    }
}

/// Tras reiniciar el teléfono (o actualizar HERA) se vuelve a compartir, si ya se había aceptado. Android solo lo permite con
/// «Permitir todo el tiempo»; sin él, vuelve al abrir HERA.
class LocationBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED && intent.action != Intent.ACTION_MY_PACKAGE_REPLACED) return
        if (LocationService.background(context)) LocationService.start(context)
    }
}
