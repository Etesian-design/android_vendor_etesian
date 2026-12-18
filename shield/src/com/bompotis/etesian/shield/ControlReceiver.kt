package com.bompotis.etesian.shield

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Choices from outside (the first-boot wizard, Etesian Settings), from Etesian-signed callers only (the CONTROL
 * permission). One extra is one behaviour (owner 2026-12-18): "on" ad and tracker blocking, "monitor" the firewall's
 * watching, "ask_new" new apps start without internet, "ip_lists" the harmful-address lists, "incoming" blocking incoming
 * connections away from home. None turns another on. "ip" is the older both-at-once switch, kept for older callers.
 * Nothing is on until someone chooses it.
 */
class ControlReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) {
        val app = ctx.applicationContext
        val done = goAsync()
        Thread {
            try {
                if (intent.hasExtra("on")) Shield.setOn(app, intent.getBooleanExtra("on", false))
                if (intent.hasExtra("monitor")) Firewall.setMonitoring(app, intent.getBooleanExtra("monitor", false))
                if (intent.hasExtra("ask_new")) Firewall.setAskNewApps(app, intent.getBooleanExtra("ask_new", false))
                if (intent.hasExtra("ip")) intent.getBooleanExtra("ip", false).let {
                    IpProtection.setChoice(app, "lists", it); IpProtection.setChoice(app, "incoming", it)
                }
                if (intent.hasExtra("ip_lists")) IpProtection.setChoice(app, "lists", intent.getBooleanExtra("ip_lists", false))
                if (intent.hasExtra("incoming")) IpProtection.setChoice(app, "incoming", intent.getBooleanExtra("incoming", false))
                // IP protection runs while either of its parts is chosen.
                if (intent.hasExtra("ip") || intent.hasExtra("ip_lists") || intent.hasExtra("incoming"))
                    IpProtection.choices(app).let { IpProtection.setOn(app, it.lists || it.incoming) }
            } finally { done.finish() }
        }.start()
    }
}
