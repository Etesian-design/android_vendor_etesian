package com.bompotis.etesian.shield

import android.app.job.JobInfo
import android.app.job.JobScheduler
import android.content.ComponentName
import android.content.Context
import android.util.Log
import java.io.File
import java.net.HttpURLConnection
import java.net.URL

/**
 * Ad and tracker blocking (stage 1 of Etesian Shield). The user's choices live in this app's preferences; what netd
 * reads is written to /data/misc/etesian_dns:
 *  - blocklist: every domain of the chosen lists and the user's own, less the sites they allow, sorted, one a line.
 *    Present only while blocking is on, so it is off by default and off again the moment the file goes.
 *  - exempt: the uids of the apps that are never filtered.
 * netd counts what it blocks per uid in "stats".
 */
object Shield {
    const val TAG = "EtesianShield"
    val DIR = File("/data/misc/etesian_dns")
    private val LIST = File(DIR, "blocklist")
    private val EXEMPT = File(DIR, "exempt")
    private val STATS = File(DIR, "stats")
    private const val JOB = 7301

    /** A list to choose from: a name, where it is, its format, and who made it (and its licence). */
    data class Source(val id: String, val name: String, val url: String, val credit: String, val onByDefault: Boolean)

    val SOURCES = listOf(
        Source("stevenblack", "StevenBlack Unified hosts", "https://raw.githubusercontent.com/StevenBlack/hosts/master/hosts",
            "Steven Black and contributors, MIT licence", true),
        Source("hagezi-multi", "HaGeZi Multi Normal", "https://cdn.jsdelivr.net/gh/hagezi/dns-blocklists@latest/wildcard/multi-onlydomains.txt",
            "Gerd Hagezi, GPL-3.0", false),
        Source("adguard-dns", "AdGuard DNS filter", "https://adguardteam.github.io/AdGuardSDNSFilter/Filters/filter.txt",
            "AdGuard, GPL-3.0", false),
        Source("oisd-small", "OISD small", "https://small.oisd.nl/domainswild2", "Stephan van Ruth, oisd.nl", false),
    )
    /** What blocking uses: the lists above and, if chosen, the harmful sites that links are checked against. */
    val ALL get() = SOURCES + HarmfulSites.SOURCE

    private fun prefs(ctx: Context) = ctx.getSharedPreferences("shield", Context.MODE_PRIVATE)

    // ── The user's choices ──
    fun isOn(ctx: Context) = prefs(ctx).getBoolean("on", false)
    fun sourceOn(ctx: Context, s: Source) = prefs(ctx).getBoolean("src_" + s.id, s.onByDefault)
    fun setSource(ctx: Context, s: Source, on: Boolean) { prefs(ctx).edit().putBoolean("src_" + s.id, on).apply() }
    fun exemptPackages(ctx: Context): Set<String> = prefs(ctx).getStringSet("exempt", emptySet())!!
    fun setExempt(ctx: Context, pkgs: Set<String>) { prefs(ctx).edit().putStringSet("exempt", pkgs).apply(); writeExempt(ctx) }
    fun allowed(ctx: Context): List<String> = prefs(ctx).getString("allowed", "")!!.lines().filter { it.isNotBlank() }
    fun setAllowed(ctx: Context, l: List<String>) { prefs(ctx).edit().putString("allowed", l.joinToString("\n")).apply() }
    fun blockedOwn(ctx: Context): List<String> = prefs(ctx).getString("blocked_own", "")!!.lines().filter { it.isNotBlank() }
    fun setBlockedOwn(ctx: Context, l: List<String>) { prefs(ctx).edit().putString("blocked_own", l.joinToString("\n")).apply() }
    fun updatedAt(ctx: Context) = prefs(ctx).getLong("updated", 0L)
    fun domainCount(ctx: Context) = prefs(ctx).getInt("count", 0)
    fun lastError(ctx: Context): String? = prefs(ctx).getString("error", null)

    /** Switches blocking on (lists fetched now, then daily) or off (the list file removed at once). Off the main thread. */
    fun setOn(ctx: Context, on: Boolean) {
        prefs(ctx).edit().putBoolean("on", on).apply()
        schedule(ctx)
        if (!on) {
            LIST.delete()
            Log.i(TAG, "blocking off")
            return
        }
        writeExempt(ctx)
        update(ctx)
    }

