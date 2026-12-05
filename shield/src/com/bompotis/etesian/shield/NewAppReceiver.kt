package com.bompotis.etesian.shield

import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** A new app was installed: blocked if the user asked for that. */
class NewAppReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) {
        when (intent.action) {
            Intent.ACTION_PACKAGE_ADDED -> if (!intent.getBooleanExtra(Intent.EXTRA_REPLACING, false))
                intent.data?.schemeSpecificPart?.let { Firewall.onNewApp(ctx, it) }
        }
    }
    companion object { const val ALLOW = "com.bompotis.etesian.shield.ALLOW" }
}

/** The notification's "Allow": not exported, so only this app's own notification can unblock an app. */
class AllowReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) {
        val uid = intent.getIntExtra("uid", -1).takeIf { it >= 0 } ?: return
        Firewall.setBlocked(ctx, uid, wifi = false, mobile = false)
        ctx.getSystemService(NotificationManager::class.java).cancel(uid)
    }
}
