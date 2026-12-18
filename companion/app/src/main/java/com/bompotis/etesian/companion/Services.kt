package com.bompotis.etesian.companion

import android.accounts.AbstractAccountAuthenticator
import android.accounts.Account as AndroidAccount
import android.accounts.AccountAuthenticatorResponse
import android.accounts.AccountManager
import android.app.Application
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.ComponentName
import android.content.Intent
import android.content.IntentFilter
import android.content.ServiceConnection
import android.content.pm.ApplicationInfo
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.Messenger
import android.util.Log
import com.bompotis.etesian.companion.client.Companion

/** The process lives as long as the phone (persistent): the link starts with it. */
class CompanionApp : Application() {
    override fun onCreate() {
        super.onCreate()
        Link.start(this)
        Clients.bind(this)
        // an app that serves Cloud Companion installed or updated (a binding survives updates; a new app needs one)
        registerReceiver(object : BroadcastReceiver() {
            override fun onReceive(c: Context, i: Intent) = Clients.bind(c)
        }, IntentFilter(Intent.ACTION_PACKAGE_ADDED).apply { addAction(Intent.ACTION_PACKAGE_REPLACED); addDataScheme("package") },
            RECEIVER_NOT_EXPORTED)
        ShieldPing.start(this)
    }
}

/**
 * Tells Etesian Shield when the phone's network changes (Wi-Fi to Wi-Fi, Wi-Fi to mobile): its IP protection can be
 * lighter on home Wi-Fi. This process always runs; Shield doesn't and can't be woken by network broadcasts. Only on a
 * change of network or of its kind, not on every capability update: no extra wakeups.
 */
object ShieldPing {
    private var last: String? = null

    fun start(ctx: Context) {
        val app = ctx.applicationContext
        val cm = app.getSystemService(ConnectivityManager::class.java)
        cm.registerDefaultNetworkCallback(object : ConnectivityManager.NetworkCallback() {
            override fun onCapabilitiesChanged(n: Network, caps: NetworkCapabilities) =
                send(app, "$n " + (if (caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)) "wifi" else "other"))
            override fun onLost(n: Network) = send(app, "none")
        }, Handler(Looper.getMainLooper()))
    }

    private fun send(ctx: Context, key: String) {
        if (key == last) return
        last = key
        ctx.sendBroadcast(Intent("com.bompotis.etesian.shield.NETWORK_CHANGED").setPackage("com.bompotis.etesian.shield"))
    }
}

/** Binds every built-in app that serves Cloud Companion (Companion.CLIENT_ACTION), so it runs while the phone is paired. */
object Clients {
    private val bound = HashMap<String, ServiceConnection>()

    fun bind(ctx: Context) {
        val app = ctx.applicationContext
        if (!Account.paired(app)) return unbind(app)
        val found = app.packageManager.queryIntentServices(Intent(Companion.CLIENT_ACTION), 0)
        for (ri in found) {
            val si = ri.serviceInfo ?: continue
            if (si.applicationInfo.flags and ApplicationInfo.FLAG_SYSTEM == 0 || si.permission != Companion.PERMISSION) continue
            val key = "${si.packageName}/${si.name}"
            if (key in bound) continue
            val c = object : ServiceConnection {
                override fun onServiceConnected(n: ComponentName, b: IBinder) {}
                override fun onServiceDisconnected(n: ComponentName) {} // rebinds by itself when the app comes back
            }
            val ok = runCatching { app.bindService(Intent(Companion.CLIENT_ACTION).setClassName(si.packageName, si.name), c, Context.BIND_AUTO_CREATE) }
                .onFailure { Log.w("EtesianCompanion", "cannot bind $key", it) }.getOrDefault(false)
            if (ok) bound[key] = c
        }
    }

    fun unbind(ctx: Context) {
        bound.values.forEach { runCatching { ctx.applicationContext.unbindService(it) } }
        bound.clear()
    }
}

/** What other Etesian apps bind to (Companion client library): a Messenger into [Link]. */
class BridgeService : Service() {
    private val messenger = Messenger(Handler(Looper.getMainLooper()) { m -> Link.bridge(m); true })
    override fun onBind(intent: Intent): IBinder = messenger.binder
}

/** The music notification's buttons (Player); not exported. */
class MediaButtons : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) = Player.button(ctx, intent.getStringExtra("op") ?: "")
}

class Receiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) {
        when (intent.action) {
            Builtins.ACTION_STOP_RING -> Builtins.stopRing(ctx)
            else -> { Link.start(ctx); Clients.bind(ctx) } // boot, package replaced
        }
    }
}

/**
 * The Cloud Companion account in Settings → Accounts, as the N9's Accounts: one account per phone. Adding it opens the
 * pairing page; its settings are the account page ([AccountActivity]).
 */
class Authenticator(private val ctx: Context) : AbstractAccountAuthenticator(ctx) {
    override fun addAccount(r: AccountAuthenticatorResponse?, type: String?, token: String?, features: Array<out String>?, options: Bundle?) =
        Bundle().apply { putParcelable(AccountManager.KEY_INTENT, Intent(ctx, AccountActivity::class.java).putExtra(AccountManager.KEY_ACCOUNT_AUTHENTICATOR_RESPONSE, r)) }
    override fun editProperties(r: AccountAuthenticatorResponse?, type: String?) = null
    override fun confirmCredentials(r: AccountAuthenticatorResponse?, a: AndroidAccount?, o: Bundle?) = null
    override fun getAuthToken(r: AccountAuthenticatorResponse?, a: AndroidAccount?, t: String?, o: Bundle?) = null
    override fun getAuthTokenLabel(t: String?) = null
    override fun updateCredentials(r: AccountAuthenticatorResponse?, a: AndroidAccount?, t: String?, o: Bundle?) = null
    override fun hasFeatures(r: AccountAuthenticatorResponse?, a: AndroidAccount?, f: Array<out String>?) =
        Bundle().apply { putBoolean(AccountManager.KEY_BOOLEAN_RESULT, false) }
    override fun getAccountRemovalAllowed(r: AccountAuthenticatorResponse?, a: AndroidAccount?): Bundle {
        // Removing it in Settings → Accounts signs the phone out (the server keeps it listed until revoked there).
        Account.forget(ctx); Link.restart(); Clients.unbind(ctx)
        return Bundle().apply { putBoolean(AccountManager.KEY_BOOLEAN_RESULT, true) }
    }

    companion object {
        const val TYPE = "com.bompotis.etesian.companion"

        fun add(ctx: Context, name: String) {
            val am = AccountManager.get(ctx)
            am.getAccountsByType(TYPE).forEach { am.removeAccountExplicitly(it) }
            am.addAccountExplicitly(AndroidAccount(name, TYPE), null, null)
        }

        fun remove(ctx: Context) {
            val am = AccountManager.get(ctx)
            am.getAccountsByType(TYPE).forEach { am.removeAccountExplicitly(it) }
        }
    }
}

class AuthenticatorService : Service() {
    private val auth by lazy { Authenticator(this) }
    override fun onBind(intent: Intent): IBinder? = auth.iBinder
}
