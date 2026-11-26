package com.bompotis.etesian.feeds

import android.content.Context
import android.util.Base64
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder

/**
 * A sync account (2026-11-24, user): the subscriptions, the posts and what is read or starred live on the user's own
 * server, and Feeds shows and changes them there. With no account, Feeds fetches its feeds itself, as before.
 *
 * A refresh first sends what changed here since the last one (read, unread, star, unstar: queued, so it also works
 * offline), then takes the server's feeds, posts and states. Adding and removing a feed go to the server.
 */
object Sync {
    const val NONE = ""
    const val FRESHRSS = "freshrss"
    const val NEXTCLOUD = "nextcloud"
    const val TTRSS = "ttrss"
    const val CLOUD = "cloud"
    /** This phone's own Cloud Companion account (Bridge), while Feeds is switched on there: not in the chooser. */
    const val PHONE = "phone"

    /** The services, in the order the account dialog lists them. */
    val SERVICES = listOf(FRESHRSS to "FreshRSS", NEXTCLOUD to "Nextcloud News", TTRSS to "Tiny Tiny RSS", CLOUD to "Cloud Companion share")

    class Account(val service: String, val server: String, val user: String, val password: String) {
        val name get() = if (service == PHONE) "Cloud Companion" else SERVICES.firstOrNull { it.first == service }?.second ?: service
    }

    /** [read] and [starred] null: the server keeps no such state, so the phone's own stays (Cloud Companion). */
    class Remote(val feeds: List<Feeds.Feed>, val items: List<Feeds.Item>, val read: Set<String>?, val starred: Set<String>?)

    /** Whether the account can change its feed list from the phone (Cloud Companion's is the owner's alone). */
    fun canEditFeeds(ctx: Context) = account(ctx)?.service != CLOUD

    private const val PREFS = "sync"
    private const val KEY_PENDING = "pending"
    /** Posts taken from the server at each refresh, newest first (read and unread). */
    private const val BATCH = 200

    private fun prefs(ctx: Context) = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun account(ctx: Context): Account? = prefs(ctx).let { p ->
        p.getString("service", NONE)!!.takeIf { it.isNotEmpty() }?.let {
            Account(it, p.getString("server", "")!!, p.getString("user", "")!!, p.getString("password", "")!!)
        }
    }

    fun active(ctx: Context) = account(ctx) != null

    /** Checks the account on the server (blocking); stores it when it works. Returns an error message or null. */
    fun signIn(ctx: Context, a: Account): String? = runCatching {
        val s = service(ctx, a)
        s.login()
        s.feeds()
        prefs(ctx).edit().putString("service", a.service).putString("server", a.server.trim().trimEnd('/'))
            .putString("user", a.user).putString("password", a.password).remove(KEY_PENDING).remove("feed_ids").apply()
        null
    }.getOrElse { it.message ?: "Couldn't sign in" }

    fun signOut(ctx: Context) { prefs(ctx).edit().clear().apply() }

    /** This phone's Cloud Companion account becomes the sync account (its Feeds switch was turned on). */
    fun usePhone(ctx: Context) {
        prefs(ctx).edit().clear().putString("service", PHONE).apply()
    }

    /** A read or star change made here, for the server at the next refresh. */
    fun queue(ctx: Context, op: String, id: String) {
        if (!active(ctx)) return
        val opposite = mapOf("read" to "unread", "unread" to "read", "star" to "unstar", "unstar" to "star")[op]
        val s = prefs(ctx).getStringSet(KEY_PENDING, emptySet())!!.toMutableSet()
        s.remove("$opposite:$id"); s.add("$op:$id")
        prefs(ctx).edit().putStringSet(KEY_PENDING, s).apply()
        // this phone's Cloud Companion account: sent at once, so the web app and other devices see it now (else at the next refresh)
        if (account(ctx)?.service == PHONE) Thread { runCatching { flush(ctx) } }.start()
    }

