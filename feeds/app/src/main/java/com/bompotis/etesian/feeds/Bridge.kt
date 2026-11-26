package com.bompotis.etesian.feeds

import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Binder
import android.os.IBinder
import com.bompotis.etesian.companion.client.Companion
import org.json.JSONObject
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * This phone's Cloud Companion account (the Companion app) for Feeds: while "Feeds" is switched on in its settings, it is
 * Feeds' sync account (Sync.PHONE) with nothing to type: the feeds, the posts, and what is read or starred are those of
 * Cloud Companion, both ways, and feeds are added and removed there. Switched off, Feeds goes back to reading its feeds
 * itself. The requests are signed by Companion (Companion.rest), which lets through only Feeds' own paths.
 */
object Bridge {
    private var c: Companion? = null

    fun get(ctx: Context): Companion = c ?: Companion(ctx.applicationContext).also { cc ->
        c = cc
        // changed on another device: refresh (in the background; the bridge answers on the main thread, so never block it)
        cc.subscribe("feeds") { _, _, _ -> Feeds.refresh(ctx.applicationContext, force = true) }
        cc.onState = { follow(ctx.applicationContext, cc) }
        cc.bind()
    }

    /** The switch decides: on, this account syncs Feeds (unless another account was chosen); off, it stops. */
    private fun follow(ctx: Context, cc: Companion) {
        val on = cc.device != null && "feeds" in cc.allowed
        val mine = Sync.account(ctx)?.service == Sync.PHONE
        // as signing in and out of an account: the phone's own feeds are kept aside, and come back
        if (on && Sync.account(ctx) == null) { Sync.usePhone(ctx); Feeds.switchPlace(ctx, toAccount = true); Feeds.refresh(ctx, force = true) }
        else if (!on && mine) { Sync.signOut(ctx); Feeds.switchPlace(ctx, toAccount = false); Feeds.refresh(ctx, force = true) }
    }

    class Failed(val status: Int, msg: String) : Exception(msg)

    /** Blocking (never on the main thread): a call to Cloud Companion's Feeds API; its JSON, or Failed with its message. */
    fun call(ctx: Context, method: String, path: String, body: JSONObject? = null): JSONObject {
        val latch = CountDownLatch(1)
        var res: Triple<Int, String?, String?>? = null
        get(ctx).rest(method, path, body?.toString()) { s, b, e -> res = Triple(s, b, e); latch.countDown() }
        if (!latch.await(45, TimeUnit.SECONDS)) throw Failed(0, "Cloud Companion did not answer")
        val (status, text, err) = res!!
        if (err != null) throw Failed(0, err)
        val j = runCatching { JSONObject(text ?: "{}") }.getOrDefault(JSONObject())
        if (status >= 300) throw Failed(status, j.optString("error").ifEmpty { "Cloud Companion answered $status" })
        return j
    }
}

/** Bound by Companion while the phone is paired: Feeds then follows the Feeds switch (Bridge). */
class CompanionService : Service() {
    override fun onCreate() { super.onCreate(); Bridge.get(this) }
    override fun onBind(intent: Intent): IBinder = Binder()
}
