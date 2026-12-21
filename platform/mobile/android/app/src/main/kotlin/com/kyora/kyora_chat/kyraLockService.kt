package com.kyora.kyora_chat

import android.accessibilityservice.AccessibilityService
import android.content.Intent
import android.os.Build
import android.view.accessibility.AccessibilityEvent

/**
 * El servicio de accesibilidad de Kyora: **solo** sirve para apagar la pantalla con el doble toque de Inicio (y abrir el menú de apagado
 * por voz) (Android no deja a una app
 * apagarla de otra forma sin ser administrador del dispositivo, y así la huella y el rostro siguen funcionando al desbloquear). No lee
 * ningún evento ni el contenido de las ventanas (ver `res/xml/kyra_lock_service.xml`). La persona lo activa una vez en
 * Ajustes > Accesibilidad.
 */
class KyraLockService : AccessibilityService() {
    override fun onServiceConnected() {
        super.onServiceConnected()
        instance = this
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {}

    override fun onInterrupt() {}

    override fun onUnbind(intent: Intent?): Boolean {
        if (instance === this) instance = null
        return super.onUnbind(intent)
    }

    override fun onDestroy() {
        if (instance === this) instance = null
        super.onDestroy()
    }

    companion object {
        /** El servicio conectado ahora (activado por la persona), o `null`. */
        @Volatile
        var instance: KyraLockService? = null
            private set

        /** ¿Se puede apagar la pantalla? (el servicio está activo y el Android es 9 o más). */
        fun available(): Boolean = instance != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.P

        /** Apaga (bloquea) la pantalla. `false` si el servicio no está activo o el Android es anterior a 9. */
        fun lock(): Boolean {
            val service = instance ?: return false
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return false
            return service.performGlobalAction(GLOBAL_ACTION_LOCK_SCREEN)
        }

        /** Abre el menú de apagado del teléfono (una app no puede apagarlo por su cuenta). `false` si el servicio no está activo. */
        fun powerDialog(): Boolean = instance?.performGlobalAction(GLOBAL_ACTION_POWER_DIALOG) ?: false
    }
}