    /** Blocking: sends the queued changes; those sent leave the queue (a change made meanwhile stays). */
    @Synchronized
    fun flush(ctx: Context) {
        val a = account(ctx) ?: return
        val pending = prefs(ctx).getStringSet(KEY_PENDING, emptySet())!!.toSet()
        if (pending.isEmpty()) return
        val s = service(ctx, a)
        s.login()
        pending.groupBy({ it.substringBefore(':') }, { it.substringAfter(':') }).forEach { (op, ids) -> s.mark(op, ids) }
        val left = prefs(ctx).getStringSet(KEY_PENDING, emptySet())!!.toMutableSet().apply { removeAll(pending) }
        prefs(ctx).edit().putStringSet(KEY_PENDING, left).apply()
    }

    /** Blocking: sends the queued changes, then returns everything on the server. */
    fun pull(ctx: Context): Remote {
        val a = account(ctx) ?: error("No account")
        val s = service(ctx, a)
        s.login()
        flush(ctx)
        val skip = ignored(ctx).keys
        val feeds = s.feeds()
        prefs(ctx).edit().putString("feed_ids", JSONObject(feeds.associate { it.second.url to it.first }).toString()).apply()
        val r = s.items(feeds.map { it.second }.filter { it.url !in skip })
        return Remote(r.feeds, r.items.filter { it.feedUrl !in skip }, r.read, r.starred)
    }

    /**
     * Feeds removed here but left on the server (2026-11-24, user: removing must not assume the server too): every sync
     * skips them, until the user resumes them (IgnoredActivity). Per account: signing out forgets them. url → title.
     */
    fun ignored(ctx: Context): Map<String, String> = runCatching {
        JSONObject(prefs(ctx).getString("ignored", "{}")!!).let { o -> o.keys().asSequence().associateWith { o.getString(it) } }
    }.getOrDefault(emptyMap())

    fun ignore(ctx: Context, url: String, title: String) = putIgnored(ctx, ignored(ctx) + (url to title))
    fun resume(ctx: Context, url: String) = putIgnored(ctx, ignored(ctx) - url)
    private fun putIgnored(ctx: Context, m: Map<String, String>) {
        prefs(ctx).edit().putString("ignored", JSONObject(m).toString()).apply()
    }

    /** Blocking: subscribes on the server. */
    fun subscribe(ctx: Context, url: String) { service(ctx, account(ctx)!!).also { it.login() }.subscribe(url) }

    /** Blocking: unsubscribes on the server. */
    fun unsubscribe(ctx: Context, url: String) {
        val id = runCatching { JSONObject(prefs(ctx).getString("feed_ids", "{}")!!).getString(url) }.getOrNull()
            ?: error("The server doesn't list this feed")
        service(ctx, account(ctx)!!).also { it.login() }.unsubscribe(id)
    }

    private fun service(ctx: Context, a: Account): Service = when (a.service) {
        PHONE -> PhoneAccount(ctx.applicationContext)
        FRESHRSS -> GReader(a)
        NEXTCLOUD -> NextcloudNews(a)
        TTRSS -> TinyTinyRss(a)
        CLOUD -> CloudCompanion(a)
        else -> error("Unknown service")
    }

    private interface Service {
        fun login()
        /** (the server's id, the feed). */
        fun feeds(): List<Pair<String, Feeds.Feed>>
        fun items(feeds: List<Feeds.Feed>): Remote
        /** [op]: read, unread, star or unstar; [ids]: Feeds item ids. */
        fun mark(op: String, ids: List<String>)
        fun subscribe(url: String)
        fun unsubscribe(id: String)
    }

    // --- HTTP ---------------------------------------------------------------------------------------------------

