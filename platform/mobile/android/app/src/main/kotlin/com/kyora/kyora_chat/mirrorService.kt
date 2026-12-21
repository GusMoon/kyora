package com.kyora.kyora_chat

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.PixelFormat
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.Image
import android.media.ImageReader
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.IBinder
import android.util.DisplayMetrics
import java.io.ByteArrayOutputStream
import java.net.Inet4Address
import java.net.NetworkInterface
import java.net.ServerSocket
import java.net.Socket
import java.util.concurrent.atomic.AtomicBoolean

// El espejo de Kyora (modo presentación, plan B cuando «Transmitir» del sistema no sirve): captura la pantalla del móvil, la comprime a JPEG
// y la sirve por la Wi-Fi como vídeo MJPEG (`multipart/x-mixed-replace`) en el puerto 47830. La tele abre http://IP-del-móvil:47830/ en su
// navegador y la ve en grande. Sin sonido y con algo de retraso (unos 12 fotogramas por segundo, 1280 de ancho). Solo contesta a
// aparatos de la red local. Se para desde el Control de la tele (mirrorStop) o al quitar la notificación.
class MirrorService : Service() {
    private var projection: MediaProjection? = null
    private var display: VirtualDisplay? = null
    private var reader: ImageReader? = null
    private var thread: HandlerThread? = null
    private var server: ServerSocket? = null
    private val stopped = AtomicBoolean(false)
    private val lock = Object()
    private var frame: ByteArray? = null
    private var sequence = 0L
    private var lastAt = 0L

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopSelf()
            return START_NOT_STICKY
        }
        val code = intent?.getIntExtra(EXTRA_CODE, 0) ?: 0
        val data: Intent? = if (Build.VERSION.SDK_INT >= 33) intent?.getParcelableExtra(EXTRA_DATA, Intent::class.java) else {
            @Suppress("DEPRECATION")
            intent?.getParcelableExtra(EXTRA_DATA)
        }
        if (data == null || code == 0) {
            stopSelf()
            return START_NOT_STICKY
        }
        // Android 14 exige el servicio en primer plano ANTES de crear la proyección
        val notification = buildNotification()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION)
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
        try {
            begin(code, data)
            running = true
        } catch (_: Exception) {
            stopSelf()
        }
        return START_NOT_STICKY
    }

    private fun begin(code: Int, data: Intent) {
        val manager = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
        val projection = manager.getMediaProjection(code, data) ?: throw IllegalStateException("Android no dio la captura de pantalla")
        this.projection = projection
        val metrics = DisplayMetrics()
        @Suppress("DEPRECATION")
        (getSystemService(Context.WINDOW_SERVICE) as android.view.WindowManager).defaultDisplay.getRealMetrics(metrics)
        val width = minOf(WIDTH, metrics.widthPixels)
        val height = (metrics.heightPixels.toLong() * width / metrics.widthPixels).toInt()
        val handlerThread = HandlerThread("kyora-mirror").also { it.start() }
        thread = handlerThread
        val handler = Handler(handlerThread.looper)
        // Android 14: hay que registrar esta llamada antes de crear la pantalla virtual
        projection.registerCallback(object : MediaProjection.Callback() {
            override fun onStop() {
                stopSelf()
            }
        }, handler)
        val imageReader = ImageReader.newInstance(width, height, PixelFormat.RGBA_8888, 2)
        reader = imageReader
        imageReader.setOnImageAvailableListener({ source ->
            val image = try { source.acquireLatestImage() } catch (_: Exception) { null }
            if (image != null) {
                try {
                    val now = System.currentTimeMillis()
                    if (now - lastAt >= FRAME_MS) {
                        lastAt = now
                        publish(encode(image, width, height))
                    }
                } catch (_: Exception) {
                    // un fotograma perdido no importa
                } finally {
                    image.close()
                }
            }
        }, handler)
        display = projection.createVirtualDisplay(
            "kyora-mirror", width, height, metrics.densityDpi,
            DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR, imageReader.surface, null, handler,
        )
        startServer()
    }

    private fun encode(image: Image, width: Int, height: Int): ByteArray {
        val plane = image.planes[0]
        val pixel = plane.pixelStride
        val padded = plane.rowStride / pixel
        val bitmap = Bitmap.createBitmap(padded, height, Bitmap.Config.ARGB_8888)
        bitmap.copyPixelsFromBuffer(plane.buffer)
        val out = ByteArrayOutputStream()
        val visible = if (padded == width) bitmap else Bitmap.createBitmap(bitmap, 0, 0, width, height)
        visible.compress(Bitmap.CompressFormat.JPEG, QUALITY, out)
        if (visible !== bitmap) visible.recycle()
        bitmap.recycle()
        return out.toByteArray()
    }

    private fun publish(bytes: ByteArray) {
        synchronized(lock) {
            frame = bytes
            sequence++
            lock.notifyAll()
        }
    }

    private fun startServer() {
        val socket = ServerSocket(PORT)
        server = socket
        Thread({
            while (!stopped.get()) {
                val client = try { socket.accept() } catch (_: Exception) { break }
                Thread({ serve(client) }, "kyora-mirror-client").start()
            }
        }, "kyora-mirror-server").start()
    }

    // Una petición: «/» da una página que ajusta el vídeo a la pantalla; «/stream» el vídeo. Solo aparatos de la red local.
    private fun serve(client: Socket) {
        try {
            val address = client.inetAddress
            if (!(address.isSiteLocalAddress || address.isLoopbackAddress || address.isLinkLocalAddress)) return
            client.soTimeout = 5000
            val first = client.getInputStream().bufferedReader().readLine() ?: return
            val path = first.split(" ").getOrNull(1) ?: "/"
            val out = client.getOutputStream()
            if (path.startsWith("/stream")) {
                client.soTimeout = 0
                out.write(("HTTP/1.1 200 OK\r\nContent-Type: multipart/x-mixed-replace; boundary=frame\r\nCache-Control: no-cache\r\nConnection: close\r\n\r\n").toByteArray())
                var seen = -1L
                while (!stopped.get()) {
                    var next: ByteArray? = null
                    synchronized(lock) {
                        while (sequence == seen && !stopped.get()) lock.wait(1000)
                        seen = sequence
                        next = frame
                    }
                    val bytes = next
                    if (stopped.get()) break
                    if (bytes == null) continue
                    out.write(("--frame\r\nContent-Type: image/jpeg\r\nContent-Length: ${bytes.size}\r\n\r\n").toByteArray())
                    out.write(bytes)
                    out.write("\r\n".toByteArray())
                    out.flush()
                }
            } else {
                val html = "<!doctype html><html><head><meta charset=\"utf-8\"><title>Kyora</title></head>" +
                    "<body style=\"margin:0;background:#000;overflow:hidden\"><img src=\"/stream\" style=\"width:100vw;height:100vh;object-fit:contain\"></body></html>"
                val body = html.toByteArray()
                out.write(("HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: ${body.size}\r\nConnection: close\r\n\r\n").toByteArray())
                out.write(body)
                out.flush()
            }
        } catch (_: Exception) {
            // el cliente se fue
        } finally {
            try { client.close() } catch (_: Exception) {}
        }
    }

    override fun onDestroy() {
        stopped.set(true)
        running = false
        synchronized(lock) { lock.notifyAll() }
        try { server?.close() } catch (_: Exception) {}
        try { display?.release() } catch (_: Exception) {}
        try { reader?.close() } catch (_: Exception) {}
        try { projection?.stop() } catch (_: Exception) {}
        thread?.quitSafely()
        super.onDestroy()
    }

    private fun buildNotification(): Notification {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && manager.getNotificationChannel(CHANNEL_ID) == null) {
            val channel = NotificationChannel(CHANNEL_ID, "Espejo de pantalla", NotificationManager.IMPORTANCE_LOW)
            channel.description = "Aviso mientras Mobile muestra la pantalla del móvil en una televisión"
            channel.setShowBadge(false)
            manager.createNotificationChannel(channel)
        }
        val open = packageManager.getLaunchIntentForPackage(packageName) ?: Intent(this, MainActivity::class.java)
        val tap = PendingIntent.getActivity(this, 0, open, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val stop = PendingIntent.getService(
            this, 1, Intent(this, MirrorService::class.java).setAction(ACTION_STOP), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        return builder
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("Mobile · mostrando la pantalla en la tele")
            .setContentText("Toca para volver a Mobile")
            .setContentIntent(tap)
            .addAction(Notification.Action.Builder(null, "Detener", stop).build())
            .setOngoing(true)
            .setShowWhen(false)
            .build()
    }

    companion object {
        const val PORT = 47830
        private const val WIDTH = 1280
        private const val FRAME_MS = 80L // ~12 fotogramas por segundo
        private const val QUALITY = 60
        private const val CHANNEL_ID = "kyora_mirror"
        private const val NOTIFICATION_ID = 4721
        private const val ACTION_STOP = "com.kyora.kyora_chat.MIRROR_STOP"
        private const val EXTRA_CODE = "code"
        private const val EXTRA_DATA = "data"

        @Volatile
        var running = false
            private set

        fun start(context: Context, code: Int, data: Intent) {
            val intent = Intent(context, MirrorService::class.java).putExtra(EXTRA_CODE, code).putExtra(EXTRA_DATA, data)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) context.startForegroundService(intent) else context.startService(intent)
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, MirrorService::class.java))
        }

        // La dirección que debe abrir la tele: la IPv4 privada del móvil en la Wi-Fi, o null si no hay.
        fun url(context: Context): String? {
            return try {
                val ip = NetworkInterface.getNetworkInterfaces().toList()
                    .filter { it.isUp && !it.isLoopback }
                    .flatMap { it.inetAddresses.toList() }
                    .filterIsInstance<Inet4Address>()
                    .firstOrNull { it.isSiteLocalAddress }
                    ?.hostAddress
                if (ip == null) null else "http://$ip:$PORT/"
            } catch (_: Exception) {
                null
            }
        }
    }
}
