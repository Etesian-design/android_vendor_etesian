package com.bompotis.etesian.shield

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * The network the phone uses changed (sent by Etesian Companion, which is always running and already follows it; Shield
 * isn't, and Android no longer wakes apps for network broadcasts), or the phone started: IP protection's ipconf is
 * written for where the phone is now, as home Wi-Fi can be lighter.
 */
class NetworkReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) {
        val app = ctx.applicationContext
        if (!IpProtection.choices(app).on) return
        val done = goAsync()
        Thread {
            try {
                // After an update the files may be from the old version: built again once, from what is on the phone.
                if (intent.action == Intent.ACTION_BOOT_COMPLETED || intent.action == Intent.ACTION_MY_PACKAGE_REPLACED) IpProtection.build(app)
                else IpProtection.writeConf(app)
            } finally { done.finish() }
        }.start()
    }

    companion object {
        const val ACTION = "com.bompotis.etesian.shield.NETWORK_CHANGED"
    }
}