    private fun http(method: String, url: String, headers: Map<String, String>, body: String? = null, type: String? = null): String {
        val c = URL(url).openConnection() as HttpURLConnection
        try {
            c.requestMethod = method
            c.connectTimeout = 10000; c.readTimeout = 30000
            c.setRequestProperty("User-Agent", "EtesianFeeds/1.0 (Android)")
            headers.forEach { (k, v) -> c.setRequestProperty(k, v) }
            if (body != null) {
                c.doOutput = true
                c.setRequestProperty("Content-Type", type ?: "application/x-www-form-urlencoded")
                c.outputStream.use { it.write(body.toByteArray()) }
            }
            val code = c.responseCode
            if (code == 401 || code == 403) error("Wrong user name or password")
            if (code >= 400) error("The server answered $code")
            return c.inputStream.use { it.readBytes().toString(Charsets.UTF_8) }
        } finally { c.disconnect() }
    }

    private fun enc(s: String) = URLEncoder.encode(s, "UTF-8")
    private fun form(vararg p: Pair<String, String>) = p.joinToString("&") { enc(it.first) + "=" + enc(it.second) }

    private fun excerpt(html: String) = android.text.Html.fromHtml(html, android.text.Html.FROM_HTML_MODE_COMPACT)
        .toString().replace(Regex("\\s+"), " ").trim().take(300)

    // --- FreshRSS: the Google Reader API (api/greader.php) ------------------------------------------------------

    private class GReader(val a: Account) : Service {
        val base = a.server.trim().trimEnd('/').let { if (it.endsWith("greader.php")) it else "$it/api/greader.php" }
        var auth = ""
        val h get() = mapOf("Authorization" to "GoogleLogin auth=$auth")
        val token by lazy { http("GET", "$base/reader/api/0/token", h).trim() }

        override fun login() {
            val r = http("POST", "$base/accounts/ClientLogin", emptyMap(), form("Email" to a.user, "Passwd" to a.password))
            auth = r.lines().firstOrNull { it.startsWith("Auth=") }?.substringAfter("=") ?: error("Wrong user name or password")
        }

        override fun feeds(): List<Pair<String, Feeds.Feed>> {
            val arr = JSONObject(http("GET", "$base/reader/api/0/subscription/list?output=json", h)).getJSONArray("subscriptions")
            return (0 until arr.length()).map { arr.getJSONObject(it) }.map {
                it.getString("id") to Feeds.Feed(it.optString("url").ifEmpty { it.getString("id") }, it.optString("title"))
            }
        }

        override fun items(feeds: List<Feeds.Feed>): Remote {
            val byStream = JSONObject(http("GET", "$base/reader/api/0/subscription/list?output=json", h))
                .getJSONArray("subscriptions").let { arr -> (0 until arr.length()).associate {
                    arr.getJSONObject(it).let { f -> f.getString("id") to f.optString("url") } } }
            val arr = JSONObject(http("GET", "$base/reader/api/0/stream/contents/user/-/state/com.google/reading-list?output=json&n=$BATCH", h))
                .getJSONArray("items")
            val read = HashSet<String>(); val starred = HashSet<String>()
            val items = (0 until arr.length()).map { arr.getJSONObject(it) }.map { o ->
                val id = "fr:" + o.getString("id")
                val cats = o.optJSONArray("categories") ?: JSONArray()
                (0 until cats.length()).map { cats.getString(it) }.forEach { c ->
                    if (c.endsWith("/state/com.google/read")) read += id
                    if (c.endsWith("/state/com.google/starred")) starred += id
                }
                val origin = o.optJSONObject("origin")
                val stream = origin?.optString("streamId").orEmpty()
                val html = (o.optJSONObject("content") ?: o.optJSONObject("summary"))?.optString("content").orEmpty()
                val link = (o.optJSONArray("canonical") ?: o.optJSONArray("alternate"))?.optJSONObject(0)?.optString("href").orEmpty()
                Feeds.Item(byStream[stream] ?: stream, origin?.optString("title").orEmpty(), o.optString("title"),
                    excerpt(html), html, link, o.optLong("published") * 1000, id)
            }
            return Remote(feeds, items, read, starred)
        }

