package com.bompotis.etesian.shield

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.usage.NetworkStats
import android.app.usage.NetworkStatsManager
import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.NetworkPolicyManager
import android.net.NetworkPolicyManager.POLICY_REJECT_CELLULAR
import android.net.NetworkPolicyManager.POLICY_REJECT_WIFI
import android.util.Log
import java.io.File

/**
 * Stage 2 of Etesian Shield, after GlassWire: a per-app firewall (Wi-Fi and mobile data each allowed or blocked, through
 * Android's own network policy, so it works alongside a VPN and survives reboots), what each app used, the sites each
 * looked up (netd's "lookups", written while monitoring is on), and new apps starting blocked until allowed.
 * Everything is off until the user turns it on.
 */
object Firewall {
    private const val CHANNEL = "new_apps"
    private val MONITOR = File(Shield.DIR, "monitor")
    private val LOOKUPS = File(Shield.DIR, "lookups")

    private fun prefs(ctx: Context) = ctx.getSharedPreferences("shield", Context.MODE_PRIVATE)
    private fun policy(ctx: Context) = ctx.getSystemService(NetworkPolicyManager::class.java)

    // ── monitoring ──
    fun monitoring(ctx: Context) = prefs(ctx).getBoolean("monitor", false)
    fun setMonitoring(ctx: Context, on: Boolean) {
        prefs(ctx).edit().putBoolean("monitor", on).apply()
        runCatching { if (on) MONITOR.writeText("1\n") else { MONITOR.delete(); LOOKUPS.delete() } }.onFailure { Log.w(Shield.TAG, "monitor: $it") }
    }

    /** New apps start blocked on both networks, and a notification offers to allow them. */
    fun askNewApps(ctx: Context) = prefs(ctx).getBoolean("ask_new", false)
    fun setAskNewApps(ctx: Context, on: Boolean) { prefs(ctx).edit().putBoolean("ask_new", on).apply() }

    // ── rules ──
    fun wifiBlocked(ctx: Context, uid: Int) = policy(ctx).getUidPolicy(uid) and POLICY_REJECT_WIFI != 0
    fun mobileBlocked(ctx: Context, uid: Int) = policy(ctx).getUidPolicy(uid) and POLICY_REJECT_CELLULAR != 0
    fun setBlocked(ctx: Context, uid: Int, wifi: Boolean, mobile: Boolean) {
        val p = policy(ctx)
        val keep = p.getUidPolicy(uid) and (POLICY_REJECT_WIFI or POLICY_REJECT_CELLULAR).inv()
        p.setUidPolicy(uid, keep or (if (wifi) POLICY_REJECT_WIFI else 0) or (if (mobile) POLICY_REJECT_CELLULAR else 0))
        Log.i(Shield.TAG, "uid $uid wifi=${!wifi} mobile=${!mobile}")
    }

    fun onNewApp(ctx: Context, pkg: String) {
        if (!askNewApps(ctx)) return
        val ai = runCatching { ctx.packageManager.getApplicationInfo(pkg, 0) }.getOrNull() ?: return
        if (ctx.packageManager.checkPermission(android.Manifest.permission.INTERNET, pkg) != android.content.pm.PackageManager.PERMISSION_GRANTED) return
        setBlocked(ctx, ai.uid, wifi = true, mobile = true)
        val nm = ctx.getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(NotificationChannel(CHANNEL, "New apps", NotificationManager.IMPORTANCE_DEFAULT))
        val label = ctx.packageManager.getApplicationLabel(ai)
        val allow = PendingIntent.getBroadcast(ctx, ai.uid, Intent(ctx, AllowReceiver::class.java)
            .setAction(NewAppReceiver.ALLOW).putExtra("uid", ai.uid), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val open = PendingIntent.getActivity(ctx, ai.uid, Intent(ctx, ShieldActivity::class.java).putExtra("page", "firewall"),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        nm.notify(ai.uid, Notification.Builder(ctx, CHANNEL).setSmallIcon(android.R.drawable.ic_lock_lock)
            .setContentTitle("$label is blocked").setContentText("New apps can't reach the internet until you allow them")
            .setContentIntent(open).setAutoCancel(true)
            .addAction(Notification.Action.Builder(null, "Allow", allow).build()).build())
    }

    // ── what apps did ──
    data class Use(val uid: Int, val wifi: Long, val mobile: Long) { val total get() = wifi + mobile }

    /** Bytes each app sent and received since [from], Wi-Fi and mobile, biggest first. */
    fun usage(ctx: Context, from: Long, to: Long = System.currentTimeMillis()): List<Use> {
        val nsm = ctx.getSystemService(NetworkStatsManager::class.java)
        val wifi = HashMap<Int, Long>(); val mobile = HashMap<Int, Long>()
        for ((type, into) in listOf(ConnectivityManager.TYPE_WIFI to wifi, ConnectivityManager.TYPE_MOBILE to mobile)) {
            runCatching {
                nsm.querySummary(type, null, from, to).use { s ->
                    val b = NetworkStats.Bucket()
                    while (s.hasNextBucket()) { s.getNextBucket(b); into.merge(b.uid % 100000, b.rxBytes + b.txBytes, Long::plus) }
                }
            }.onFailure { Log.w(Shield.TAG, "usage: $it") }
        }
        return (wifi.keys + mobile.keys).map { Use(it, wifi[it] ?: 0, mobile[it] ?: 0) }.filter { it.total > 0 }.sortedByDescending { it.total }
    }

    /** All apps' bytes per two hours (how Android keeps them) over the last day, oldest first, for the graph. */
    fun hourly(ctx: Context, bars: Int = 12): LongArray {
        val out = LongArray(bars)
        val now = System.currentTimeMillis(); val start = now - bars * 7200_000L
        val nsm = ctx.getSystemService(NetworkStatsManager::class.java)
        for (type in listOf(ConnectivityManager.TYPE_WIFI, ConnectivityManager.TYPE_MOBILE)) runCatching {
            nsm.queryDetails(type, null, start, now).use { s ->
                val b = NetworkStats.Bucket()
                while (s.hasNextBucket()) {
                    s.getNextBucket(b)
                    val i = ((b.startTimeStamp - start) / 7200_000L).toInt().coerceIn(0, bars - 1)
                    out[i] += b.rxBytes + b.txBytes
                }
            }
        }
        return out
    }

    data class Lookup(val name: String, val count: Long, val last: Long, val blocked: Boolean)

    /** The names [uid] looked up while monitoring was on, latest first. */
    fun lookups(uid: Int): List<Lookup> = runCatching {
        LOOKUPS.readLines().mapNotNull { l ->
            val f = l.split(' ')
            if (f.size != 5 || f[0].toIntOrNull()?.rem(100000) != uid) null
            else Lookup(f[1], f[2].toLongOrNull() ?: 0, (f[3].toLongOrNull() ?: 0) * 1000, f[4] == "1")
        }.sortedByDescending { it.last }
    }.getOrDefault(emptyList())

    fun size(b: Long): String = when {
        b >= 1L shl 30 -> "%.1f GB".format(b / 1073741824.0)
        b >= 1L shl 20 -> "%.1f MB".format(b / 1048576.0)
        b >= 1L shl 10 -> "%d kB".format(b / 1024)
        else -> "$b B"
    }
}
