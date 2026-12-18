package com.bompotis.etesian.shield

import android.app.job.JobInfo
import android.app.job.JobScheduler
import android.content.ComponentName
import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.wifi.WifiManager
import android.util.Log
import com.bompotis.etesian.shield.ip.GeoDb
import com.bompotis.etesian.shield.ip.IpChoices
import com.bompotis.etesian.shield.ip.IpLog
import com.bompotis.etesian.shield.ip.IpRange
import com.bompotis.etesian.shield.ip.Ranges
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.time.LocalDate
import java.util.zip.GZIPInputStream

/**
 * IP protection, after Skynet on Asus routers (owner 2026-12-18), for a phone that leaves home: addresses known for
 * malware and attacks (auto-updated blocklists), whole countries and networks (DB-IP's free database), the user's own
 * bans, and connections nobody asked for coming in. netd turns what this writes in /data/misc/etesian_dns into
 * iptables rules (system/netd EtesianIpFilter.cpp):
 *  - ipblock / ipallow: the ranges, written when the choices or the lists change;
 *  - ipconf: which parts apply on the network the phone is on now, written again when it changes (Companion tells this
 *    app; home Wi-Fi can be lighter).
 * Off by default, like all of Shield; the first-boot wizard offers it.
 */
object IpProtection {
    private const val TAG = "EtesianShield"
    private const val JOB_LISTS = 7302
    private const val JOB_GEO = 7303
    private const val JOB_NOW = 7304
    private val CONF = File(Shield.DIR, "ipconf")
    private val BLOCK = File(Shield.DIR, "ipblock")
    private val ALLOW = File(Shield.DIR, "ipallow")
    private val LOG = File(Shield.DIR, "iplog")

    data class Source(val id: String, val name: String, val url: String, val credit: String, val onByDefault: Boolean)

    val SOURCES = listOf(
        Source("firehol1", "FireHOL level 1", "https://raw.githubusercontent.com/firehol/blocklist-ipsets/master/firehol_level1.netset",
            "Attacks, malware and botnets (DShield, Feodo, Spamhaus DROP and EDROP): few mistakes. FireHOL, iplists.firehol.org", true),
        Source("firehol2", "FireHOL level 2", "https://raw.githubusercontent.com/firehol/blocklist-ipsets/master/firehol_level2.netset",
            "Addresses seen attacking in the last days: more, some may be shared. FireHOL, iplists.firehol.org", false),
    )

    /** How often the blocklists are fetched again. */
    enum class Every(val label: String, val ms: Long) { DAY("Every day", 24 * 3600_000L), WEEK("Every week", 7 * 24 * 3600_000L), NEVER("Never", 0) }

    const val GEO_CREDIT = "IP Geolocation by DB-IP (db-ip.com), CC BY 4.0"

    private fun prefs(ctx: Context) = ctx.getSharedPreferences("shield_ip", Context.MODE_PRIVATE)
    private fun lines(ctx: Context, key: String) = prefs(ctx).getString(key, "")!!.lines().filter { it.isNotBlank() }
    private fun setLines(ctx: Context, key: String, l: Collection<String>) = prefs(ctx).edit().putString(key, l.joinToString("\n")).apply()

    // ── The user's choices ──
    fun choices(ctx: Context) = prefs(ctx).let { p ->
        IpChoices(p.getBoolean("on", false), p.getBoolean("lists", true), p.getBoolean("incoming", false),
            p.getBoolean("lists_home", true), p.getBoolean("incoming_home", false))
    }
    fun setChoice(ctx: Context, key: String, v: Boolean) { prefs(ctx).edit().putBoolean(key, v).apply() }
    fun sourceOn(ctx: Context, s: Source) = prefs(ctx).getBoolean("src_" + s.id, s.onByDefault)
    fun setSource(ctx: Context, s: Source, on: Boolean) { prefs(ctx).edit().putBoolean("src_" + s.id, on).apply() }
    fun customUrls(ctx: Context) = lines(ctx, "custom")
    fun setCustomUrls(ctx: Context, l: List<String>) = setLines(ctx, "custom", l)
    fun every(ctx: Context) = Every.entries.firstOrNull { it.name == prefs(ctx).getString("every", null) } ?: Every.DAY
    fun setEvery(ctx: Context, e: Every) { prefs(ctx).edit().putString("every", e.name).apply(); schedule(ctx) }
    fun countries(ctx: Context): Set<String> = lines(ctx, "countries").toSortedSet()
    fun setCountries(ctx: Context, s: Set<String>) { setLines(ctx, "countries", s); schedule(ctx) }
    /** Networks by "AS<number> <organisation>". */
    fun networks(ctx: Context): Set<String> = lines(ctx, "networks").toSortedSet()
    fun setNetworks(ctx: Context, s: Set<String>) { setLines(ctx, "networks", s); schedule(ctx) }
    fun ownBlocked(ctx: Context) = lines(ctx, "own_block")
    fun setOwnBlocked(ctx: Context, l: List<String>) = setLines(ctx, "own_block", l)
    fun ownAllowed(ctx: Context) = lines(ctx, "own_allow")
    fun setOwnAllowed(ctx: Context, l: List<String>) = setLines(ctx, "own_allow", l)
    /** Home Wi-Fi networks by name (SSID). */
    fun homes(ctx: Context): Set<String> = lines(ctx, "homes").toSortedSet()
    fun setHomes(ctx: Context, s: Set<String>) { setLines(ctx, "homes", s); writeConf(ctx) }
    fun blockedCount(ctx: Context) = prefs(ctx).getString("blocked_count", "0")!!
    fun updatedAt(ctx: Context) = prefs(ctx).getLong("updated", 0L)
    fun lastError(ctx: Context): String? = prefs(ctx).getString("error", null)