        override fun mark(op: String, ids: List<String>) {
            val tag = if (op == "read" || op == "unread") "user/-/state/com.google/read" else "user/-/state/com.google/starred"
            val add = op == "read" || op == "star"
            ids.chunked(50).forEach { chunk ->
                val body = (chunk.map { "i" to it.removePrefix("fr:") } + ((if (add) "a" else "r") to tag) + ("T" to token))
                http("POST", "$base/reader/api/0/edit-tag", h, form(*body.toTypedArray()))
            }
        }

        override fun subscribe(url: String) {
            http("POST", "$base/reader/api/0/subscription/quickadd", h, form("quickadd" to url, "T" to token))
        }

        override fun unsubscribe(id: String) {
            http("POST", "$base/reader/api/0/subscription/edit", h, form("ac" to "unsubscribe", "s" to id, "T" to token))
        }
    }

    // --- Nextcloud News: its REST API v1-3 ------------------------------------------------------------------------

    private class NextcloudNews(val a: Account) : Service {
        val base = a.server.trim().trimEnd('/').let { if ("/apps/news/api/" in it) it else "$it/index.php/apps/news/api/v1-3" }
        val h = mapOf("Authorization" to "Basic " + Base64.encodeToString("${a.user}:${a.password}".toByteArray(), Base64.NO_WRAP))
        var urls = emptyMap<Long, Feeds.Feed>()

        override fun login() {}

        override fun feeds(): List<Pair<String, Feeds.Feed>> {
            val arr = JSONObject(http("GET", "$base/feeds", h)).getJSONArray("feeds")
            val list = (0 until arr.length()).map { arr.getJSONObject(it) }.map {
                it.getLong("id") to Feeds.Feed(it.getString("url"), it.optString("title").ifEmpty { it.getString("url") })
            }
            urls = list.toMap()
            return list.map { it.first.toString() to it.second }
        }

        override fun items(feeds: List<Feeds.Feed>): Remote {
            val read = HashSet<String>(); val starred = HashSet<String>()
            // type 3: all posts; type 2: starred ones (which may be older than the newest batch).
            val all = listOf("$base/items?type=3&id=0&getRead=true&batchSize=$BATCH", "$base/items?type=2&id=0&getRead=true&batchSize=-1")
                .flatMap { u -> JSONObject(http("GET", u, h)).getJSONArray("items").let { arr -> (0 until arr.length()).map { arr.getJSONObject(it) } } }
                .distinctBy { it.getLong("id") }
            val items = all.map { o ->
                val id = "nc:" + o.getLong("id")
                if (!o.optBoolean("unread", true)) read += id
                if (o.optBoolean("starred")) starred += id
                val feed = urls[o.optLong("feedId")]
                val html = o.optString("body")
                Feeds.Item(feed?.url.orEmpty(), feed?.title.orEmpty(), o.optString("title"), excerpt(html), html,
                    o.optString("url"), o.optLong("pubDate") * 1000, id)
            }
            return Remote(feeds, items, read, starred)
        }

        override fun mark(op: String, ids: List<String>) {
            val numbers = JSONArray(ids.mapNotNull { it.removePrefix("nc:").toLongOrNull() })
            http("POST", "$base/items/$op/multiple", h, JSONObject().put("itemIds", numbers).toString(), "application/json")
        }

        override fun subscribe(url: String) {
            http("POST", "$base/feeds", h, JSONObject().put("url", url).put("folderId", JSONObject.NULL).toString(), "application/json")
        }

        override fun unsubscribe(id: String) { http("DELETE", "$base/feeds/$id", h) }
    }

    // --- Tiny Tiny RSS: its JSON API (api/, "Enable API" in its preferences) ------------------------------------------

    private class TinyTinyRss(val a: Account) : Service {
        val base = a.server.trim().trimEnd('/').let { if (it.endsWith("/api")) "$it/" else "$it/api/" }
        var sid = ""

