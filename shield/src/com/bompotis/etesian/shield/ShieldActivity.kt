package com.bompotis.etesian.shield

import android.app.Activity
import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.text.format.DateUtils
import android.view.Gravity
import android.view.View
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.Switch
import android.widget.TextView

/**
 * Ad blocking, in the Etesian settings look (the launcher's settings pages: a light 35sp title over a hairline, blue
 * section headers, 22sp bold rows with a 16sp summary). One page: the switch and what it has done, the lists, the
 * apps never filtered, and the user's own allowed and blocked sites. "page" = "apps" | "allowed" | "blocked" opens
 * those lists.
 */
class ShieldActivity : Activity() {
    private lateinit var content: LinearLayout
    private val main = Handler(Looper.getMainLooper())
    private val page get() = intent.getStringExtra("page")
    private val font = Typeface.create("etesian-text", Typeface.NORMAL)
    private val bold = Typeface.create(font, Typeface.BOLD)
    private val light = Typeface.create(font, 300, false)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.setBackgroundDrawable(android.graphics.drawable.ColorDrawable(Color.BLACK))
        content = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(dp(16), 0, dp(16), dp(24)) }
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            addView(title(when (page) { "apps" -> "Apps not filtered"; "allowed" -> "Allowed sites"; "blocked" -> "Blocked sites"
                "firewall" -> "Firewall"; "usage" -> "Network use"; "ip" -> "IP protection"; "ipcountries" -> "Countries"
                "ipnets" -> "Networks"; "ipblock" -> "Blocked addresses"; "ipallow" -> "Allowed addresses"; "iphomes" -> "Home Wi-Fi"
                "iplog" -> "Blocked connections"; "app" -> label(intent.getStringExtra("pkg") ?: ""); else -> "Ad blocking and firewall" }))
            addView(ScrollView(this@ShieldActivity).apply { addView(content) }, LinearLayout.LayoutParams(-1, 0, 1f))
        }
        root.setOnApplyWindowInsetsListener { v, insets ->
            val bars = insets.getInsets(android.view.WindowInsets.Type.systemBars() or android.view.WindowInsets.Type.ime())
            v.setPadding(bars.left, bars.top, bars.right, bars.bottom); insets
        }
        setContentView(root)
    }

    override fun onResume() { super.onResume(); build() }

    private fun build() {
        content.removeAllViews()
        when (page) {
            "apps" -> apps()
            "allowed" -> sites(allowed = true)
            "blocked" -> sites(allowed = false)
            "firewall" -> firewall()
            "usage" -> usage()
            "app" -> app(intent.getStringExtra("pkg") ?: "")
            "ip" -> ip()
            "ipcountries" -> ipCountries()
            "ipnets" -> ipNets()
            "ipblock" -> ipAddresses(allowed = false)
            "ipallow" -> ipAddresses(allowed = true)
            "iphomes" -> ipHomes()
            "iplog" -> ipLog()
            else -> home()
        }
    }

    private fun home() {
        val on = Shield.isOn(this)
        row("Block ads and trackers", "For every app, in the phone's own DNS; works alongside a VPN. Off unless you turn it on",
            switch(on, "Block ads and trackers") { v -> background { Shield.setOn(this, v) } })
        if (on) {
            val n = Shield.domainCount(this); val at = Shield.updatedAt(this)
            note(if (at == 0L) "Fetching the lists…" else "$n sites blocked, lists updated " +
                DateUtils.getRelativeTimeSpanString(at, System.currentTimeMillis(), DateUtils.MINUTE_IN_MILLIS))
            Shield.lastError(this)?.let { note(it) }
            val stats = Shield.stats()
            if (stats.isNotEmpty()) {
                header("Blocked since the phone started")
                val pm = packageManager
                stats.entries.sortedByDescending { it.value }.take(5).forEach { (uid, count) ->
                    val name = pm.getPackagesForUid(uid)?.firstOrNull()?.let { label(it) } ?: if (uid == 1000) "Android system" else "uid $uid"
                    row(name, "$count requests", null) {}
                }
            }
        }
        header("Firewall")
        val mon = Firewall.monitoring(this)
        row("Watch what apps connect to", "Data each app uses and the sites it looks up. Kept on the phone only",
            switch(mon, "Watch what apps connect to") { v -> background { Firewall.setMonitoring(this, v) } })
        row("New apps start blocked", "Until you allow them from their notification",
            switch(Firewall.askNewApps(this), "New apps start blocked") { v -> Firewall.setAskNewApps(this, v) })
        row("Firewall", blockedSummary(), null) { open("firewall") }
        row("Network use", "Today's data, per app", null) { open("usage") }
        row("IP protection", if (IpProtection.choices(this).on) "On: ${IpProtection.blockedCount(this)} addresses blocked" else "Off", null) { open("ip") }
        header("Lists")
        Shield.SOURCES.forEach { s ->
            row(s.name, s.credit, switch(Shield.sourceOn(this, s), s.name) { v -> Shield.setSource(this, s, v); background { Shield.update(this) } })
        }
        header("Exceptions")
        row("Apps not filtered", Shield.exemptPackages(this).map { label(it) }.sorted().joinToString().ifEmpty { "None" }, null) { open("apps") }
        row("Allowed sites", Shield.allowed(this).joinToString().ifEmpty { "None" }, null) { open("allowed") }
        row("Blocked sites", Shield.blockedOwn(this).joinToString().ifEmpty { "Only the lists" }, null) { open("blocked") }
        if (on) row("Update the lists now", "They update once a day by themselves", null) { background { Shield.update(this) }; note("Updating…") }
        note("Apps that look up names on their own (some browsers' secure DNS) are not filtered.")
    }

    private fun apps() {
        note("These apps always reach every site.")
        val pm = packageManager
        val chosen = Shield.exemptPackages(this).toMutableSet()
        pm.queryIntentActivities(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER), 0)
            .map { it.activityInfo.packageName }.distinct().sortedBy { label(it).lowercase() }.forEach { pkg ->
                row(label(pkg), null, switch(pkg in chosen, label(pkg)) { v ->
                    if (v) chosen += pkg else chosen -= pkg
                    background { Shield.setExempt(this, chosen) }
                })
            }
    }

    private fun sites(allowed: Boolean) {
        note(if (allowed) "Never blocked, even when a list has them; their subdomains too." else "Blocked as well as the lists' sites; their subdomains too.")
        val l = (if (allowed) Shield.allowed(this) else Shield.blockedOwn(this)).toMutableList()
        val field = EditText(this).apply {
            hint = "example.com"; setSingleLine(); textSize = 18f; typeface = font; setTextColor(Color.WHITE); setHintTextColor(0xFF8C8C8C.toInt())
            setBackgroundColor(0xFF262626.toInt()); setPadding(dp(16), dp(12), dp(16), dp(12)); contentDescription = "Site"
        }
        content.addView(field, LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(8) })
        row("Add", null, null) {
            val d = Shield.parseLine(field.text.toString())
            if (d == null) { field.error = "Not a site name"; return@row }
            if (d !in l) l += d
            save(allowed, l)
        }
        l.forEach { d -> row(d, "Tap to remove", null) { l -= d; save(allowed, l) } }
    }

    /** The apps that can use the internet, each with a Wi-Fi and a mobile switch, as GlassWire's firewall. */
    private fun internetApps() = packageManager.getInstalledApplications(0)
        .filter { packageManager.checkPermission(android.Manifest.permission.INTERNET, it.packageName) == android.content.pm.PackageManager.PERMISSION_GRANTED }
        .filter { packageManager.getLaunchIntentForPackage(it.packageName) != null }
        .distinctBy { it.uid }.sortedBy { label(it.packageName).lowercase() }

    private fun blockedSummary(): String {
        val n = internetApps().count { Firewall.wifiBlocked(this, it.uid) || Firewall.mobileBlocked(this, it.uid) }
        return if (n == 0) "Every app may use Wi-Fi and mobile data" else "$n ${if (n == 1) "app" else "apps"} blocked"
    }

    private fun firewall() {
        note("Switch off Wi-Fi or mobile data for an app. Blocked apps work offline only.")
        internetApps().forEach { ai ->
            val name = label(ai.packageName)
            content.addView(LinearLayout(this).apply {
                gravity = Gravity.CENTER_VERTICAL; minimumHeight = dp(70); contentDescription = name
                setOnClickListener { startActivity(Intent(context, ShieldActivity::class.java).putExtra("page", "app").putExtra("pkg", ai.packageName)) }
                addView(TextView(context).apply { text = name; textSize = 22f; typeface = bold; setTextColor(Color.WHITE) }, LinearLayout.LayoutParams(0, -2, 1f))
                addView(small("Wi-Fi")); addView(switch(!Firewall.wifiBlocked(this@ShieldActivity, ai.uid), "Wi-Fi: $name") { v ->
                    Firewall.setBlocked(this@ShieldActivity, ai.uid, !v, Firewall.mobileBlocked(this@ShieldActivity, ai.uid)) })
                addView(small("Mobile")); addView(switch(!Firewall.mobileBlocked(this@ShieldActivity, ai.uid), "Mobile: $name") { v ->
                    Firewall.setBlocked(this@ShieldActivity, ai.uid, Firewall.wifiBlocked(this@ShieldActivity, ai.uid), !v) })
            })
        }
    }

    private fun usage() {
        val day = System.currentTimeMillis() - 24 * 3600_000L
        val uses = Firewall.usage(this, day)
        note("The last 24 hours: ${Firewall.size(uses.sumOf { it.total })}")
        content.addView(Graph(this, Firewall.hourly(this)), LinearLayout.LayoutParams(-1, dp(140)))
        header("Apps")
        uses.take(30).forEach { u ->
            val pkg = packageManager.getPackagesForUid(u.uid)?.firstOrNull()
            val name = pkg?.let { label(it) } ?: when (u.uid) { 1000 -> "Android system"; 0 -> "Kernel"; else -> "uid ${u.uid}" }
            row(name, "Wi-Fi ${Firewall.size(u.wifi)}, mobile ${Firewall.size(u.mobile)}", null) {
                if (pkg != null) startActivity(Intent(this, ShieldActivity::class.java).putExtra("page", "app").putExtra("pkg", pkg))
            }
        }
    }

    private fun app(pkg: String) {
        val ai = runCatching { packageManager.getApplicationInfo(pkg, 0) }.getOrNull() ?: return
        val use = Firewall.usage(this, System.currentTimeMillis() - 24 * 3600_000L).firstOrNull { it.uid == ai.uid % 100000 }
        note("The last 24 hours: Wi-Fi ${Firewall.size(use?.wifi ?: 0)}, mobile ${Firewall.size(use?.mobile ?: 0)}")
        row("Wi-Fi", null, switch(!Firewall.wifiBlocked(this, ai.uid), "Wi-Fi") { v -> Firewall.setBlocked(this, ai.uid, !v, Firewall.mobileBlocked(this, ai.uid)) })
        row("Mobile data", null, switch(!Firewall.mobileBlocked(this, ai.uid), "Mobile data") { v -> Firewall.setBlocked(this, ai.uid, Firewall.wifiBlocked(this, ai.uid), !v) })
        header("Sites it looked up")
        if (!Firewall.monitoring(this)) { note("Turn on \u201cWatch what apps connect to\u201d to see them."); return }
        val l = Firewall.lookups(ai.uid % 100000)
        if (l.isEmpty()) note("None yet.")
        l.take(100).forEach { x ->
            row(x.name, (if (x.blocked) "Blocked, " else "") + "${x.count}\u00d7, " +
                DateUtils.getRelativeTimeSpanString(x.last, System.currentTimeMillis(), DateUtils.MINUTE_IN_MILLIS), null)
        }
    }

    // ── IP protection ──

    private fun ip() {
        val c = IpProtection.choices(this)
        row("IP protection", "Blocks addresses known for attacks and malware, and those you choose, for every app. Off unless you turn it on",
            switch(c.on, "IP protection") { v -> background { IpProtection.setOn(this, v) } })
        if (!c.on) return
        val at = IpProtection.updatedAt(this)
        note(if (at == 0L) "Fetching the lists…" else "${IpProtection.blockedCount(this)} addresses blocked, lists updated " +
            DateUtils.getRelativeTimeSpanString(at, System.currentTimeMillis(), DateUtils.MINUTE_IN_MILLIS))
        IpProtection.lastError(this)?.let { note(it) }
        row("Blocked connections", "What was stopped, by app, country and address", null) { open("iplog") }
        header("Blocklists")
        IpProtection.SOURCES.forEach { s ->
            row(s.name, s.credit, switch(IpProtection.sourceOn(this, s), s.name) { v -> IpProtection.setSource(this, s, v); background { IpProtection.update(this) } })
        }
        val custom = IpProtection.customUrls(this)
        row("Your own list", custom.firstOrNull() ?: "A web address of a list of addresses (https)", null) { askUrl(custom.firstOrNull() ?: "") }
        val e = IpProtection.every(this)
        row("Update", e.label, null) {
            IpProtection.setEvery(this, IpProtection.Every.entries[(e.ordinal + 1) % IpProtection.Every.entries.size]); build()
        }
        header("Your choices")
        row("Countries", IpProtection.countries(this).joinToString { country(it) }.ifEmpty { "None blocked" }, null) { open("ipcountries") }
        row("Networks", IpProtection.networks(this).joinToString().ifEmpty { "None blocked" }, null) { open("ipnets") }
        row("Blocked addresses", IpProtection.ownBlocked(this).joinToString().ifEmpty { "None" }, null) { open("ipblock") }
        row("Allowed addresses", IpProtection.ownAllowed(this).joinToString().ifEmpty { "None: always win over the lists" }, null) { open("ipallow") }
        header("Incoming")
        row("Block connections nobody asked for", "Other devices can't reach the phone first; replies to its own connections still come in",
            switch(c.incoming, "Block connections nobody asked for") { v -> IpProtection.setChoice(this, "incoming", v); background { IpProtection.writeConf(this) } })
        header("At home")
        row("Home Wi-Fi", IpProtection.homes(this).joinToString().ifEmpty { "None" }, null) { open("iphomes") }
        row("Blocklists at home too", null, switch(c.listsAtHome, "Blocklists at home too") { v -> IpProtection.setChoice(this, "lists_home", v); background { IpProtection.writeConf(this) } })
        row("Block incoming at home too", null, switch(c.incomingAtHome, "Block incoming at home too") { v -> IpProtection.setChoice(this, "incoming_home", v); background { IpProtection.writeConf(this) } })
        if (IpProtection.hasGeo(this, true) || IpProtection.hasGeo(this, false)) note(IpProtection.GEO_CREDIT)
    }

    private fun askUrl(now: String) {
        val f = field("https://…", now)
        android.app.AlertDialog.Builder(this).setTitle("Your own list").setView(f)
            .setPositiveButton("Save") { _, _ ->
                val u = f.text.toString().trim()
                IpProtection.setCustomUrls(this, if (u.startsWith("https://")) listOf(u) else emptyList())
                background { IpProtection.update(this) }
            }.setNegativeButton("Cancel", null).show()
    }

    private fun country(cc: String) = java.util.Locale("", cc).displayCountry.ifEmpty { cc }

    /** Needs DB-IP's database: fetched on first use (a few MB), then monthly on Wi-Fi. */
    private fun needGeo(country: Boolean): Boolean {
        if (IpProtection.hasGeo(this, country)) return false
        note("The ${if (country) "country" else "network"} database isn't on the phone yet.")
        row("Download it", "About ${if (country) 5 else 7} MB from DB-IP, then once a month on Wi-Fi", null) {
            note("Downloading…")
            background { IpProtection.fetchGeo(this, country = country, asn = !country) }
        }
        note(IpProtection.GEO_CREDIT)
        return true
    }

    private fun ipCountries() {
        if (needGeo(true)) return
        note("Connections to and from these countries are blocked. ${IpProtection.GEO_CREDIT}")
        val chosen = IpProtection.countries(this).toMutableSet()
        java.util.Locale.getISOCountries().sortedBy { country(it) }.forEach { cc ->
            row(country(cc), null, switch(cc in chosen, country(cc)) { v ->
                if (v) chosen += cc else chosen -= cc
                IpProtection.setCountries(this, chosen); background { IpProtection.build(this) }
            })
        }
    }

    private fun ipNets() {
        if (needGeo(false)) return
        note("Block a company's or provider's whole network (its ASN). ${IpProtection.GEO_CREDIT}")
        val chosen = IpProtection.networks(this).toMutableSet()
        val f = field("Name or AS number", "")
        content.addView(f, LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(8) })
        val results = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        chosen.forEach { n -> row(n, "Blocked: tap to allow again", null) { chosen -= n; IpProtection.setNetworks(this, chosen); background { IpProtection.build(this) } } }
        content.addView(results)
        f.addTextChangedListener(object : android.text.TextWatcher {
            override fun beforeTextChanged(a: CharSequence?, b: Int, c: Int, d: Int) {}
            override fun onTextChanged(a: CharSequence?, b: Int, c: Int, d: Int) {}
            override fun afterTextChanged(e: android.text.Editable?) {
                val q = e.toString()
                Thread {
                    val found = if (q.length < 2) emptyList() else IpProtection.geo(this@ShieldActivity, false)?.search(q) ?: emptyList()
                    main.post {
                        results.removeAllViews()
                        found.filter { it !in chosen }.forEach { n ->
                            results.addView(TextView(this@ShieldActivity).apply {
                                text = n; textSize = 18f; typeface = font; setTextColor(Color.WHITE); setPadding(0, dp(12), 0, dp(12))
                                setOnClickListener { chosen += n; IpProtection.setNetworks(this@ShieldActivity, chosen); background { IpProtection.build(this@ShieldActivity) } }
                            })
                        }
                    }
                }.start()
            }
        })
    }

    private fun ipAddresses(allowed: Boolean) {
        note(if (allowed) "Never blocked, whatever a list, country or network says." else "Blocked as well as the lists: an address, a range (1.2.3.0/24) or from-to.")
        val l = (if (allowed) IpProtection.ownAllowed(this) else IpProtection.ownBlocked(this)).toMutableList()
        val f = field("1.2.3.4 or 1.2.3.0/24", "")
        content.addView(f, LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(8) })
        fun save() { if (allowed) IpProtection.setOwnAllowed(this, l) else IpProtection.setOwnBlocked(this, l); background { IpProtection.build(this) } }
        row("Add", null, null) {
            val r = com.bompotis.etesian.shield.ip.Ranges.parse(f.text.toString())
            if (r == null) { f.error = "Not an address or range"; return@row }
            if (r.toString() !in l) l += r.toString()
            save()
        }
        l.forEach { a -> row(a, "Tap to remove", null) { l -= a; save() } }
    }

    private fun ipHomes() {
        note("On these Wi-Fi networks IP protection can be lighter (see \u201cAt home\u201d). Everywhere else, everything applies.")
        val homes = IpProtection.homes(this).toMutableSet()
        IpProtection.currentWifi(this)?.takeIf { it !in homes }?.let { now ->
            row("Add $now", "The Wi-Fi you're on now", null) { homes += now; background { IpProtection.setHomes(this, homes) } }
        }
        homes.forEach { h -> row(h, "Tap to remove", null) { homes -= h; background { IpProtection.setHomes(this, homes) } } }
    }

    private fun ipLog() {
        val all = IpProtection.log()
        if (all.isEmpty()) { note("Nothing blocked yet."); return }
        val cdb = IpProtection.geo(this, true); val adb = IpProtection.geo(this, false)
        val pm = packageManager
        val names = HashMap<Int, String>()
        fun app(uid: Int) = names.getOrPut(uid) { pm.getPackagesForUid(uid)?.firstOrNull()?.let { label(it) } ?: when (uid) { 0 -> "From outside"; 1000 -> "Android system"; else -> "uid $uid" } }
        val where = HashMap<String, String>()
        fun place(a: String) = where.getOrPut(a) { listOfNotNull(cdb?.lookup(a)?.let { country(it) }, adb?.lookup(a)).joinToString(", ") }
        fun describe(e: com.bompotis.etesian.shield.ip.IpLog.Entry) = app(e.uid) + " " + place(e.address)
        header("Most blocked")
        com.bompotis.etesian.shield.ip.IpLog.top(all, { if (it.incoming) null else it.uid }, 3).forEach { (u, n) -> row(app(u), "$n connections", null) }
        com.bompotis.etesian.shield.ip.IpLog.top(all, { cdb?.lookup(it.address) }, 3).forEach { (cc, n) -> row(country(cc), "$n connections", null) }
        com.bompotis.etesian.shield.ip.IpLog.top(all, { it.address }, 3).forEach { (a, n) -> row(a, "$n, ${place(a)}", null) }
        header("Latest")
        val f = field("Search: app, address, country, network", "")
        content.addView(f, LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(8) })
        val list = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        content.addView(list)
        fun show(q: String) {
            list.removeAllViews()
            com.bompotis.etesian.shield.ip.IpLog.search(all, q) { describe(it) }.take(200).forEach { e ->
                list.addView(TextView(this).apply {
                    textSize = 16f; typeface = font; setTextColor(Color.WHITE); setPadding(0, dp(8), 0, dp(8))
                    text = "${if (e.incoming) "In" else app(e.uid)}: ${e.address} ${e.protocolName} ${e.port}\n" +
                        listOf(place(e.address), "${e.count}\u00d7", DateUtils.getRelativeTimeSpanString(e.last, System.currentTimeMillis(), DateUtils.MINUTE_IN_MILLIS))
                            .filter { it.isNotEmpty() }.joinToString(", ")
                })
            }
        }
        show("")
        f.addTextChangedListener(object : android.text.TextWatcher {
            override fun beforeTextChanged(a: CharSequence?, b: Int, c: Int, d: Int) {}
            override fun onTextChanged(a: CharSequence?, b: Int, c: Int, d: Int) {}
            override fun afterTextChanged(e: android.text.Editable?) = show(e.toString())
        })
        if (cdb != null || adb != null) note(IpProtection.GEO_CREDIT)
    }

    private fun field(hintText: String, value: String) = EditText(this).apply {
        hint = hintText; setText(value); setSingleLine(); textSize = 18f; typeface = font; setTextColor(Color.WHITE); setHintTextColor(0xFF8C8C8C.toInt())
        setBackgroundColor(0xFF262626.toInt()); setPadding(dp(16), dp(12), dp(16), dp(12)); contentDescription = hintText
    }

    private fun small(t: String) = TextView(this).apply { text = t; textSize = 14f; typeface = font; setTextColor(0xFF8C8C8C.toInt()); setPadding(dp(8), 0, dp(2), 0) }

    /** Bars of data per two hours, oldest on the left, in the selection blue. */
    private class Graph(ctx: android.content.Context, val v: LongArray) : View(ctx) {
        private val bar = android.graphics.Paint().apply { color = 0xFF2A86D8.toInt() }
        private val base = android.graphics.Paint().apply { color = 0xFF5A5A5A.toInt() }
        init { contentDescription = "Data per two hours" }
        override fun onDraw(c: android.graphics.Canvas) {
            val max = (v.maxOrNull() ?: 0L).coerceAtLeast(1L).toFloat()
            val w = width.toFloat() / v.size; val h = height - 2f
            v.forEachIndexed { i, b -> if (b > 0) c.drawRect(i * w + 1, h - h * b / max, (i + 1) * w - 1, h, bar) }
            c.drawRect(0f, h, width.toFloat(), height.toFloat(), base)
        }
    }

    private fun save(allowed: Boolean, l: List<String>) {
        if (allowed) Shield.setAllowed(this, l) else Shield.setBlockedOwn(this, l)
        background { Shield.build(this) }
        build()
    }

    // ── pieces ──
    private fun open(p: String) = startActivity(Intent(this, ShieldActivity::class.java).putExtra("page", p))
    private fun background(work: () -> Unit) = Thread { runCatching(work); main.post { if (!isDestroyed) build() } }.start()
    private fun label(pkg: String) = runCatching { packageManager.getApplicationLabel(packageManager.getApplicationInfo(pkg, 0)).toString() }.getOrDefault(pkg)
    private fun dp(v: Int) = (v * resources.displayMetrics.density).toInt()

    private fun title(t: String) = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        addView(TextView(context).apply { text = t; setTextColor(Color.WHITE); textSize = 35f; typeface = light; setPadding(dp(16), dp(16), dp(16), dp(10)) })
        addView(View(context).apply { setBackgroundColor(0xFF5A5A5A.toInt()) }, LinearLayout.LayoutParams(-1, maxOf(1, dp(1))).apply { marginStart = dp(16); marginEnd = dp(16) })
    }

    private fun header(t: String) = content.addView(TextView(this).apply {
        text = t; textSize = 14f; typeface = bold; setTextColor(0xFF00A5E5.toInt()); setPadding(0, dp(20), 0, dp(8))
    })

    private fun note(t: String) = content.addView(TextView(this).apply {
        text = t; textSize = 16f; typeface = font; setTextColor(0xFF8C8C8C.toInt()); setPadding(0, dp(6), 0, dp(10))
    })

    private fun switch(on: Boolean, label: String, set: (Boolean) -> Unit) = Switch(this).apply {
        isChecked = on; contentDescription = "On: $label"; setOnCheckedChangeListener { _, v -> set(v) }
    }

    private fun row(title: String, sub: String?, end: View?, tap: (() -> Unit)? = null) = content.addView(LinearLayout(this).apply {
        gravity = Gravity.CENTER_VERTICAL; minimumHeight = dp(70); contentDescription = title
        tap?.let { t -> setOnClickListener { t() } }
        addView(LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            addView(TextView(context).apply { text = title; textSize = 22f; typeface = bold; setTextColor(Color.WHITE) })
            if (!sub.isNullOrEmpty()) addView(TextView(context).apply { text = sub; textSize = 16f; typeface = font; setTextColor(0xFF8C8C8C.toInt()) })
        }, LinearLayout.LayoutParams(0, -2, 1f))
        end?.let { addView(it) }
    })
}
