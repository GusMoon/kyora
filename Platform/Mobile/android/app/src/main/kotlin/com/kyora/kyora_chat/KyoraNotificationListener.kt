package com.kyora.kyora_chat

import android.app.ActivityOptions
import android.app.Notification
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.provider.Settings
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import androidx.core.app.NotificationManagerCompat
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

// Las notificaciones del teléfono dentro de Mobile (la campana de la barra de arriba y la tarjeta flotante). Android solo deja leerlas a
// una app que el usuario active en Ajustes > Notificaciones > Acceso a notificaciones; sin eso no llega nada.
//
// No se pasan las que no se pueden quitar (música sonando, servicios en marcha, como el propio ListenService) ni los resúmenes de grupo.
class KyoraNotificationListener : NotificationListenerService() {
    companion object {
        @Volatile
        private var instance: KyoraNotificationListener? = null

        // Quien escucha en Flutter (el EventChannel de la actividad abierta), o null con la app cerrada.
        private var sink: EventChannel.EventSink? = null

        fun enabled(context: Context): Boolean = NotificationManagerCompat.getEnabledListenerPackages(context).contains(context.packageName)

        fun configure(context: Context, engine: FlutterEngine) {
            MethodChannel(engine.dartExecutor.binaryMessenger, "kyora/notifications").setMethodCallHandler { call, result ->
                when (call.method) {
                    "enabled" -> result.success(enabled(context))
                    "openSettings" -> result.success(
                        try {
                            val intent = Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            context.startActivity(intent)
                            true
                        } catch (e: Exception) {
                            false
                        },
                    )
                    "active" -> result.success(instance?.activeList() ?: emptyList<Map<String, Any?>>())
                    "dismiss" -> result.success(instance?.dismiss(call.argument<String>("key") ?: "") ?: false)
                    "dismissAll" -> {
                        instance?.cancelAllNotifications()
                        result.success(instance != null)
                    }
                    "open" -> result.success(instance?.open(call.argument<String>("key") ?: "") ?: false)
                    else -> result.notImplemented()
                }
            }
            EventChannel(engine.dartExecutor.binaryMessenger, "kyora/notifications/stream").setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    sink = events
                    // si el servicio se desconectó (Android lo hace a veces), se le pide volver
                    if (instance == null && enabled(context)) {
                        try {
                            requestRebind(ComponentName(context, KyoraNotificationListener::class.java))
                        } catch (_: Exception) {
                        }
                    }
                }

                override fun onCancel(arguments: Any?) {
                    sink = null
                }
            })
        }
    }

    override fun onListenerConnected() {
        instance = this
        sink?.success(mapOf("type" to "reset", "items" to activeList()))
    }

    override fun onListenerDisconnected() {
        if (instance === this) instance = null
    }

    override fun onNotificationPosted(sbn: StatusBarNotification) {
        if (!keep(sbn)) return
        sink?.success(mapOf("type" to "posted", "item" to toMap(sbn)))
    }

    override fun onNotificationRemoved(sbn: StatusBarNotification) {
        sink?.success(mapOf("type" to "removed", "key" to sbn.key))
    }

    private fun keep(sbn: StatusBarNotification): Boolean {
        val n = sbn.notification ?: return false
        if (!sbn.isClearable) return false
        if (n.flags and Notification.FLAG_GROUP_SUMMARY != 0) return false
        val extras = n.extras ?: return false
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString()
        val text = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString()
        return !(title.isNullOrBlank() && text.isNullOrBlank())
    }

    private fun activeList(): List<Map<String, Any?>> = try {
        activeNotifications.filter { keep(it) }.map { toMap(it) }
    } catch (e: Exception) {
        emptyList()
    }

    private fun toMap(sbn: StatusBarNotification): Map<String, Any?> {
        val n = sbn.notification
        val extras = n.extras
        val label = try {
            packageManager.getApplicationLabel(packageManager.getApplicationInfo(sbn.packageName, 0)).toString()
        } catch (e: Exception) {
            null
        }
        val big = extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString()
        return mapOf(
            "key" to sbn.key,
            "package" to sbn.packageName,
            "app" to label,
            "title" to extras.getCharSequence(Notification.EXTRA_TITLE)?.toString(),
            "text" to (if (!big.isNullOrBlank()) big else extras.getCharSequence(Notification.EXTRA_TEXT)?.toString()),
            "time" to sbn.postTime,
            "openable" to (n.contentIntent != null),
        )
    }

    private fun dismiss(key: String): Boolean = try {
        cancelNotification(key)
        true
    } catch (e: Exception) {
        false
    }

    // Abre lo que abriría tocar la notificación en la barra de Android (y la quita si es de las que se quitan al tocarlas).
    private fun open(key: String): Boolean {
        val sbn = try {
            activeNotifications.firstOrNull { it.key == key }
        } catch (e: Exception) {
            null
        } ?: return false
        val intent = sbn.notification.contentIntent ?: return false
        return try {
            // Android 14+: quien manda el PendingIntent tiene que dar permiso para abrir la actividad (Mobile está a la vista)
            if (Build.VERSION.SDK_INT >= 34) {
                @Suppress("DEPRECATION")
                val options = ActivityOptions.makeBasic().setPendingIntentBackgroundActivityStartMode(ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOWED)
                intent.send(this, 0, null, null, null, null, options.toBundle())
            } else {
                intent.send()
            }
            if (sbn.notification.flags and Notification.FLAG_AUTO_CANCEL != 0) cancelNotification(key)
            true
        } catch (e: Exception) {
            false
        }
    }
}