        fun call(op: String, vararg p: Pair<String, Any>): Any {
            val body = JSONObject().put("op", op)
            if (sid.isNotEmpty()) body.put("sid", sid)
            p.forEach { body.put(it.first, it.second) }
            val r = JSONObject(http("POST", base, emptyMap(), body.toString(), "application/json"))
            if (r.optInt("status") != 0) {
                val e = r.optJSONObject("content")?.optString("error").orEmpty()
                error(when (e) {
                    "LOGIN_ERROR" -> "Wrong user name or password"
                    "API_DISABLED" -> "The API is off: turn on \"Enable API\" in Tiny Tiny RSS's preferences"
                    else -> "Tiny Tiny RSS answered ${e.ifEmpty { "an error" }}"
                })
            }
            return r.get("content")
        }

        override fun login() {
            sid = (call("login", "user" to a.user, "password" to a.password) as JSONObject).getString("session_id")
        }

        override fun feeds(): List<Pair<String, Feeds.Feed>> {
            // -3: every feed, without the special ones (Starred, Fresh...).
            val arr = call("getFeeds", "cat_id" to -3) as JSONArray
            return (0 until arr.length()).map { arr.getJSONObject(it) }.map {
                it.getLong("id").toString() to Feeds.Feed(it.getString("feed_url"), it.optString("title").ifEmpty { it.getString("feed_url") })
            }
        }

        override fun items(feeds: List<Feeds.Feed>): Remote {
            val urls = feeds(); val byId = urls.associate { it.first to it.second }
            val read = HashSet<String>(); val starred = HashSet<String>()
            // -4: all articles; -1: the starred ones, which may be older. 200 is the API's limit per call.
            val all = listOf(-4, -1).flatMap { feed ->
                val arr = call("getHeadlines", "feed_id" to feed, "limit" to BATCH, "show_content" to true,
                    "view_mode" to "all_articles", "order_by" to "feed_dates") as JSONArray
                (0 until arr.length()).map { arr.getJSONObject(it) }
            }.distinctBy { it.getLong("id") }
            val items = all.map { o ->
                val id = "tt:" + o.getLong("id")
                if (!o.optBoolean("unread", true)) read += id
                if (o.optBoolean("marked")) starred += id
                val feed = byId[o.optLong("feed_id").toString()]
                val html = o.optString("content")
                Feeds.Item(feed?.url.orEmpty(), feed?.title ?: o.optString("feed_title"), o.optString("title"), excerpt(html), html,
                    o.optString("link"), o.optLong("updated") * 1000, id)
            }
            return Remote(feeds, items, read, starred)
        }

        override fun mark(op: String, ids: List<String>) {
            // field 0: starred, 2: unread; mode 1 sets it, 0 clears it.
            val (field, mode) = when (op) { "read" -> 2 to 0; "unread" -> 2 to 1; "star" -> 0 to 1; else -> 0 to 0 }
            call("updateArticle", "article_ids" to ids.joinToString(",") { it.removePrefix("tt:") }, "mode" to mode, "field" to field)
        }

        override fun subscribe(url: String) { call("subscribeToFeed", "feed_url" to url) }

        override fun unsubscribe(id: String) { call("unsubscribeFeed", "feed_id" to id.toLong()) }
    }

    // --- Cloud Companion: the owner's feeds, shared with feed readers (its docs/feeds.md) ---------------------------------------

    /**
     * This phone's Cloud Companion account (Bridge): the owner's feeds and posts, with read and starred kept there (the same
     * marks as the web app's), and feeds added and removed there. A feed's id is its address.
     */
    private class PhoneAccount(val ctx: Context) : Service {
        var cached: JSONObject? = null
        fun doc() = cached ?: Bridge.call(ctx, "GET", "/phe/feeds").also { cached = it }

        override fun login() { cached = null }

