package com.kyora.kyora_chat

import android.Manifest
import android.app.Activity
import android.app.ActivityManager
import android.app.ActivityOptions
import android.bluetooth.BluetoothManager
import android.os.BatteryManager
import android.os.StatFs
import android.os.storage.StorageManager
import android.app.role.RoleManager
import android.content.ComponentName
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import androidx.core.content.FileProvider
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import android.database.Cursor
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.graphics.pdf.PdfRenderer
import android.media.AudioManager
import android.media.ExifInterface
import android.media.MediaMetadataRetriever
import android.media.MediaScannerConnection
import android.media.audiofx.Visualizer
import android.net.Uri
import android.net.wifi.WifiInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Environment
import android.os.PowerManager
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.provider.Settings
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException

// AudioServiceActivity es un FlutterActivity que además deja al reproductor hablar con su notificacion.
private const val HERA_PACKAGE = "com.kyora.hera"

class MainActivity : AudioServiceActivity() {
    // La respuesta pendiente del selector de carpeta (solo puede haber uno abierto a la vez).
    private var pendingFolder: MethodChannel.Result? = null

    // La respuesta pendiente del selector de archivos del Vault («Exportar») y a qué carpeta van a ir.
    private var pendingImport: MethodChannel.Result? = null
    private val tv = TvChannel(this)
    private val location = LocationChannel(this)
    private var importTree: String = ""
    private var importDir: String = ""
    private var importMove: Boolean = true

    // Dictar prompts por voz (ver SpeechChannel).
    private var speech: SpeechChannel? = null