    // ── Switching on and off ──

    /**
     * On: the lists fetched as soon as there is a network (a job: at first boot there may be none yet), then as often as
     * chosen; off: netd's files removed at once.
     */
    fun setOn(ctx: Context, on: Boolean) {
        setChoice(ctx, "on", on)
        if (!on) {
            CONF.delete(); BLOCK.delete(); ALLOW.delete()
            ctx.getSystemService(JobScheduler::class.java).run { cancel(JOB_LISTS); cancel(JOB_GEO); cancel(JOB_NOW) }
            Log.i(TAG, "IP protection off")
            return
        }
        Shield.writeExempt(ctx)
        schedule(ctx)
        build(ctx)  // incoming blocking and the user's own bans apply at once, from what is on the phone
        ctx.getSystemService(JobScheduler::class.java).schedule(JobInfo.Builder(JOB_NOW, ComponentName(ctx, UpdateJob::class.java))
            .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY).build())
    }

    private fun schedule(ctx: Context) {
        val jobs = ctx.getSystemService(JobScheduler::class.java)
        val every = every(ctx)
        if (!choices(ctx).on || every == Every.NEVER) { jobs.cancel(JOB_LISTS) } else {
            if (jobs.getPendingJob(JOB_LISTS)?.intervalMillis != every.ms) jobs.schedule(JobInfo.Builder(JOB_LISTS, ComponentName(ctx, UpdateJob::class.java))
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY).setRequiresBatteryNotLow(true)
                .setPeriodic(every.ms, every.ms / 4).setPersisted(true).build())
        }
        // DB-IP's files change monthly: fetched again once a month, on Wi-Fi, while countries or networks are banned.
        if (!choices(ctx).on || (countries(ctx).isEmpty() && networks(ctx).isEmpty())) { jobs.cancel(JOB_GEO) } else {
            if (jobs.getPendingJob(JOB_GEO) == null) jobs.schedule(JobInfo.Builder(JOB_GEO, ComponentName(ctx, UpdateJob::class.java))
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_UNMETERED).setRequiresBatteryNotLow(true)
                .setPeriodic(30 * 24 * 3600_000L, 7 * 24 * 3600_000L).setPersisted(true).build())
        }
    }

    fun isJob(id: Int) = id == JOB_LISTS || id == JOB_GEO || id == JOB_NOW

    fun runJob(ctx: Context, id: Int) {
        if (id == JOB_GEO) runCatching { fetchGeo(ctx, country = countries(ctx).isNotEmpty(), asn = networks(ctx).isNotEmpty()) }
        update(ctx)
    }

    /** Fetches the chosen blocklists (keeping the last copy of any that fails), then [build]. Network: off the main thread. */
    @Synchronized fun update(ctx: Context) {
        if (!choices(ctx).on) return
        val cache = listsDir(ctx)
        val errors = mutableListOf<String>()
        val wanted = SOURCES.filter { sourceOn(ctx, it) }.map { it.id to it.url } + customUrls(ctx).mapIndexed { i, u -> "custom$i" to u }
        for ((id, url) in wanted) runCatching { download(url, File(cache, id)) }.onFailure { errors += id; Log.w(TAG, "$url: $it") }
        prefs(ctx).edit().putLong("updated", System.currentTimeMillis())
            .putString("error", if (errors.isEmpty()) null else "Couldn't fetch ${errors.size} of ${wanted.size} lists; the last copies are used").apply()
        build(ctx)
    }

    /** Writes netd's ipblock and ipallow from what is on the phone now (no network), then ipconf. */
    @Synchronized fun build(ctx: Context) {
        if (!choices(ctx).on) return
        val listed = ArrayList<IpRange>()
        val cache = listsDir(ctx)
        val ids = SOURCES.filter { sourceOn(ctx, it) }.map { it.id } + customUrls(ctx).indices.map { "custom$it" }
        for (id in ids) File(cache, id).takeIf { it.exists() }?.let { f -> f.bufferedReader().useLines { l -> l.mapNotNullTo(listed) { Ranges.parse(it) } } }
        val cc = countries(ctx)
        if (cc.isNotEmpty()) geo(ctx, country = true)?.let { db -> listed += db.ranges { it in cc } }
        val nets = networks(ctx).map { it.substringBefore(' ') + " " }
        if (nets.isNotEmpty()) geo(ctx, country = false)?.let { db -> listed += db.ranges { n -> nets.any { n.startsWith(it) } } }
        ownBlocked(ctx).mapNotNullTo(listed) { Ranges.parse(it) }
        val allowed = ownAllowed(ctx).mapNotNull { Ranges.parse(it) }
        val blocked = Ranges.blocked(listed, allowed)
        writeAtomically(BLOCK, blocked.joinToString("\n", postfix = "\n"))
        writeAtomically(ALLOW, Ranges.merge(allowed).joinToString("\n", postfix = "\n"))
        prefs(ctx).edit().putString("blocked_count", Ranges.count(blocked).toString()).putBoolean("anything", blocked.isNotEmpty()).apply()
        Log.i(TAG, "IP protection: ${blocked.size} ranges blocked")
        writeConf(ctx)
    }

    // ── Where the phone is ──

    /** The Wi-Fi network's name when the phone's internet goes through Wi-Fi now, else null. */
    fun currentWifi(ctx: Context): String? {
        val cm = ctx.getSystemService(ConnectivityManager::class.java)
        val caps = cm.getNetworkCapabilities(cm.activeNetwork) ?: return null
        if (!caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)) return null
        @Suppress("DEPRECATION")
        val ssid = ctx.getSystemService(WifiManager::class.java).connectionInfo?.ssid ?: return null
        return ssid.removeSurrounding("\"").takeIf { it.isNotEmpty() && it != WifiManager.UNKNOWN_SSID.removeSurrounding("<", ">") && it != "<unknown ssid>" }
    }

    fun atHome(ctx: Context) = currentWifi(ctx)?.let { it in homes(ctx) } ?: false

    /** ipconf for the network the phone is on now. */
    fun writeConf(ctx: Context) {
        val c = choices(ctx)
        if (!c.on) { CONF.delete(); return }
        val conf = c.conf(atHome(ctx), prefs(ctx).getBoolean("anything", false))
        runCatching { if (conf.isEmpty()) CONF.delete() else if (!CONF.exists() || CONF.readText() != conf) writeAtomically(CONF, conf) }
            .onFailure { Log.w(TAG, "ipconf: $it") }
    }

    // ── What was blocked ──

    fun log(): List<IpLog.Entry> = runCatching { IpLog.parse(LOG.readText()) }.getOrDefault(emptyList())

    // ── DB-IP ──

    fun geoFile(ctx: Context, country: Boolean) = File(ctx.filesDir, if (country) "dbip-country.bin" else "dbip-asn.bin")
    fun geo(ctx: Context, country: Boolean): GeoDb? = GeoDb.open(geoFile(ctx, country))
    fun hasGeo(ctx: Context, country: Boolean) = geoFile(ctx, country).exists()

    /** DB-IP's monthly files (this month's, else last month's), turned into [GeoDb] files. Network: off the main thread. */
    fun fetchGeo(ctx: Context, country: Boolean, asn: Boolean) {
        for ((want, kind) in listOf(country to "country", asn to "asn")) {
            if (!want) continue
            val now = LocalDate.now()
            val urls = listOf(now, now.minusMonths(1)).map { "https://download.db-ip.com/free/dbip-$kind-lite-%d-%02d.csv.gz".format(it.year, it.monthValue) }
            var last: Exception? = null
            for (u in urls) {
                try {
                    val gz = File(ctx.cacheDir, "dbip-$kind.csv.gz")
                    download(u, gz)
                    GZIPInputStream(gz.inputStream()).bufferedReader().use { GeoDb.build(it, geoFile(ctx, kind == "country")) }
                    gz.delete()
                    last = null
                    break
                } catch (e: Exception) { last = e }
            }
            last?.let { throw it }
        }
    }

    // ── pieces ──
    private fun listsDir(ctx: Context) = File(ctx.filesDir, "iplists").apply { mkdirs() }

    private fun writeAtomically(f: File, text: String) {
        val tmp = File(f.parentFile, f.name + ".new")
        tmp.writeText(text)
        if (!tmp.renameTo(f)) { tmp.delete(); throw java.io.IOException("can't write $f") }
    }

    private fun download(url: String, to: File) {
        if (!url.startsWith("https://")) throw java.io.IOException("only https")
        val c = (URL(url).openConnection() as HttpURLConnection).apply { connectTimeout = 15000; readTimeout = 60000 }
        try {
            if (c.responseCode != 200) throw java.io.IOException("HTTP ${c.responseCode}")
            val tmp = File(to.parentFile, to.name + ".new")
            c.inputStream.use { i -> tmp.outputStream().use { o -> i.copyTo(o) } }
            if (tmp.length() < 20) { tmp.delete(); throw java.io.IOException("empty") }
            if (!tmp.renameTo(to)) { tmp.delete(); throw java.io.IOException("can't write $to") }
        } finally { c.disconnect() }
    }
}