        override fun feeds(): List<Pair<String, Feeds.Feed>> {
            val arr = doc().optJSONArray("feeds") ?: JSONArray()
            return (0 until arr.length()).map { arr.getJSONObject(it) }.map {
                it.getString("url") to Feeds.Feed(it.getString("url"), it.optString("title").ifEmpty { it.getString("url") })
            }
        }

        override fun items(feeds: List<Feeds.Feed>): Remote {
            val arr = doc().optJSONArray("posts") ?: JSONArray()
            val items = (0 until arr.length()).map { arr.getJSONObject(it) }.take(BATCH * 5).map { o ->
                val html = o.optString("html")
                val time = runCatching { java.time.OffsetDateTime.parse(o.optString("published")).toInstant().toEpochMilli() }.getOrDefault(0L)
                Feeds.Item(o.optString("feedURL"), o.optString("feed"), o.optString("title"), o.optString("summary").ifEmpty { excerpt(html) },
                    html, o.optString("link"), time, "cc:" + o.getString("id"))
            }
            val st = Bridge.call(ctx, "GET", "/phe/feeds/state")
            fun ids(k: String) = st.optJSONArray(k)?.let { a -> (0 until a.length()).map { "cc:" + a.getString(it) }.toSet() } ?: emptySet()
            return Remote(feeds, items, ids("read"), ids("starred"))
        }

        override fun mark(op: String, ids: List<String>) {
            ids.chunked(1000).forEach { part ->
                Bridge.call(ctx, "POST", "/phe/feeds/mark", JSONObject().put("op", op).put("ids", JSONArray(part.map { it.removePrefix("cc:") })))
            }
        }

        override fun subscribe(url: String) { Bridge.call(ctx, "POST", "/phe/feeds/add", JSONObject().put("url", url)) }
        override fun unsubscribe(id: String) { Bridge.call(ctx, "POST", "/phe/feeds/remove", JSONObject().put("url", id)) }
    }

    /**
     * Read only: the share's address (public, or private with the token in it) gives the feeds and their posts. The list is the
     * owner's, changed in Cloud Companion; read and starred stay on this phone.
     */
    private class CloudCompanion(val a: Account) : Service {
        val index = a.server.trim().trimEnd('/').let { if (it.endsWith("/index.json")) it else "$it/index.json" }
        var cached: JSONObject? = null
        fun doc() = cached ?: JSONObject(http("GET", index, emptyMap()).also {
            if (!it.trimStart().startsWith("{")) error("That is not a Cloud Companion feeds address")
        }).also { cached = it }

        override fun login() { cached = null }

        override fun feeds(): List<Pair<String, Feeds.Feed>> {
            val arr = doc().optJSONArray("feeds") ?: error("That is not a Cloud Companion feeds address")
            return (0 until arr.length()).map { arr.getJSONObject(it) }.map {
                it.getString("url") to Feeds.Feed(it.getString("url"), it.optString("title").ifEmpty { it.getString("url") })
            }
        }

        override fun items(feeds: List<Feeds.Feed>): Remote {
            val arr = doc().optJSONArray("posts") ?: JSONArray()
            val items = (0 until arr.length()).map { arr.getJSONObject(it) }.map { o ->
                val html = o.optString("html")
                val time = runCatching { java.time.OffsetDateTime.parse(o.optString("published")).toInstant().toEpochMilli() }.getOrDefault(0L)
                Feeds.Item(o.optString("feedURL"), o.optString("feed"), o.optString("title"), o.optString("summary").ifEmpty { excerpt(html) },
                    html, o.optString("link"), time, "cc:" + o.getString("id"))
            }
            return Remote(feeds, items, null, null)
        }

        override fun mark(op: String, ids: List<String>) {}
        override fun subscribe(url: String) = error("Add feeds on Cloud Companion's Feeds page; only its owner changes the list")
        override fun unsubscribe(id: String) = error("Only Cloud Companion's owner changes the list")
    }
}
