package com.kyora.kyora_chat

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// Canal «kyora/location» de HERA: pedir el permiso de ubicación y encender o apagar el envío (locationService.kt).
class LocationChannel(private val activity: Activity) {
    private var pending: MethodChannel.Result? = null

    fun register(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "kyora/location").setMethodCallHandler { call, result ->
            when (call.method) {
                "status" -> result.success(
                    mapOf(
                        "granted" to LocationService.granted(activity),
                        "background" to LocationService.background(activity),
                        "configured" to LocationService.configured(activity),
                    ),
                )
                "askPermission" -> ask(
                    result,
                    ASK_LOCATION,
                    arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION),
                )
                // Android 11+ abre los ajustes para elegir «Permitir todo el tiempo»
                "askBackground" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    ask(result, ASK_BACKGROUND, arrayOf(Manifest.permission.ACCESS_BACKGROUND_LOCATION))
                } else {
                    result.success(true)
                }
                "openSettings" -> {
                    activity.startActivity(
                        Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:${activity.packageName}")),
                    )
                    result.success(null)
                }
                "start" -> {
                    val url = call.argument<String>("url")
                    val key = call.argument<String>("key")
                    val token = call.argument<String>("token")
                    if (url == null || key == null || token == null) {
                        result.error("location_bad_args", "Faltan datos.", null)
                    } else {
                        LocationService.configure(activity.applicationContext, url, key, token)
                        LocationService.start(activity.applicationContext)
                        result.success(null)
                    }
                }
                "resume" -> {
                    LocationService.start(activity.applicationContext)
                    result.success(null)
                }
                "stop" -> {
                    LocationService.stop(activity.applicationContext)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun ask(result: MethodChannel.Result, code: Int, permissions: Array<String>) {
        pending?.success(false)
        pending = result
        activity.requestPermissions(permissions, code)
    }

    /// ¿La respuesta era para este canal?
    fun onPermission(requestCode: Int, grantResults: IntArray): Boolean {
        if (requestCode != ASK_LOCATION && requestCode != ASK_BACKGROUND) return false
        pending?.success(grantResults.any { it == PackageManager.PERMISSION_GRANTED })
        pending = null
        return true
    }

    private companion object {
        const val ASK_LOCATION = 4730
        const val ASK_BACKGROUND = 4731
    }
}