    /** The daily renewal, while blocking or the link question has a use for the lists. */
    fun schedule(ctx: Context) {
        val jobs = ctx.getSystemService(JobScheduler::class.java)
        if (!isOn(ctx) && !HarmfulSites.askedFor(ctx)) return jobs.cancel(JOB)
        if (jobs.getPendingJob(JOB) == null) jobs.schedule(JobInfo.Builder(JOB, ComponentName(ctx, UpdateJob::class.java))
            .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY).setPeriodic(24 * 3600_000L).setPersisted(true).build())
    }

    /** Fetches the chosen lists (keeping the last copy of any that fails) and writes the blocklist. Network: off the main thread. */
    @Synchronized fun update(ctx: Context) {
        val cache = File(ctx.filesDir, "lists").apply { mkdirs() }
        val links = HarmfulSites.askedFor(ctx)
        val wanted = ALL.filter { isOn(ctx) && sourceOn(ctx, it) || it == HarmfulSites.SOURCE && links }
        if (HarmfulSites.SOURCE !in wanted) File(cache, HarmfulSites.SOURCE.id).delete()
        val errors = mutableListOf<String>()
        for (s in wanted) {
            if (s == HarmfulSites.SOURCE && HarmfulSites.canWait(ctx)) continue
            runCatching { download(s.url, File(cache, s.id)) }.onFailure { errors += s.name; Log.w(TAG, "${s.name}: $it") }
        }
        prefs(ctx).edit().putString("error", if (errors.isEmpty()) null else "Couldn't fetch " + errors.joinToString()).apply()
        build(ctx)
    }

    /** Writes the blocklist from the cached lists and the user's own sites, if blocking is on. */
    fun build(ctx: Context) {
        if (!isOn(ctx)) { LIST.delete(); return }
        val cache = File(ctx.filesDir, "lists")
        val out = HashSet<String>(400_000)
        for (s in ALL.filter { sourceOn(ctx, it) }) {
            val f = File(cache, s.id)
            if (f.exists()) f.useLines { lines -> lines.forEach { parseLine(it)?.let(out::add) } }
        }
        blockedOwn(ctx).mapNotNull { parseLine(it) }.forEach(out::add)
        val allow = allowed(ctx).mapNotNull { parseLine(it) }.toSet()
        val list = out.filter { d -> allow.none { a -> d == a || d.endsWith(".$a") } }.sorted()
        writeAtomically(LIST, list.joinToString("\n", postfix = "\n"))
        prefs(ctx).edit().putInt("count", list.size).putLong("updated", System.currentTimeMillis()).apply()
        Log.i(TAG, "blocklist written: ${list.size} domains")
    }

    /**
     * A domain from a line of a hosts file ("0.0.0.0 ads.example.com"), a domain list ("ads.example.com",
     * "*.example.com") or an adblock-style DNS list ("||ads.example.com^"); null for comments, allow rules (@@),
     * cosmetic rules and anything that isn't a plain domain name.
     */
    fun parseLine(raw: String): String? {
        var l = raw.substringBefore('#').trim()
        if (l.isEmpty() || l.startsWith("!") || l.startsWith("@@") || l.startsWith("[")) return null
        if (l.startsWith("||")) {
            if (!l.endsWith("^")) return null
            l = l.removePrefix("||").removeSuffix("^")
        } else {
            val parts = l.split(Regex("\\s+"))
            l = if (parts.size >= 2 && (parts[0] == "0.0.0.0" || parts[0] == "127.0.0.1" || parts[0] == "::" || parts[0] == "::1")) parts[1]
                else if (parts.size == 1) parts[0] else return null
        }
        l = l.removePrefix("*.").removePrefix(".").trimEnd('.').lowercase()
        if (l in setOf("localhost", "localhost.localdomain", "local", "broadcasthost", "0.0.0.0", "ip6-localhost", "ip6-loopback")) return null
        if (!Regex("^[a-z0-9_]([a-z0-9_-]{0,62})(\\.[a-z0-9_]([a-z0-9_-]{0,62}))+$").matches(l)) return null
        return l
    }

    /** "uid" a line, for the apps never filtered. */
    fun writeExempt(ctx: Context) {
        val pm = ctx.packageManager
        val uids = exemptPackages(ctx).mapNotNull { runCatching { pm.getApplicationInfo(it, 0).uid % 100000 }.getOrNull() }.distinct()
        runCatching { writeAtomically(EXEMPT, uids.joinToString("\n", postfix = "\n")) }.onFailure { Log.w(TAG, "exempt: $it") }
    }

    /** What netd blocked since it started, per app uid. */
    fun stats(): Map<Int, Long> = runCatching {
        STATS.readLines().mapNotNull { l -> l.split(' ').takeIf { it.size == 2 }?.let { (u, n) -> u.toIntOrNull()?.let { it to (n.toLongOrNull() ?: 0L) } } }
            .groupBy({ it.first % 100000 }, { it.second }).mapValues { it.value.sum() }
    }.getOrDefault(emptyMap())

    private fun writeAtomically(f: File, text: String) {
        val tmp = File(f.parentFile, f.name + ".new")
        tmp.writeText(text)
        if (!tmp.renameTo(f)) { tmp.delete(); throw java.io.IOException("can't write $f") }
    }

    private fun download(url: String, to: File) {
        val c = (URL(url).openConnection() as HttpURLConnection).apply { connectTimeout = 15000; readTimeout = 30000 }
        try {
            if (c.responseCode != 200) throw java.io.IOException("HTTP ${c.responseCode}")
            val tmp = File(to.parentFile, to.name + ".new")
            c.inputStream.use { i -> tmp.outputStream().use { o -> i.copyTo(o) } }
            if (tmp.length() < 100) { tmp.delete(); throw java.io.IOException("empty list") }
            tmp.renameTo(to)
        } finally { c.disconnect() }
    }
}
