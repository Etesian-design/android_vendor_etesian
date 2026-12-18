package com.bompotis.etesian.shield

import android.content.ContentProvider
import android.content.ContentValues
import android.database.Cursor
import android.database.MatrixCursor
import android.net.Uri

/**
 * Shield's choices as they are now, one row of 0/1 (content://com.bompotis.etesian.shield.state/choices), for the
 * first-boot wizard's summary, which shows what is really set after the user changed something in Shield's own pages.
 * Etesian-signed readers only (the CONTROL permission). Read-only.
 */
class StateProvider : ContentProvider() {
    override fun onCreate() = true

    override fun query(uri: Uri, projection: Array<out String>?, selection: String?, args: Array<out String>?, sort: String?): Cursor {
        val ctx = context!!
        val ip = IpProtection.choices(ctx)
        fun b(v: Boolean) = if (v) 1 else 0
        return MatrixCursor(COLUMNS).apply {
            addRow(arrayOf(b(Shield.isOn(ctx)), b(Firewall.monitoring(ctx)), b(Firewall.askNewApps(ctx)),
                b(ip.on && ip.lists), b(ip.on && ip.incoming)))
        }
    }

    override fun getType(uri: Uri) = "vnd.android.cursor.item/vnd.etesian.shield-state"
    override fun insert(uri: Uri, values: ContentValues?) = null
    override fun delete(uri: Uri, s: String?, a: Array<out String>?) = 0
    override fun update(uri: Uri, v: ContentValues?, s: String?, a: Array<out String>?) = 0

    companion object {
        /** The same names as the ControlReceiver's extras. */
        val COLUMNS = arrayOf("on", "monitor", "ask_new", "ip_lists", "incoming")
    }
}
