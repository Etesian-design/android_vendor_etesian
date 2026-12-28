package com.bompotis.etesian.shield

import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.net.ConnectivityManager
import android.net.Uri
import android.os.Bundle
import android.util.Log
import com.bompotis.etesian.shield.ip.SiteLookup
import java.io.File

/**
 * The phone's one list of harmful sites (phishing, malware, scams). Blocking uses it when the user chose it under
 * Lists; and Etesian's apps ask here before they open a link, so none of them keeps a list of its own. It is kept
 * while either of the two wants it, and is on the phone only: no site that is asked about leaves it.
 */
object HarmfulSites {
    val SOURCE = Shield.Source("hagezi-tif", "Harmful sites",
        "https://cdn.jsdelivr.net/gh/hagezi/dns-blocklists@latest/wildcard/tif.medium-onlydomains.txt",
        "Phishing, malware and scams. HaGeZi, GPL-3.0", false)
    private const val OLD = 14 * 24 * 3600_000L

    private fun prefs(ctx: Context) = ctx.getSharedPreferences("shield", Context.MODE_PRIVATE)
    private fun file(ctx: Context) = File(File(ctx.filesDir, "lists"), SOURCE.id)

    /** An app asks about links: the list is wanted also while nothing is blocked. */
    fun askedFor(ctx: Context) = prefs(ctx).getBoolean("links", false)

    fun keep(ctx: Context, on: Boolean) {
        if (askedFor(ctx) == on) return
        prefs(ctx).edit().putBoolean("links", on).apply()
        Log.i(Shield.TAG, "harmful sites for links: $on")
        Shield.schedule(ctx)
        Thread { Shield.update(ctx) }.start()
    }

    /** On mobile data once a week is enough: it is the largest of the lists. */
    fun canWait(ctx: Context): Boolean {
        val f = file(ctx)
        return f.exists() && System.currentTimeMillis() - f.lastModified() in 0..(OLD / 2) &&
            ctx.getSystemService(ConnectivityManager::class.java)?.isActiveNetworkMetered != false
    }

    /** null: there is no list yet, or one so old that it says nothing any more. A site that the user allows is not harmful to them. */
    fun has(ctx: Context, site: String): Boolean? {
        val f = file(ctx)
        if (!f.exists() || System.currentTimeMillis() - f.lastModified() > OLD) return null
        val names = SiteLookup.names(site)
        if (Shield.allowed(ctx).mapNotNull { Shield.parseLine(it) }.any { it in names }) return false
        return f.reader().use { SiteLookup.has(it, names) }
    }
}

/**
 * content://com.bompotis.etesian.shield.sites, for Etesian's apps only (the CHECK_SITES permission):
 *  - call "check", the site: known (there is a list), harmful, list (its name)
 *  - call "keep", extra on: whether the app wants the list kept and renewed
 */
class HarmfulSitesProvider : ContentProvider() {
    override fun onCreate() = true

    // Android holds callers to the permissions for query and the like, but not for call.
    override fun call(method: String, arg: String?, extras: Bundle?): Bundle? {
        val ctx = context!!
        ctx.enforceCallingPermission(PERMISSION, null)
        val me = android.os.Binder.clearCallingIdentity()
        try {
            return when (method) {
                "check" -> HarmfulSites.has(ctx, arg.orEmpty()).let {
                    Bundle().apply { putBoolean("known", it != null); putBoolean("harmful", it == true); putString("list", "HaGeZi Threat Intelligence Feeds") }
                }
                "keep" -> { HarmfulSites.keep(ctx.applicationContext, extras?.getBoolean("on") == true); Bundle.EMPTY }
                else -> null
            }
        } finally { android.os.Binder.restoreCallingIdentity(me) }
    }

    override fun query(uri: Uri, p: Array<out String>?, s: String?, a: Array<out String>?, o: String?): Cursor? = null
    override fun getType(uri: Uri): String? = null
    override fun insert(uri: Uri, values: ContentValues?) = null
    override fun delete(uri: Uri, s: String?, a: Array<out String>?) = 0
    override fun update(uri: Uri, v: ContentValues?, s: String?, a: Array<out String>?) = 0

    companion object { const val PERMISSION = "com.bompotis.etesian.shield.permission.CHECK_SITES" }
}
