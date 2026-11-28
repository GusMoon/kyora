package com.kyora.kyora_chat

import android.app.Application

// La aplicación: al arrancar el proceso (también cuando lo despierta un servicio o un aviso) empieza a escuchar la batería para sus avisos
// (KyraBattery). Solo en KyraAdmin: KyraFamily no tiene voz ni avisos de batería.
class KyraApp : Application() {
    override fun onCreate() {
        super.onCreate()
        if (!packageName.endsWith(".family")) KyraBattery.register(this)
    }
}