    // La voz de las respuestas de los comandos de voz (ver KyoraTts).
    private var tts: KyoraTts? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        tv.register(flutterEngine)
        location.register(flutterEngine)
        speech = SpeechChannel(this).also { it.configure(flutterEngine) }
        tts = KyoraTts(this).also { it.configure(flutterEngine) }
        configureAudioLevels(flutterEngine)
        configureBackground(flutterEngine)
        configureApps(flutterEngine)
        configureSystem(flutterEngine)
        configureVault(flutterEngine)
        configureContacts(flutterEngine)
        KyoraNotificationListener.configure(applicationContext, flutterEngine)
        // Mobile se queda escuchando el Server en segundo plano (avisos de Claude Code): ver ListenService.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "kyora/listen").setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> try {
                    ListenService.start(applicationContext)
                    result.success(null)
                } catch (e: Exception) {
                    result.error("listen_failed", e.message ?: "No se pudo dejar a Mobile escuchando.", null)
                }
                "stop" -> {
                    ListenService.stop(applicationContext)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        // Guarda una canción (MP3): en la carpeta que la persona eligió con el selector de Android, o si no hay, en Música o
        // Descargas dentro de una subcarpeta. Lo usa la pantalla de música.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "kyora/music_saver").setMethodCallHandler { call, result ->
            when (call.method) {
                "save" -> try {
                    val name = call.argument<String>("name") ?: throw IOException("Falta el nombre del archivo")
                    val bytes = call.argument<ByteArray>("bytes") ?: throw IOException("Falta el contenido del archivo")
                    val treeUri = (call.argument<String>("treeUri") ?: "").trim()
                    val dirUri = (call.argument<String>("dirUri") ?: "").trim()
                    if (treeUri.isNotEmpty()) {
                        result.success(saveInTree(name, bytes, Uri.parse(treeUri), dirUri))
                    } else {
                        val base = call.argument<String>("base") ?: "music"
                        val folder = (call.argument<String>("folder") ?: "").trim().trim('/')
                        result.success(saveAudio(name, bytes, base, folder))
                    }
                } catch (e: FolderLostException) {
                    result.error("folder_lost", e.message, null)
                } catch (e: Exception) {
                    result.error("save_failed", e.message ?: "No se pudo guardar la canción.", null)
                }
                "pickFolder" -> pickFolder(result)
                "listDir" -> listDir(call.argument<String>("treeUri") ?: "", call.argument<String>("dirUri") ?: "", result)
                "createFolder" -> createFolder(
                    call.argument<String>("treeUri") ?: "",
                    call.argument<String>("parentUri") ?: "",
                    call.argument<String>("name") ?: "",
                    result,
                )
                "moveSongs" -> moveSongs(
                    call.argument<String>("treeUri") ?: "",
                    call.argument<List<String>>("uris") ?: emptyList(),
                    call.argument<String>("fromUri") ?: "",
                    call.argument<String>("toUri") ?: "",
                    result,
                )
                "deleteSongs" -> deleteSongs(call.argument<List<String>>("uris") ?: emptyList(), result)
                "renameEntry" -> renameEntry(call.argument<String>("uri") ?: "", call.argument<String>("name") ?: "", result)
                "readDurations" -> readDurations(call.argument<List<String>>("uris") ?: emptyList(), result)
                "readArt" -> readArt(call.argument<List<String>>("uris") ?: emptyList(), result)
                "prepareCover" -> inThread(result, "cover_failed", "No se pudo abrir esa imagen.") {
                    prepareCover(call.argument<String>("path") ?: "")
                }
                "storeCover" -> inThread(result, "cover_failed", "No se pudo guardar la imagen.") {
                    storeCover(call.argument<String>("key") ?: "", call.argument<ByteArray>("bytes") ?: ByteArray(0), call.argument<Boolean>("keep") ?: false)
                }
                "readFile" -> inThread(result, "read_failed", "No se pudo leer la canción.") {
                    readSong(call.argument<String>("uri") ?: "")
                }
                "writeFile" -> inThread(result, "write_failed", "No se pudo escribir en la canción.") {
                    writeSong(call.argument<String>("uri") ?: "", call.argument<ByteArray>("bytes") ?: ByteArray(0))
                    null
                }
                else -> result.notImplemented()
            }
        }
    }

    // ---------- las apps instaladas (el disco de Inicio) ----------

    // El estado del teléfono para Inicio: batería, memoria, almacenamiento, Wi-Fi y Bluetooth; y los paneles del sistema para cambiarlos
    // (desde Android 10 una app no puede encender el Wi-Fi ni el Bluetooth por su cuenta: se abre el panel del sistema).
    private fun configureSystem(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "kyora/system").setMethodCallHandler { call, result ->
            when (call.method) {
                "stats" -> try {
                    result.success(systemStats())
                } catch (e: Exception) {
                    result.error("stats_failed", "No se pudo leer el estado del teléfono.", e.message)
                }
                // El panel flotante con los interruptores del Wi-Fi y de los datos (Android 10+); antes, los ajustes del Wi-Fi.
                "openWifi", "openInternetPanel" -> result.success(openPanel(if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) Settings.Panel.ACTION_INTERNET_CONNECTIVITY else Settings.ACTION_WIFI_SETTINGS))
                "openBluetooth" -> result.success(openPanel(Settings.ACTION_BLUETOOTH_SETTINGS))
                "openNetworkSettings" -> result.success(openPanel(Settings.ACTION_WIRELESS_SETTINGS))
                "openMobileData" -> result.success(openPanel(Settings.ACTION_DATA_ROAMING_SETTINGS) || openPanel(Settings.ACTION_NETWORK_OPERATOR_SETTINGS))
                // Apagar la pantalla (doble toque de Inicio) y el menú de apagado: con el servicio de accesibilidad (KyraLockService.kt).
                "lockScreen" -> result.success(KyraLockService.lock())
                "canLockScreen" -> result.success(KyraLockService.available())
                "powerDialog" -> result.success(KyraLockService.powerDialog())
                // La linterna (comandos de voz): con CameraManager, sin pedir el permiso de la cámara.
                "setTorch" -> result.success(setTorch(call.argument<Boolean>("on") ?: false))
                // El reactor (mantener el borde derecho): el volumen de la música y el brillo de la pantalla.
                "controls" -> result.success(controls())
                "setVolume" -> result.success(setVolume(call.argument<Double>("value") ?: 0.0))
                "setBrightness" -> result.success(setBrightness(call.argument<Double>("value") ?: 0.5))
                "setAutoBrightness" -> result.success(setAutoBrightness(call.argument<Boolean>("on") ?: false))
                "openWriteSettings" -> result.success(openPanel(Settings.ACTION_MANAGE_WRITE_SETTINGS, Uri.parse("package:$packageName")) || openPanel(Settings.ACTION_MANAGE_WRITE_SETTINGS))
                "openLockSettings" -> result.success(openPanel(Settings.ACTION_ACCESSIBILITY_SETTINGS))
                // Los ajustes de Mobile en el teléfono (la salida de emergencia del desbloqueo: desde ahí se le borran los datos o se desinstala).
                "openAppDetails" -> result.success(
                    try {
                        startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        true
                    } catch (e: Exception) {
                        false
                    },
                )
                // El permiso de ubicación: solo para leer el nombre del Wi-Fi.
                "hasLocation" -> result.success(checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED)
                "askLocation" -> {
                    requestPermissions(arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION), LOCATION_REQUEST)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun systemStats(): Map<String, Any?> {
        val battery = getSystemService(Context.BATTERY_SERVICE) as BatteryManager
        val memory = ActivityManager.MemoryInfo()
        (getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager).getMemoryInfo(memory)
        val disk = StatFs(Environment.getDataDirectory().path)
        val wifi = try {
            (applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager).isWifiEnabled
        } catch (e: Exception) {
            null
        }
        val bluetooth = try {
            (getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager)?.adapter?.isEnabled
        } catch (e: Exception) {
            null
        }
        // La red. Todo sale del sistema de redes (ConnectivityManager), que no pide ningún permiso: por dónde sale ahora a internet, si hay datos
        // móviles y qué Wi-Fi hay conectado (con su IP). `WifiManager.connectionInfo` queda de respaldo para la señal y el nombre: en Android 10+
        // dice «sin red» estando conectado y no da el nombre sin el permiso de ubicación.
        var transport: String? = null
        var metered: Boolean? = null
        var mobileData: Boolean? = null
        var wifiLinked: Boolean? = null
        var wifiOnline: Boolean? = null
        var wifiInfo: WifiInfo? = null
        var ip: String? = null
        try {
            val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as android.net.ConnectivityManager
            val activeCaps = cm.activeNetwork?.let { cm.getNetworkCapabilities(it) }
            if (activeCaps != null) {
                transport = when {
                    activeCaps.hasTransport(android.net.NetworkCapabilities.TRANSPORT_WIFI) -> "wifi"
                    activeCaps.hasTransport(android.net.NetworkCapabilities.TRANSPORT_CELLULAR) -> "cellular"
                    activeCaps.hasTransport(android.net.NetworkCapabilities.TRANSPORT_ETHERNET) -> "ethernet"
                    activeCaps.hasTransport(android.net.NetworkCapabilities.TRANSPORT_BLUETOOTH) -> "bluetooth"
                    else -> "other"
                }
            }
            metered = cm.isActiveNetworkMetered
            @Suppress("DEPRECATION")
            val networks = cm.allNetworks
            // Los datos móviles: hay una red celular con salida a internet (aunque ahora se use el Wi-Fi). Es «en uso», no el interruptor.
            mobileData = networks.any { network ->
                val caps = cm.getNetworkCapabilities(network)
                caps != null && caps.hasTransport(android.net.NetworkCapabilities.TRANSPORT_CELLULAR) &&
                    caps.hasCapability(android.net.NetworkCapabilities.NET_CAPABILITY_INTERNET)
            }
            val wifiNet = networks.firstOrNull { network ->
                cm.getNetworkCapabilities(network)?.hasTransport(android.net.NetworkCapabilities.TRANSPORT_WIFI) == true
            }
            wifiLinked = wifiNet != null
            if (wifiNet != null) {
                val caps = cm.getNetworkCapabilities(wifiNet)
                wifiOnline = caps?.hasCapability(android.net.NetworkCapabilities.NET_CAPABILITY_VALIDATED)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) wifiInfo = caps?.transportInfo as? WifiInfo
                ip = cm.getLinkProperties(wifiNet)?.linkAddresses
                    ?.map { it.address }
                    ?.firstOrNull { it is java.net.Inet4Address }
                    ?.hostAddress
            }
        } catch (e: Exception) {
        }
        // El Wi-Fi al que está conectado: señal, velocidad, frecuencia y (solo con permiso de ubicación) su nombre.
        var wifiRssi: Int? = null
        var wifiLevel: Int? = null
        var wifiMbps: Int? = null
        var wifiFreq: Int? = null
        var ssid: String? = null
        try {
            val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
            @Suppress("DEPRECATION")
            val old = wm.connectionInfo
            // sin saber por el sistema de redes si hay Wi-Fi, vale lo de siempre
            val linked = wifiLinked ?: (old != null && old.networkId != -1)
            if (linked) {
                val info = wifiInfo ?: old
                val rssi = listOf(wifiInfo?.rssi, old?.rssi).firstOrNull { it != null && it > -127 }
                if (rssi != null) {
                    wifiRssi = rssi
                    @Suppress("DEPRECATION")
                    wifiLevel = WifiManager.calculateSignalLevel(rssi, 5)
                }
                val speed = listOf(wifiInfo?.linkSpeed, old?.linkSpeed).firstOrNull { it != null && it > 0 }
                if (speed != null) wifiMbps = speed
                val freq = listOf(wifiInfo?.frequency, old?.frequency).firstOrNull { it != null && it > 0 }
                if (freq != null) wifiFreq = freq
                if (ip == null && old != null) {
                    @Suppress("DEPRECATION")
                    val raw = old.ipAddress
                    if (raw != 0) ip = "${raw and 0xff}.${raw shr 8 and 0xff}.${raw shr 16 and 0xff}.${raw shr 24 and 0xff}"
                }
                for (candidate in listOf(old?.ssid, info?.ssid)) {
                    val name = candidate?.trim('"')
                    if (!name.isNullOrEmpty() && name != "<unknown ssid>") {
                        ssid = name
                        break
                    }
                }
            }
        } catch (e: Exception) {
        }
        // La compañía de los datos móviles y su señal (0 a 4); no hace falta ningún permiso.
        var carrier: String? = null
        var cellLevel: Int? = null
        try {
            val tm = getSystemService(Context.TELEPHONY_SERVICE) as android.telephony.TelephonyManager
            carrier = tm.networkOperatorName?.takeIf { it.isNotBlank() }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) cellLevel = tm.signalStrength?.level
        } catch (e: Exception) {
        }
        // La temperatura de la batería, en grados.
        val batteryTemp = try {
            val sticky = registerReceiver(null, android.content.IntentFilter(Intent.ACTION_BATTERY_CHANGED))
            sticky?.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, Int.MIN_VALUE)?.takeIf { it != Int.MIN_VALUE }?.let { it / 10.0 }
        } catch (e: Exception) {
            null
        }
        return mapOf(
            "wifiRssi" to wifiRssi,
            "wifiLevel" to wifiLevel,
            "wifiMbps" to wifiMbps,
            "wifiFreq" to wifiFreq,
            "ip" to ip,
            "ssid" to ssid,
            "carrier" to carrier,
            "cellLevel" to cellLevel,
            "batteryTemp" to batteryTemp,
            "battery" to battery.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY),
            "charging" to battery.isCharging,
            "ramTotal" to memory.totalMem,
            "ramFree" to memory.availMem,
            "storageTotal" to disk.totalBytes,
            "storageFree" to disk.availableBytes,
            "wifi" to wifi,
            "bluetooth" to bluetooth,
            "mobileData" to mobileData,
            "transport" to transport,
            "metered" to metered,
            "wifiLinked" to wifiLinked,
            "wifiOnline" to wifiOnline,
        )
    }

    private fun openPanel(action: String, data: Uri? = null): Boolean = try {
        startActivity(Intent(action).apply { if (data != null) setData(data) }.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        true
    } catch (e: Exception) {
        false
    }

    // ---------- el reactor: volumen y brillo ----------

    private val audio: AudioManager get() = getSystemService(Context.AUDIO_SERVICE) as AudioManager

    // El brillo de Android va de 0 a 255 en casi todos los teléfonos.
    private val brightnessMax = 255.0

    private fun canWriteSettings(): Boolean = Build.VERSION.SDK_INT < Build.VERSION_CODES.M || Settings.System.canWrite(this)

    private fun controls(): Map<String, Any?> {
        val volume = try {
            audio.getStreamVolume(AudioManager.STREAM_MUSIC)
        } catch (e: Exception) {
            null
        }
        val volumeMax = try {
            audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
        } catch (e: Exception) {
            null
        }
        // si la app puso su propio brillo (sin permiso para el del sistema), ese es el que se ve
        val own = window.attributes.screenBrightness
        val system = try {
            Settings.System.getInt(contentResolver, Settings.System.SCREEN_BRIGHTNESS) / brightnessMax
        } catch (e: Exception) {
            null
        }
        val auto = try {
            Settings.System.getInt(contentResolver, Settings.System.SCREEN_BRIGHTNESS_MODE) == Settings.System.SCREEN_BRIGHTNESS_MODE_AUTOMATIC
        } catch (e: Exception) {
            null
        }
        return mapOf(
            "volume" to volume,
            "volumeMax" to volumeMax,
            "brightness" to (if (own >= 0f) own.toDouble() else system?.coerceIn(0.0, 1.0)),
            "autoBrightness" to auto,
            "canWriteSettings" to canWriteSettings(),
        )
    }

    private fun setVolume(value: Double): Boolean = try {
        val max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
        audio.setStreamVolume(AudioManager.STREAM_MUSIC, (value.coerceIn(0.0, 1.0) * max).toInt(), 0)
        true
    } catch (e: Exception) {
        false
    }

    // Con permiso («Modificar ajustes del sistema») cambia el brillo de todo el teléfono; sin él, solo el de Mobile (y devuelve false).
    private fun setBrightness(value: Double): Boolean {
        val v = value.coerceIn(0.02, 1.0)
        if (canWriteSettings()) {
            return try {
                Settings.System.putInt(contentResolver, Settings.System.SCREEN_BRIGHTNESS_MODE, Settings.System.SCREEN_BRIGHTNESS_MODE_MANUAL)
                Settings.System.putInt(contentResolver, Settings.System.SCREEN_BRIGHTNESS, (v * brightnessMax).toInt())
                window.attributes = window.attributes.apply { screenBrightness = android.view.WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE }
                true
            } catch (e: Exception) {
                false
            }
        }
        window.attributes = window.attributes.apply { screenBrightness = v.toFloat() }
        return false
    }

    private fun setAutoBrightness(on: Boolean): Boolean {
        if (!canWriteSettings()) return false
        return try {
            Settings.System.putInt(
                contentResolver,
                Settings.System.SCREEN_BRIGHTNESS_MODE,
                if (on) Settings.System.SCREEN_BRIGHTNESS_MODE_AUTOMATIC else Settings.System.SCREEN_BRIGHTNESS_MODE_MANUAL,
            )
            if (on) window.attributes = window.attributes.apply { screenBrightness = android.view.WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE }
            true
        } catch (e: Exception) {
            false
        }
    }

    private fun configureApps(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "kyora/apps").setMethodCallHandler { call, result ->
            when (call.method) {
                // Las apps que se pueden abrir: `[{package, label, icon (PNG)}]`, por nombre y sin la propia Mobile.
                "listApps" -> inThread(result, "apps_failed", "No se pudieron leer las apps.") { listLaunchableApps() }
                // ¿Mobile es la pantalla de inicio del teléfono?
                "isDefaultLauncher" -> result.success(isDefaultHome())
                // Pide a Android que Mobile sea la pantalla de inicio: el aviso directo (Android 10 o más) o, si no, la lista de apps de inicio.
                "chooseLauncher" -> result.success(chooseLauncher())
                // Enciende o apaga que Mobile se ofrezca como pantalla de inicio (solo el administrador la ofrece).
                "setLauncherEnabled" -> result.success(setLauncherEnabled(call.argument<Boolean>("enabled") ?: false))
                "launch" -> try {
                    val pkg = call.argument<String>("package") ?: ""
                    val intent = packageManager.getLaunchIntentForPackage(pkg)
                    if (intent == null) {
                        result.success(false)
                    } else {
                        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        // la app entra subiendo desde abajo (prueba de la transición; `mobile_enter_bottom` está en res/anim)
                        val options = ActivityOptions.makeCustomAnimation(this, R.anim.mobile_enter_bottom, R.anim.mobile_hold)
                        startActivity(intent, options.toBundle())
                        // Android 14+ prefiere esta vía (la anterior está en desuso): se pide justo después de lanzar
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                            overrideActivityTransition(OVERRIDE_TRANSITION_OPEN, R.anim.mobile_enter_bottom, R.anim.mobile_hold)
                        }
                        result.success(true)
                    }
                } catch (e: Exception) {
                    result.success(false)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun isDefaultHome(): Boolean {
        val intent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME)
        val info = packageManager.resolveActivity(intent, PackageManager.MATCH_DEFAULT_ONLY)
        return info?.activityInfo?.packageName == packageName
    }

    // El filtro «pantalla de inicio» está en el alias HomeAlias del manifiesto (apagado de fábrica): aquí se enciende o se apaga sin
    // reiniciar la app. Apagado, Android no ofrece a Mobile como launcher (y si lo era, vuelve a su launcher anterior).
    private fun setLauncherEnabled(enabled: Boolean): Boolean = try {
        packageManager.setComponentEnabledSetting(
            ComponentName(this, "com.kyora.kyora_chat.HomeAlias"),
            if (enabled) PackageManager.COMPONENT_ENABLED_STATE_ENABLED else PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
            PackageManager.DONT_KILL_APP,
        )
        true
    } catch (e: Exception) {
        false
    }

    private fun chooseLauncher(): Boolean {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val roles = getSystemService(RoleManager::class.java)
                if (roles != null && roles.isRoleAvailable(RoleManager.ROLE_HOME) && !roles.isRoleHeld(RoleManager.ROLE_HOME)) {
                    startActivityForResult(roles.createRequestRoleIntent(RoleManager.ROLE_HOME), REQUEST_HOME_ROLE)
                    return true
                }
            }
        } catch (e: Exception) {
            // se prueba con la lista de apps de inicio
        }
        for (action in listOf(Settings.ACTION_HOME_SETTINGS, Settings.ACTION_MANAGE_DEFAULT_APPS_SETTINGS)) {
            try {
                startActivity(Intent(action).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                return true
            } catch (e: Exception) {
                // siguiente
            }
        }
        return false
    }

    private fun listLaunchableApps(): List<Map<String, Any>> {
        val query = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        val found = packageManager.queryIntentActivities(query, 0)
        val seen = HashSet<String>()
        val apps = ArrayList<Map<String, Any>>()
        for (info in found) {
            val pkg = info.activityInfo.packageName
            if (pkg == packageName || !seen.add(pkg)) continue
            val icon = try {
                iconBytes(info.loadIcon(packageManager))
            } catch (e: Exception) {
                continue
            }
            apps.add(mapOf("package" to pkg, "label" to info.loadLabel(packageManager).toString(), "icon" to icon))
        }
        apps.sortBy { (it["label"] as String).lowercase() }
        return apps
    }

    /// El icono de una app como PNG de 96 px (los iconos adaptables son vectores: se dibujan sobre un lienzo).
    private fun iconBytes(drawable: android.graphics.drawable.Drawable): ByteArray {
        val size = 96
        val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = android.graphics.Canvas(bitmap)
        drawable.setBounds(0, 0, size, size)
        drawable.draw(canvas)
        val out = ByteArrayOutputStream()
        bitmap.compress(Bitmap.CompressFormat.PNG, 100, out)
        bitmap.recycle()
        return out.toByteArray()
    }

    // ---------- qué tan fuerte suena (para los aros del reproductor) ----------

    private var visualizer: Visualizer? = null

    /// Por dónde llegan los niveles del audio a la app: del proceso, no de la actividad (el motor de Flutter
    /// sobrevive a la actividad y, si cada una tuviera el suyo, al recrearse dejarían de llegar).
    private var levelSink: EventChannel.EventSink?
        get() = LevelChannel.sink
        set(value) {
            LevelChannel.sink = value
        }
    private var pendingLevels: MethodChannel.Result? = null

    private fun configureAudioLevels(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "kyora/audio_levels").setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> startLevels(result)
                "stop" -> {
                    stopVisualizer()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "kyora/audio_levels/stream").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                levelSink = events
            }

            override fun onCancel(arguments: Any?) {
                levelSink = null
            }
        })
    }

    private fun startLevels(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            if (pendingLevels != null) {
                result.success(false)
                return
            }
            pendingLevels = result
            requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), ASK_AUDIO)
            return
        }
        result.success(startVisualizer())
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (location.onPermission(requestCode, grantResults)) return
        if (requestCode == SpeechChannel.ASK_SPEECH) {
            speech?.onPermission(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
            return
        }
        if (requestCode == ASK_CONTACTS) {
            val asked = pendingContacts ?: return
            pendingContacts = null
            asked.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
            return
        }
        if (requestCode != ASK_AUDIO) return
        val result = pendingLevels ?: return
        pendingLevels = null
        result.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED && startVisualizer())
    }

    /// Escucha la salida de audio (sesión 0: el reproductor en segundo plano no da la suya) y manda `[fuerza, bajos, ...onda]`: la fuerza del
    /// sonido de 0 a 1, la de los bajos sin normalizar y la forma de la onda de -1 a 1 en 48 puntos.
    private fun startVisualizer(): Boolean {
        if (visualizer != null) return true
        return try {
            val created = Visualizer(0)
            val range = Visualizer.getCaptureSizeRange()
            // con 1024 muestras cada banda de la FFT mide unos 45 Hz: alcanza para separar los bajos
            created.captureSize = 1024.coerceIn(range[0], range[1])
            var bass = 0.0
            created.setDataCaptureListener(object : Visualizer.OnDataCaptureListener {
                override fun onWaveFormDataCapture(source: Visualizer?, waveform: ByteArray?, samplingRate: Int) {
                    val samples = waveform ?: return
                    if (samples.isEmpty()) return
                    val points = 48
                    val frame = DoubleArray(points + 2)
                    var sum = 0.0
                    for ((i, sample) in samples.withIndex()) {
                        val centered = ((sample.toInt() and 0xff) - 128) / 128.0
                        sum += centered * centered
                        frame[2 + i * points / samples.size] += centered
                    }
                    // cada punto de la onda es la media de sus muestras
                    val perPoint = maxOf(samples.size.toDouble() / points, 1.0)
                    for (i in 2 until frame.size) frame[i] /= perPoint
                    frame[0] = Math.sqrt(sum / samples.size)
                    frame[1] = bass
                    runOnUiThread { levelSink?.success(frame) }
                }

                override fun onFftDataCapture(source: Visualizer?, fft: ByteArray?, samplingRate: Int) {
                    val data = fft ?: return
                    if (data.size < 4) return
                    // `samplingRate` viene en milihercios; la banda k mide k * muestreo / tamaño. Los pares de bytes (2k, 2k+1) son su parte real e imaginaria
                    val hzPerBand = samplingRate / 1000.0 / data.size
                    val last = (data.size / 2) - 1
                    val from = Math.ceil(45.0 / hzPerBand).toInt().coerceIn(1, last)
                    val to = Math.floor(190.0 / hzPerBand).toInt().coerceIn(from, last)
                    var total = 0.0
                    for (k in from..to) {
                        val real = data[2 * k].toDouble()
                        val imaginary = data[2 * k + 1].toDouble()
                        total += Math.sqrt(real * real + imaginary * imaginary) / 128.0
                    }
                    bass = total / (to - from + 1)
                }
            }, minOf(Visualizer.getMaxCaptureRate(), 20000), true, true)
            created.enabled = true
            visualizer = created
            true
        } catch (e: Exception) {
            stopVisualizer()
            false
        }
    }

    private fun stopVisualizer() {
        val current = visualizer ?: return
        visualizer = null
        try {
            current.enabled = false
            current.release()
        } catch (_: Exception) {
        }
    }

    // En segundo plano Android calla el sonido que lee el Visualizer y medirlo solo gasta batería: al dejar la pantalla se apaga (al volver,
    // la app lo enciende otra vez).
    override fun onStop() {
        stopVisualizer()
        super.onStop()
    }

    override fun onDestroy() {
        stopVisualizer()
        speech?.dispose()
        tts?.dispose()
        tts = null
        speech = null
        super.onDestroy()
    }

    // ---------- la barra de arriba (y la de gestos) de Android: ocultas, y salen al deslizar desde el borde ----------

    /** Esconde la barra de estado y la de navegación. Con `BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE`, deslizar desde el borde las enseña unos
     *  segundos y vuelven a esconderse solas. Android las suelta al volver de otra app, tras un diálogo o con el teclado: por eso se repite
     *  al volver y cada vez que la ventana recupera el foco. */
    private fun hideSystemBars() {
        if (packageName == HERA_PACKAGE) return // HERA deja las barras de Android a la vista
        WindowCompat.setDecorFitsSystemWindows(window, false)
        WindowCompat.getInsetsController(window, window.decorView).apply {
            systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            hide(WindowInsetsCompat.Type.systemBars())
        }
    }

    override fun onResume() {
        super.onResume()
        hideSystemBars()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) hideSystemBars()
    }

    // ---------- música en segundo plano: que Android no la detenga ----------

    /** El bloqueo de Wi-Fi vive aparte de la pantalla: sigue activo aunque la actividad se destruya mientras la música suena. */
    private object BackgroundLocks {
        private var wifi: WifiManager.WifiLock? = null

        @Suppress("DEPRECATION")
        fun wifi(context: Context, on: Boolean) {
            if (on) {
                if (wifi?.isHeld == true) return
                val manager = context.applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
                wifi = manager.createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "kyora:musica").apply {
                    setReferenceCounted(false)
                    acquire()
                }
            } else {
                wifi?.let { if (it.isHeld) it.release() }
                wifi = null
            }
        }
    }

    private fun configureBackground(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "kyora/background").setMethodCallHandler { call, result ->
            when (call.method) {
                // La música que llega por internet no se corta cuando la pantalla se apaga y el Wi-Fi quiere dormirse.
                "wifiLock" -> try {
                    BackgroundLocks.wifi(this, call.argument<Boolean>("on") == true)
                    result.success(null)
                } catch (e: Exception) {
                    result.success(null)
                }
                // ¿Android deja a la app en paz en segundo plano? (excluida de la optimización de batería)
                "batteryUnrestricted" -> {
                    val power = getSystemService(Context.POWER_SERVICE) as PowerManager
                    result.success(Build.VERSION.SDK_INT < Build.VERSION_CODES.M || power.isIgnoringBatteryOptimizations(packageName))
                }
                // Abre el aviso del sistema para excluir la app; si el teléfono no lo permite, la lista de ajustes de batería.
                "requestBatteryExemption" -> {
                    try {
                        startActivity(
                            Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:$packageName"))
                        )
                    } catch (e: Exception) {
                        try {
                            startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                        } catch (_: Exception) {
                        }
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    // ---------- carpeta elegida con el selector de Android ----------

    private class FolderLostException(message: String) : IOException(message)

    private fun pickFolder(result: MethodChannel.Result) {
        if (pendingFolder != null) {
            result.error("busy", "Ya hay un selector de carpeta abierto.", null)
            return
        }
        pendingFolder = result
        try {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                addFlags(
                    Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                        Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or Intent.FLAG_GRANT_PREFIX_URI_PERMISSION
                )
            }
            @Suppress("DEPRECATION")
            startActivityForResult(intent, PICK_FOLDER)
        } catch (e: Exception) {
            pendingFolder = null
            result.error("no_picker", "Este teléfono no tiene selector de carpetas.", null)
        }
    }

    @Deprecated("Lo usa el selector de carpeta (FlutterActivity todavía no ofrece otra forma).")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (tv.onActivityResult(requestCode, resultCode, data)) return
        if (requestCode == IMPORT_FILES) {
            finishImport(resultCode, data)
            return
        }
        if (requestCode != PICK_FOLDER) return
        val result = pendingFolder ?: return
        pendingFolder = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null) // la persona cerró el selector sin elegir
            return
        }
        try {
            // Para que el permiso siga valiendo cuando se cierre la app y se reinicie el teléfono.
            contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
            result.success(mapOf("uri" to uri.toString(), "name" to folderName(uri)))
        } catch (e: Exception) {
            result.error("pick_failed", e.message ?: "No se pudo usar esa carpeta.", null)
        }
    }

    /// El nombre que ve la persona: el de la carpeta («Música», «Mis canciones»…).
    private fun folderName(tree: Uri): String {
        val folder = DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))
        return try {
            contentResolver.query(folder, arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME), null, null, null)?.use {
                if (it.moveToFirst()) it.getString(0) else null
            } ?: "Carpeta elegida"
        } catch (e: Exception) {
            "Carpeta elegida"
        }
    }

    // ---------- carpetas: ver, crear y mover (cambios reales en el almacenamiento) ----------

    /// La dirección del documento de una carpeta: la de la raíz elegida si `dir` viene vacío.
    private fun docUri(tree: Uri, dir: String): Uri =
        if (dir.isBlank()) DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree)) else Uri.parse(dir)

    private fun isAudio(name: String, mime: String) = name.lowercase().endsWith(".mp3") || mime == "audio/mpeg"

    /// Hace el trabajo en un hilo aparte (con muchas canciones tarda) y contesta en el hilo principal.
    private fun inThread(result: MethodChannel.Result, code: String, fallback: String, work: () -> Any?) {
        Thread {
            try {
                val value = work()
                runOnUiThread { result.success(value) }
            } catch (e: FolderLostException) {
                runOnUiThread { result.error("folder_lost", e.message, null) }
            } catch (e: Throwable) {
                // también los errores (sin memoria, clases que faltan): se le dicen a la pantalla en lugar de cerrar la app
                runOnUiThread { result.error(code, e.message ?: fallback, null) }
            }
        }.start()
    }

    /// Lo que hay dentro de UNA carpeta (sin bajar a las subcarpetas): `{folders: [{uri, name, count}], songs: [{uri, name, size, modified}]}`.
    /// `count` son los .mp3 que tiene directamente cada subcarpeta.
    private fun listDir(treeUri: String, dirUri: String, result: MethodChannel.Result) {
        if (treeUri.isEmpty()) {
            result.success(mapOf("folders" to emptyList<Any>(), "songs" to emptyList<Any>()))
            return
        }
        inThread(result, "list_failed", "No se pudo leer la carpeta.") { readDir(Uri.parse(treeUri), dirUri) }
    }

    private fun childrenOf(tree: Uri, dir: Uri, columns: Array<String>, shown: String): Cursor {
        val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, DocumentsContract.getDocumentId(dir))
        val queried = try {
            contentResolver.query(children, columns, null, null, null)
        } catch (e: SecurityException) {
            throw FolderLostException("Android ya no deja leer «$shown»: elige la carpeta otra vez.")
        } catch (e: IllegalArgumentException) {
            throw FolderLostException("La carpeta «$shown» ya no existe: elige otra.")
        }
        return queried ?: throw FolderLostException("No se pudo leer «$shown»: elige la carpeta otra vez.")
    }

    private fun readDir(tree: Uri, dirUri: String): Map<String, Any?> {
        val shown = folderName(tree)
        val dir = docUri(tree, dirUri)
        val columns = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
            DocumentsContract.Document.COLUMN_SIZE,
            DocumentsContract.Document.COLUMN_LAST_MODIFIED,
        )
        val folders = mutableListOf<Map<String, Any?>>()
        val songs = mutableListOf<Map<String, Any?>>()
        childrenOf(tree, dir, columns, shown).use {
            while (it.moveToNext() && songs.size < MAX_SONGS) {
                val id = it.getString(0) ?: continue
                val name = it.getString(1) ?: continue
                val mime = it.getString(2) ?: ""
                val uri = DocumentsContract.buildDocumentUriUsingTree(tree, id).toString()
                if (mime == DocumentsContract.Document.MIME_TYPE_DIR) {
                    folders.add(mapOf("uri" to uri, "name" to name))
                } else if (isAudio(name, mime)) {
                    songs.add(
                        mapOf(
                            "uri" to uri,
                            "name" to name,
                            "size" to (if (it.isNull(3)) 0L else it.getLong(3)),
                            "modified" to (if (it.isNull(4)) 0L else it.getLong(4)),
                        )
                    )
                }
            }
        }
        // cuántas canciones tiene cada subcarpeta: se cuentan varias a la vez para que entrar sea rápido
        val pool = java.util.concurrent.Executors.newFixedThreadPool(4)
        val counted = try {
            val jobs = folders.map { f -> java.util.concurrent.Callable { f + ("count" to countSongs(tree, Uri.parse(f["uri"] as String), shown)) } }
            pool.invokeAll(jobs).map { it.get() }
        } finally {
            pool.shutdown()
        }
        return mapOf("folders" to counted, "songs" to songs)
    }

    private fun countSongs(tree: Uri, dir: Uri, shown: String): Int {
        val columns = arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME, DocumentsContract.Document.COLUMN_MIME_TYPE)
        return try {
            childrenOf(tree, dir, columns, shown).use {
                var n = 0
                while (it.moveToNext()) {
                    val mime = it.getString(1) ?: ""
                    if (mime != DocumentsContract.Document.MIME_TYPE_DIR && isAudio(it.getString(0) ?: "", mime)) n++
                }
                n
            }
        } catch (e: Exception) {
            0
        }
    }

    private fun displayName(doc: Uri): String? = try {
        contentResolver.query(doc, arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME), null, null, null)?.use {
            if (it.moveToFirst()) it.getString(0) else null
        }
    } catch (e: Exception) {
        null
    }

    /// Crea una carpeta de verdad dentro de otra (la raíz elegida si `parentUri` viene vacío). Si ya hay una con ese nombre, Android le
    /// pone «(1)».
    private fun createFolder(treeUri: String, parentUri: String, name: String, result: MethodChannel.Result) {
        inThread(result, "create_failed", "No se pudo crear la carpeta.") {
            val tree = Uri.parse(treeUri)
            val shown = folderName(tree)
            val created = try {
                DocumentsContract.createDocument(contentResolver, docUri(tree, parentUri), DocumentsContract.Document.MIME_TYPE_DIR, name)
            } catch (e: SecurityException) {
                throw FolderLostException("Android ya no deja escribir en «$shown»: elige la carpeta otra vez.")
            } catch (e: IllegalArgumentException) {
                throw FolderLostException("La carpeta «$shown» ya no existe: elige otra.")
            } catch (e: java.io.FileNotFoundException) {
                throw FolderLostException("La carpeta «$shown» ya no existe: elige otra.")
            }
            val folder = created ?: throw IOException("Android no dejó crear la carpeta «$name».")
            mapOf("uri" to folder.toString(), "name" to (displayName(folder) ?: name), "count" to 0)
        }
    }

    /// Mueve canciones de una carpeta a otra, en el almacenamiento (siguen ahí aunque se borre la app). Primero intenta el movimiento
    /// nativo de Android; si esa carpeta no lo permite (o ya hay una con ese nombre), copia el archivo y SOLO si la copia quedó completa
    /// borra el original. Devuelve `{moved: n, failed: {uri: motivo}}`.
    private fun moveSongs(treeUri: String, uris: List<String>, fromUri: String, toUri: String, result: MethodChannel.Result) {
        inThread(result, "move_failed", "No se pudo mover.") {
            val tree = Uri.parse(treeUri)
            val from = docUri(tree, fromUri)
            val to = docUri(tree, toUri)
            var moved = 0
            val failed = HashMap<String, String>()
            for (text in uris) {
                try {
                    moveOne(Uri.parse(text), from, to)
                    moved++
                } catch (e: Exception) {
                    failed[text] = e.message ?: "No se pudo mover."
                }
            }
            mapOf("moved" to moved, "failed" to failed)
        }
    }

    /// Borra canciones del almacenamiento (el permiso de la carpeta elegida incluye escribir). Devuelve `{deleted: n, failed: {uri: motivo}}`.
    private fun deleteSongs(uris: List<String>, result: MethodChannel.Result) {
        inThread(result, "delete_failed", "No se pudo borrar.") {
            var deleted = 0
            val failed = HashMap<String, String>()
            for (text in uris) {
                try {
                    if (DocumentsContract.deleteDocument(contentResolver, Uri.parse(text))) deleted++ else failed[text] = "Android no lo borró."
                } catch (e: Exception) {
                    failed[text] = e.message ?: "No se pudo borrar."
                }
            }
            mapOf("deleted" to deleted, "failed" to failed)
        }
    }

    /// Le cambia el nombre a una carpeta o a un archivo. Devuelve la dirección nueva (Android puede cambiarla al renombrar).
    private fun renameEntry(uri: String, name: String, result: MethodChannel.Result) {
        inThread(result, "rename_failed", "No se pudo cambiar el nombre.") {
            if (uri.isEmpty() || name.isBlank()) throw IOException("Falta el nombre.")
            val renamed = try {
                DocumentsContract.renameDocument(contentResolver, Uri.parse(uri), name)
            } catch (e: SecurityException) {
                throw FolderLostException("Android ya no deja escribir en esa carpeta: elígela otra vez.")
            } catch (e: java.io.FileNotFoundException) {
                throw FolderLostException("Eso ya no existe: vuelve a leer la carpeta.")
            }
            (renamed ?: throw IOException("Android no dejó cambiar el nombre a «$name».")).toString()
        }
    }

    private fun moveOne(source: Uri, from: Uri, to: Uri) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            try {
                if (DocumentsContract.moveDocument(contentResolver, source, from, to) != null) return
            } catch (_: Exception) {
                // esta carpeta no deja moverlo (o el nombre ya existe): se copia
            }
        }
        copyThenDelete(source, to)
    }

    private fun copyThenDelete(source: Uri, to: Uri) {
        copyDocument(source, to, "canción.mp3", "audio/mpeg")
        // la copia está completa: recién ahora se borra el original
        if (!DocumentsContract.deleteDocument(contentResolver, source)) throw IOException("Se copió, pero no se pudo borrar el original.")
    }

    /// Copia un documento dentro de la carpeta `to` (con su mismo nombre y tipo) y devuelve la copia. Si la copia queda a medias, la borra.
    private fun copyDocument(source: Uri, to: Uri, fallbackName: String, fallbackMime: String): Uri {
        var name = fallbackName
        var mime = fallbackMime
        var size = -1L
        contentResolver.query(
            source,
            arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME, DocumentsContract.Document.COLUMN_MIME_TYPE, DocumentsContract.Document.COLUMN_SIZE),
            null, null, null,
        )?.use {
            if (it.moveToFirst()) {
                it.getString(0)?.let { n -> name = n }
                it.getString(1)?.let { m -> mime = m }
                size = if (it.isNull(2)) -1L else it.getLong(2)
            }
        }
        val target = DocumentsContract.createDocument(contentResolver, to, mime, name) ?: throw IOException("No se pudo crear el archivo en la carpeta de destino.")
        try {
            val input = contentResolver.openInputStream(source) ?: throw IOException("No se pudo abrir el archivo.")
            val output = contentResolver.openOutputStream(target) ?: run {
                input.close()
                throw IOException("No se pudo escribir en la carpeta de destino.")
            }
            var copied = 0L
            input.use { i -> output.use { o -> copied = i.copyTo(o) } }
            if (size >= 0 && copied != size) throw IOException("La copia quedó incompleta.")
        } catch (e: Exception) {
            try {
                DocumentsContract.deleteDocument(contentResolver, target) // no dejar una copia a medias
            } catch (_: Exception) {
            }
            throw e
        }
        return target
    }

    /// Lo que dura cada archivo: `{uri: milisegundos}`. Lee los metadatos del .mp3 en un hilo aparte; los archivos que no se
    /// puedan leer se saltan (la lista sigue sin su duración).
    private fun readDurations(uris: List<String>, result: MethodChannel.Result) {
        Thread {
            val found = HashMap<String, Long>()
            for (text in uris) {
                val retriever = MediaMetadataRetriever()
                try {
                    retriever.setDataSource(this, Uri.parse(text))
                    val millis = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull()
                    if (millis != null && millis > 0) found[text] = millis
                } catch (_: Exception) {
                } finally {
                    try {
                        retriever.release()
                    } catch (_: Exception) {
                    }
                }
            }
            runOnUiThread { result.success(found) }
        }.start()
    }

    /// La carátula incrustada de cada .mp3, reducida a ~96 px y guardada en la caché de la app: `{uri: ruta}`. Lo ya leído se
    /// reutiliza (y los que no traen carátula quedan marcados para no volver a abrirlos).
    private fun readArt(uris: List<String>, result: MethodChannel.Result) {
        Thread {
            val dir = File(cacheDir, "art").apply { mkdirs() }
            val found = HashMap<String, String>()
            for (text in uris) {
                val name = hashName(text)
                val image = File(dir, "$name-1200.jpg")
                File(dir, "$name-600.jpg").delete() // la versión pequeña de antes
                val none = File(dir, "$name.none")
                if (image.exists()) {
                    found[text] = image.absolutePath
                    continue
                }
                if (none.exists()) continue
                val retriever = MediaMetadataRetriever()
                try {
                    retriever.setDataSource(this, Uri.parse(text))
                    val bytes = retriever.embeddedPicture
                    val bitmap = bytes?.let { BitmapFactory.decodeByteArray(it, 0, it.size) }
                    if (bitmap == null) {
                        none.createNewFile()
                    } else {
                        // es el fondo del reproductor: tal cual si cabe (sin perder calidad), y solo si es enorme se reduce a 1200 px
                        val scale = 1200f / maxOf(bitmap.width, bitmap.height)
                        if (scale >= 1f) {
                            image.writeBytes(bytes)
                        } else {
                            val small = Bitmap.createScaledBitmap(bitmap, (bitmap.width * scale).toInt().coerceAtLeast(1), (bitmap.height * scale).toInt().coerceAtLeast(1), true)
                            image.outputStream().use { small.compress(Bitmap.CompressFormat.JPEG, 90, it) }
                        }
                        found[text] = image.absolutePath
                    }
                } catch (_: Exception) {
                } finally {
                    try {
                        retriever.release()
                    } catch (_: Exception) {
                    }
                }
            }
            runOnUiThread { result.success(found) }
        }.start()
    }

    private fun hashName(text: String) =
        java.security.MessageDigest.getInstance("SHA-1").digest(text.toByteArray()).joinToString("") { "%02x".format(it) }

    // ---------- cambiar la carátula de una canción ----------

    /// La imagen elegida lista para usarse de carátula: JPEG, derecha (las fotos guardan su giro aparte) y de 1200 px como mucho.
    private fun prepareCover(path: String): ByteArray {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        val longest = maxOf(bounds.outWidth, bounds.outHeight)
        if (longest <= 0) throw IOException("No se pudo abrir esa imagen.")
        var sample = 1
        while (longest / (sample * 2) >= COVER_SIDE) sample *= 2
        val decoded = BitmapFactory.decodeFile(path, BitmapFactory.Options().apply { inSampleSize = sample })
            ?: throw IOException("No se pudo abrir esa imagen.")
        val degrees = when (ExifInterface(path).getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)) {
            ExifInterface.ORIENTATION_ROTATE_90 -> 90f
            ExifInterface.ORIENTATION_ROTATE_180 -> 180f
            ExifInterface.ORIENTATION_ROTATE_270 -> 270f
            else -> 0f
        }
        val scale = minOf(1f, COVER_SIDE.toFloat() / maxOf(decoded.width, decoded.height))
        val matrix = Matrix().apply {
            postScale(scale, scale)
            postRotate(degrees)
        }
        val ready = Bitmap.createBitmap(decoded, 0, 0, decoded.width, decoded.height, matrix, true)
        return ByteArrayOutputStream().also { ready.compress(Bitmap.CompressFormat.JPEG, 88, it) }.toByteArray()
    }

    /// Guarda una imagen con un nombre nuevo cada vez (quien la enseña la reconoce por su ruta: con la misma ruta seguiría viendo la de
    /// antes) y borra la anterior de esa canción. Con `keep`, donde Android no la borra por su cuenta.
    private fun storeCover(key: String, bytes: ByteArray, keep: Boolean): String {
        val dir = File(if (keep) filesDir else cacheDir, "covers").apply { mkdirs() }
        val name = hashName(key)
        dir.listFiles { file -> file.name.startsWith("$name-") }?.forEach { it.delete() }
        val file = File(dir, "$name-${System.currentTimeMillis()}.jpg")
        file.writeBytes(bytes)
        return file.absolutePath
    }

    private fun readSong(text: String): ByteArray = try {
        contentResolver.openInputStream(Uri.parse(text))?.use { it.readBytes() } ?: throw IOException("No se pudo abrir la canción.")
    } catch (e: SecurityException) {
        throw FolderLostException("Android ya no deja leer esa canción: elige la carpeta otra vez.")
    }

    /// Reescribe el archivo de la canción. Si algo sale mal, o lo escrito no es exactamente lo que se pidió, deja el contenido de antes.
    private fun writeSong(text: String, bytes: ByteArray) {
        val uri = Uri.parse(text)
        val backup = File.createTempFile("cancion", ".bak", cacheDir)
        try {
            backup.writeBytes(readSong(text))
            try {
                contentResolver.openOutputStream(uri, "wt")?.use { it.write(bytes) } ?: throw IOException("No se pudo abrir la canción para escribir.")
                if (!readSong(text).contentEquals(bytes)) throw IOException("La canción no quedó bien escrita.")
            } catch (e: SecurityException) {
                throw FolderLostException("Android ya no deja escribir en esa canción: elige la carpeta otra vez.")
            } catch (e: Exception) {
                contentResolver.openOutputStream(uri, "wt")?.use { out -> backup.inputStream().use { it.copyTo(out) } }
                throw e
            }
            // lo que se había leído de este archivo ya no vale
            val art = File(cacheDir, "art")
            val name = hashName(text)
            File(art, "$name-1200.jpg").delete()
            File(art, "$name.none").delete()
        } finally {
            backup.delete()
        }
    }

    /// Crea el archivo dentro de la carpeta elegida. Si ya hay uno con ese nombre, Android le pone «(1)».
    /// Guarda en la carpeta elegida o, con `dirUri`, dentro de una de sus carpetas (un álbum).
    private fun saveInTree(name: String, bytes: ByteArray, tree: Uri, dirUri: String = ""): String {
        val parent = docUri(tree, dirUri)
        val shown = if (dirUri.isBlank()) folderName(tree) else (displayName(Uri.parse(dirUri)) ?: folderName(tree))
        val created = try {
            DocumentsContract.createDocument(contentResolver, parent, "audio/mpeg", name)
        } catch (e: SecurityException) {
            throw FolderLostException("Android ya no deja escribir en «$shown»: elige la carpeta otra vez.")
        } catch (e: IllegalArgumentException) {
            throw FolderLostException("La carpeta «$shown» ya no existe: elige otra.")
        } catch (e: java.io.FileNotFoundException) {
            throw FolderLostException("La carpeta «$shown» ya no existe: elige otra.")
        }
        val file = created ?: throw FolderLostException("No se pudo crear el archivo en «$shown»: elige la carpeta otra vez.")
        try {
            contentResolver.openOutputStream(file)?.use { it.write(bytes) } ?: throw IOException("No se pudo abrir el archivo en «$shown»")
        } catch (e: Exception) {
            try {
                DocumentsContract.deleteDocument(contentResolver, file) // no dejar un archivo a medias
            } catch (_: Exception) {
            }
            throw e
        }
        return shown
    }

    // ---------- Música o Descargas (sin carpeta elegida) ----------

    /// Devuelve «Música/Kyora»: dónde quedó, para enseñárselo a la persona.
    private fun saveAudio(name: String, bytes: ByteArray, base: String, folder: String): String {
        val download = base == "download"
        val baseDir = if (download) Environment.DIRECTORY_DOWNLOADS else Environment.DIRECTORY_MUSIC
        val relative = if (folder.isEmpty()) baseDir else "$baseDir/$folder"
        val shown = (if (download) "Descargas" else "Música") + (if (folder.isEmpty()) "" else "/$folder")

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            // Android 10 y posteriores: MediaStore, sin pedir permisos. La canción sale también en el reproductor.
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, name)
                put(MediaStore.MediaColumns.MIME_TYPE, "audio/mpeg")
                put(MediaStore.MediaColumns.RELATIVE_PATH, relative)
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
            val collection = if (download) MediaStore.Downloads.EXTERNAL_CONTENT_URI else MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
            val resolver = contentResolver
            val uri = resolver.insert(collection, values) ?: throw IOException("Android no dejó crear el archivo en $shown")
            try {
                resolver.openOutputStream(uri)?.use { it.write(bytes) } ?: throw IOException("No se pudo abrir el archivo en $shown")
                values.clear()
                values.put(MediaStore.MediaColumns.IS_PENDING, 0)
                resolver.update(uri, values, null, null)
            } catch (e: Exception) {
                resolver.delete(uri, null, null) // no dejar un archivo a medias
                throw e
            }
        } else {
            // Android 9 y anteriores: se escribe directo (necesita el permiso de almacenamiento del manifiesto).
            val dir = File(Environment.getExternalStoragePublicDirectory(baseDir), folder)
            if (!dir.exists() && !dir.mkdirs()) throw IOException("No se pudo crear la carpeta $shown")
            val file = File(dir, name)
            file.writeBytes(bytes)
            MediaScannerConnection.scanFile(this, arrayOf(file.absolutePath), arrayOf("audio/mpeg"), null)
        }
        return shown
    }

    /// Enciende o apaga la linterna (la de la primera cámara con flash). `false` si el teléfono no tiene o está ocupada.
    private fun setTorch(on: Boolean): Boolean = try {
        val cameras = getSystemService(Context.CAMERA_SERVICE) as android.hardware.camera2.CameraManager
        val id = cameras.cameraIdList.firstOrNull {
            cameras.getCameraCharacteristics(it).get(android.hardware.camera2.CameraCharacteristics.FLASH_INFO_AVAILABLE) == true
        }
        if (id == null) false else {
            cameras.setTorchMode(id, on)
            true
        }
    } catch (e: Exception) {
        false
    }

    private fun startIntent(intent: Intent): Boolean = try {
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        startActivity(intent)
        true
    } catch (e: Exception) {
        false
    }

    // ---------- el Vault: ver las carpetas y los archivos de una carpeta elegida ----------

    private fun configureVault(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "kyora/vault").setMethodCallHandler { call, result ->
            when (call.method) {
                "pickFolder" -> pickFolder(result)
                "list" -> inThread(result, "list_failed", "No se pudo leer la carpeta.") {
                    vaultList(Uri.parse(call.argument<String>("treeUri") ?: ""), call.argument<String>("dirUri") ?: "")
                }
                "read" -> inThread(result, "read_failed", "No se pudo leer el archivo.") { vaultRead(call.argument<String>("uri") ?: "") }
                "thumb" -> inThread(result, "thumb_failed", "No se pudo abrir esa imagen.") {
                    vaultThumb(call.argument<String>("uri") ?: "", call.argument<Int>("side") ?: 480, call.argument<String>("mime") ?: "")
                }
                "open" -> result.success(vaultOpen(call.argument<String>("uri") ?: "", call.argument<String>("mime") ?: ""))
                "pdf" -> inThread(result, "pdf_failed", "No se pudo abrir el PDF.") {
                    vaultPdf(call.argument<String>("uri") ?: "", call.argument<Int>("page") ?: 0, call.argument<Int>("width") ?: 1200)
                }
                "import" -> vaultImport(
                    call.argument<String>("treeUri") ?: "",
                    call.argument<String>("dirUri") ?: "",
                    call.argument<Boolean>("move") ?: true,
                    result,
                )
                "rename" -> renameEntry(call.argument<String>("uri") ?: "", call.argument<String>("name") ?: "", result)
                "share" -> result.success(vaultShare(call.argument<String>("uri") ?: "", call.argument<String>("mime") ?: "", call.argument<String>("name") ?: ""))
                "hasAllFiles" -> result.success(hasAllFiles())
                "askAllFiles" -> result.success(askAllFiles())
                "volumes" -> result.success(storageVolumes())
                "scan" -> {
                    // lo que se movió, copió o borró: que la galería y las demás apps se enteren
                    val paths = call.argument<List<String>>("paths") ?: emptyList()
                    if (paths.isNotEmpty()) MediaScannerConnection.scanFile(applicationContext, paths.toTypedArray(), null, null)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    /// Lo que hay dentro de UNA carpeta (sin bajar a las subcarpetas): `[{uri, name, dir, mime, size, modified}]`, de todo tipo.
    private fun vaultList(tree: Uri, dirUri: String): List<Map<String, Any?>> {
        val shown = folderName(tree)
        val dir = docUri(tree, dirUri)
        val columns = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
            DocumentsContract.Document.COLUMN_SIZE,
            DocumentsContract.Document.COLUMN_LAST_MODIFIED,
        )
        val found = ArrayList<Map<String, Any?>>()
        childrenOf(tree, dir, columns, shown).use {
            while (it.moveToNext() && found.size < MAX_VAULT) {
                val id = it.getString(0) ?: continue
                val name = it.getString(1) ?: continue
                val mime = it.getString(2) ?: ""
                found.add(
                    mapOf(
                        "uri" to DocumentsContract.buildDocumentUriUsingTree(tree, id).toString(),
                        "name" to name,
                        "dir" to (mime == DocumentsContract.Document.MIME_TYPE_DIR),
                        "mime" to mime,
                        "size" to (if (it.isNull(3)) 0L else it.getLong(3)),
                        "modified" to (if (it.isNull(4)) 0L else it.getLong(4)),
                    )
                )
            }
        }
        return found
    }

    /// Si Mobile puede leer todas las carpetas por su ruta (Android 11+: «acceso a todos los archivos»; antes, el permiso de almacenamiento).
    private fun hasAllFiles(): Boolean =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) Environment.isExternalStorageManager()
        else checkSelfPermission(Manifest.permission.READ_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED

    /// Abre la pantalla de Android para dar ese permiso (o lo pide, en Android 10 y anteriores).
    private fun askAllFiles(): Boolean {
        if (hasAllFiles()) return true
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val mine = Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION, Uri.parse("package:$packageName"))
            return startIntent(mine) || startIntent(Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION))
        }
        requestPermissions(arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE, Manifest.permission.WRITE_EXTERNAL_STORAGE), FILES_REQUEST)
        return true
    }

    /// Los almacenamientos montados (el interno y las tarjetas): `[{path, name}]`.
    private fun storageVolumes(): List<Map<String, String>> {
        val out = ArrayList<Map<String, String>>()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val manager = getSystemService(Context.STORAGE_SERVICE) as StorageManager
            for (volume in manager.storageVolumes) {
                if (volume.state != Environment.MEDIA_MOUNTED) continue
                val dir = volume.directory ?: continue
                out.add(mapOf("path" to dir.absolutePath, "name" to (if (volume.isPrimary) "Almacenamiento interno" else volume.getDescription(this))))
            }
        }
        if (out.isEmpty()) out.add(mapOf("path" to Environment.getExternalStorageDirectory().absolutePath, "name" to "Almacenamiento interno"))
        return out
    }

    /// Una dirección para leer: las rutas (`/storage/…`) como archivo; lo demás, tal cual.
    private fun readableUri(text: String): Uri = if (text.startsWith("/")) Uri.fromFile(File(text)) else Uri.parse(text)

    /// Una dirección que otra app pueda abrir: las rutas pasan por el FileProvider de Kyora.
    private fun shareableUri(text: String): Uri =
        if (text.startsWith("/")) FileProvider.getUriForFile(this, "$packageName.kyorafiles", File(text)) else Uri.parse(text)

    /// El archivo entero, tal cual (así se ve la imagen original).
    private fun vaultRead(text: String): ByteArray = try {
        contentResolver.openInputStream(readableUri(text))?.use { it.readBytes() } ?: throw IOException("No se pudo abrir el archivo.")
    } catch (e: SecurityException) {
        throw FolderLostException("Android ya no deja leer ese archivo: elige la carpeta otra vez.")
    }

    /// La imagen reducida (de `side` px como mucho) para la cuadrícula, derecha y sin ningún efecto. Las que pueden tener transparencia
    /// (PNG, WebP, GIF) siguen en PNG; el resto, en JPEG.
    private fun vaultThumb(text: String, side: Int, mime: String): ByteArray {
        val uri = readableUri(text)
        try {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, bounds) }
            val longest = maxOf(bounds.outWidth, bounds.outHeight)
            if (longest <= 0) throw IOException("No se pudo abrir esa imagen.")
            var sample = 1
            while (longest / (sample * 2) >= side) sample *= 2
            val decoded = contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, BitmapFactory.Options().apply { inSampleSize = sample }) }
                ?: throw IOException("No se pudo abrir esa imagen.")
            val degrees = try {
                contentResolver.openInputStream(uri)?.use { stream ->
                    when (ExifInterface(stream).getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)) {
                        ExifInterface.ORIENTATION_ROTATE_90 -> 90f
                        ExifInterface.ORIENTATION_ROTATE_180 -> 180f
                        ExifInterface.ORIENTATION_ROTATE_270 -> 270f
                        else -> 0f
                    }
                } ?: 0f
            } catch (e: Exception) {
                0f
            }
            val ready = if (degrees == 0f) decoded else Bitmap.createBitmap(decoded, 0, 0, decoded.width, decoded.height, Matrix().apply { postRotate(degrees) }, true)
            val alpha = mime.contains("png") || mime.contains("webp") || mime.contains("gif")
            return ByteArrayOutputStream().also {
                if (alpha) ready.compress(Bitmap.CompressFormat.PNG, 100, it) else ready.compress(Bitmap.CompressFormat.JPEG, 92, it)
            }.toByteArray()
        } catch (e: SecurityException) {
            throw FolderLostException("Android ya no deja leer esa imagen: elige la carpeta otra vez.")
        }
    }

    /// Una página de un PDF (del teléfono o bajado a una ruta) pintada sobre blanco: `{count, png}`.
    private fun vaultPdf(text: String, page: Int, width: Int): Map<String, Any> {
        val descriptor = try {
            contentResolver.openFileDescriptor(readableUri(text), "r")
        } catch (e: SecurityException) {
            throw FolderLostException("Android ya no deja leer ese archivo: elige la carpeta otra vez.")
        } ?: throw IOException("No se pudo abrir el PDF.")
        val renderer = PdfRenderer(descriptor)
        try {
            val count = renderer.pageCount
            if (count <= 0) throw IOException("El PDF no tiene páginas.")
            val sheet = renderer.openPage(page.coerceIn(0, count - 1))
            try {
                val w = width.coerceIn(200, 2400)
                val h = maxOf(1, (w.toFloat() * sheet.height / maxOf(1, sheet.width)).toInt())
                val bitmap = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
                bitmap.eraseColor(android.graphics.Color.WHITE)
                sheet.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                val png = ByteArrayOutputStream().also { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }.toByteArray()
                bitmap.recycle()
                return mapOf("count" to count, "png" to png)
            } finally {
                sheet.close()
            }
        } finally {
            renderer.close()
            descriptor.close()
        }
    }

    /// «Exportar»: abre el selector de archivos del sistema (el almacenamiento interno, la tarjeta, un USB u otras apps de archivos) para elegir
    /// varios, los copia en la carpeta `dirUri` del Vault (la raíz si viene vacía) y, con `move`, borra los originales cuando la copia quedó
    /// completa. Devuelve `{copied: n, moved: n, failed: {nombre: motivo}}`, o `null` si se cerró el selector sin elegir.
    private fun vaultImport(treeUri: String, dirUri: String, move: Boolean, result: MethodChannel.Result) {
        if (treeUri.isEmpty()) {
            result.error("no_vault", "Elige primero la carpeta del Vault en Configuración.", null)
            return
        }
        if (pendingImport != null) {
            result.error("busy", "Ya hay un selector de archivos abierto.", null)
            return
        }
        pendingImport = result
        importTree = treeUri
        importDir = dirUri
        importMove = move
        try {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "*/*"
                putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
            }
            @Suppress("DEPRECATION")
            startActivityForResult(intent, IMPORT_FILES)
        } catch (e: Exception) {
            pendingImport = null
            result.error("no_picker", "Este teléfono no tiene selector de archivos.", null)
        }
    }

    private fun finishImport(resultCode: Int, data: Intent?) {
        val result = pendingImport ?: return
        pendingImport = null
        val picked = ArrayList<Uri>()
        data?.clipData?.let { clip -> for (i in 0 until clip.itemCount) clip.getItemAt(i).uri?.let { picked.add(it) } }
        data?.data?.let { if (picked.isEmpty()) picked.add(it) }
        if (resultCode != Activity.RESULT_OK || picked.isEmpty()) {
            result.success(null) // la persona cerró el selector sin elegir
            return
        }
        val move = importMove
        if (importTree.startsWith("/")) {
            importToPath(picked, importDir.ifEmpty { importTree }, move, result)
            return
        }
        val tree = Uri.parse(importTree)
        val into = docUri(tree, importDir)
        Thread {
            var copied = 0
            var moved = 0
            val failed = HashMap<String, String>()
            for (uri in picked) {
                val shown = displayName(uri) ?: uri.lastPathSegment ?: "archivo"
                try {
                    copyDocument(uri, into, shown, "application/octet-stream")
                    copied++
                    if (move) {
                        try {
                            if (DocumentsContract.deleteDocument(contentResolver, uri)) moved++
                        } catch (_: Exception) {
                            // el almacenamiento de origen no deja borrar: queda copiado, no movido
                        }
                    }
                } catch (e: SecurityException) {
                    failed[shown] = "Android no dejó escribir en la carpeta del Vault."
                } catch (e: Exception) {
                    failed[shown] = e.message ?: "No se pudo copiar."
                }
            }
            runOnUiThread { result.success(mapOf("copied" to copied, "moved" to moved, "failed" to failed)) }
        }.start()
    }

    /// «Exportar» a una carpeta por su ruta: copia cada archivo elegido (con otro nombre si ya hay uno igual) y, con `move`, borra el original.
    private fun importToPath(picked: List<Uri>, dir: String, move: Boolean, result: MethodChannel.Result) {
        Thread {
            var copied = 0
            var moved = 0
            val failed = HashMap<String, String>()
            val folder = File(dir)
            for (uri in picked) {
                val shown = displayName(uri) ?: uri.lastPathSegment ?: "archivo"
                try {
                    var target = File(folder, shown)
                    var n = 1
                    val dot = shown.lastIndexOf('.')
                    while (target.exists()) {
                        target = File(folder, if (dot > 0) "${shown.substring(0, dot)} ($n)${shown.substring(dot)}" else "$shown ($n)")
                        n++
                    }
                    contentResolver.openInputStream(uri)?.use { input -> target.outputStream().use { input.copyTo(it) } } ?: throw IOException("No se pudo leer «$shown».")
                    MediaScannerConnection.scanFile(this, arrayOf(target.absolutePath), null, null)
                    copied++
                    if (move) {
                        try {
                            if (DocumentsContract.deleteDocument(contentResolver, uri)) moved++
                        } catch (_: Exception) {
                        }
                    }
                } catch (e: Exception) {
                    failed[shown] = e.message ?: "No se pudo copiar."
                }
            }
            runOnUiThread { result.success(mapOf("copied" to copied, "moved" to moved, "failed" to failed)) }
        }.start()
    }

    /// Manda el archivo a otra app (mensajes, correo, WhatsApp…) con el menú de compartir del sistema.
    private fun vaultShare(text: String, mime: String, name: String): Boolean {
        if (text.isEmpty()) return false
        val stream = try { shareableUri(text) } catch (e: Exception) { return false }
        val send = Intent(Intent.ACTION_SEND).apply {
            type = if (mime.isEmpty()) "*/*" else mime
            putExtra(Intent.EXTRA_STREAM, stream)
            if (name.isNotEmpty()) putExtra(Intent.EXTRA_TITLE, name)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        return startIntent(Intent.createChooser(send, name.ifEmpty { "Compartir" }).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
    }

    /// Abre el archivo con la app del teléfono que sepa verlo.
    private fun vaultOpen(text: String, mime: String): Boolean {
        val data = try { shareableUri(text) } catch (e: Exception) { return false }
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(data, if (mime.isEmpty()) "*/*" else mime)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        return startIntent(intent)
    }

    // ---------- Contactos: los del teléfono, llamar y abrir el chat de WhatsApp ----------

    // La respuesta pendiente del permiso de contactos.
    private var pendingContacts: MethodChannel.Result? = null

    private fun configureContacts(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "kyora/contacts").setMethodCallHandler { call, result ->
            when (call.method) {
                "hasPermission" -> result.success(hasContactsPermission())
                "request" -> when {
                    hasContactsPermission() -> result.success(true)
                    pendingContacts != null -> result.error("busy", "Ya se está pidiendo el permiso.", null)
                    else -> {
                        pendingContacts = result
                        requestPermissions(arrayOf(Manifest.permission.READ_CONTACTS), ASK_CONTACTS)
                    }
                }
                "list" -> inThread(result, "contacts_failed", "No se pudieron leer los contactos.") { listContacts() }
                // Se abre el marcador con el número ya escrito (sin pedir permiso de llamadas: la persona da el último toque).
                "call" -> result.success(startIntent(Intent(Intent.ACTION_DIAL, Uri.parse("tel:" + Uri.encode(call.argument<String>("number") ?: "")))))
                "whatsapp" -> result.success(openWhatsApp(call.argument<String>("number") ?: ""))
                else -> result.notImplemented()
            }
        }
    }

    private fun hasContactsPermission() = checkSelfPermission(Manifest.permission.READ_CONTACTS) == PackageManager.PERMISSION_GRANTED

    /// Los contactos con teléfono, por nombre: `[{id, name, phones: [...]}]` (uno por persona, con todos sus números sin repetir).
    private fun listContacts(): List<Map<String, Any>> {
        if (!hasContactsPermission()) throw SecurityException("Falta el permiso de contactos.")
        val phone = android.provider.ContactsContract.CommonDataKinds.Phone.CONTENT_URI
        val columns = arrayOf(
            android.provider.ContactsContract.CommonDataKinds.Phone.CONTACT_ID,
            android.provider.ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME,
            android.provider.ContactsContract.CommonDataKinds.Phone.NUMBER,
        )
        val people = LinkedHashMap<Long, HashMap<String, Any>>()
        contentResolver.query(phone, columns, null, null, "${android.provider.ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME} COLLATE NOCASE ASC")?.use {
            while (it.moveToNext()) {
                val id = it.getLong(0)
                val name = it.getString(1) ?: continue
                val number = it.getString(2)?.trim() ?: continue
                if (number.isEmpty()) continue
                val person = people.getOrPut(id) { hashMapOf("id" to id.toString(), "name" to name, "phones" to ArrayList<String>()) }
                @Suppress("UNCHECKED_CAST")
                val phones = person["phones"] as ArrayList<String>
                val digits = number.filter { c -> c.isDigit() }
                if (phones.none { p -> p.filter { c -> c.isDigit() } == digits }) phones.add(number)
            }
        }
        return people.values.toList()
    }

    /// Abre el chat de WhatsApp con ese número (solo cifras, con el prefijo del país). Primero WhatsApp y, si no, WhatsApp Business o el
    /// navegador.
    private fun openWhatsApp(digits: String): Boolean {
        if (digits.isEmpty()) return false
        val link = Uri.parse("https://wa.me/$digits")
        for (pack in listOf("com.whatsapp", "com.whatsapp.w4b")) {
            if (startIntent(Intent(Intent.ACTION_VIEW, link).setPackage(pack))) return true
        }
        return startIntent(Intent(Intent.ACTION_VIEW, link))
    }

    private companion object {
        const val PICK_FOLDER = 4711
        const val IMPORT_FILES = 4715
        const val REQUEST_HOME_ROLE = 4713
        const val ASK_AUDIO = 4712
        const val ASK_CONTACTS = 4714
        const val LOCATION_REQUEST = 4716
        const val FILES_REQUEST = 4717
        const val MAX_VAULT = 5000
        const val MAX_SONGS = 3000
        const val COVER_SIDE = 1200
    }
}

/// El canal de los niveles del audio, uno por proceso (ver `MainActivity.levelSink`).
private object LevelChannel {
    @Volatile var sink: EventChannel.EventSink? = null
}
