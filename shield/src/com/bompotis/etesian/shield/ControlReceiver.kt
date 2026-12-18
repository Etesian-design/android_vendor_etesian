package com.bompotis.etesian.shield

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * The first-boot wizard's choices ("on": ad blocking, "monitor": the firewall's watching, "ip": IP protection), from Etesian-signed callers only (the CONTROL permission).
 * Nothing is on until someone chooses it.
 */
class ControlReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) {
        val app = ctx.applicationContext
        val done = goAsync()
        Thread {
            try {
                if (intent.hasExtra("on")) Shield.setOn(app, intent.getBooleanExtra("on", false))
                // IP protection: known harmful addresses (FireHOL level 1) and incoming connections away from home.
                if (intent.hasExtra("ip")) intent.getBooleanExtra("ip", false).let {
                    if (it) IpProtection.setChoice(app, "incoming", true)
                    IpProtection.setOn(app, it)
                }
                // The firewall's monitoring and "new apps start blocked" (one choice in the wizard).
                if (intent.hasExtra("monitor")) intent.getBooleanExtra("monitor", false).let {
                    Firewall.setMonitoring(app, it); Firewall.setAskNewApps(app, it)
                }
            } finally { done.finish() }
        }.start()
    }
}
