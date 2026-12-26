package com.bompotis.etesian.companion

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.HandlerThread
import android.os.Message
import android.os.Messenger
import android.util.Log
import com.bompotis.etesian.companion.client.Cbor
import com.bompotis.etesian.companion.client.Companion
import com.bompotis.etesian.companion.client.Frame
import javax.crypto.Mac
import javax.crypto.spec.SecretKeySpec

/**
 * The phone's one connection to Cloud Companion (its /ws frames, docs/nodes.md): signs in with the paired device key,
 * announces what the user allows ([Grants]) and keeps it up to date, passes events to the apps that subscribed, and runs
 * commands from other devices: built in ([Builtins]) or by the app that serves them, and only if the user allows them.
 * It reconnects by itself (backing off, and at once when the network comes back). Everything runs on one thread.
 */
object Link {
    private const val TAG = "EtesianCompanion"
    private lateinit var app: Context
    private val thread = HandlerThread("companion-link").apply { start() }
    private val h = Handler(thread.looper)

    @Volatile var ws: WebSocket? = null; private set
    @Volatile var online = false; private set
    @Volatile var lastError: String? = null; private set
    private var backoff = 2000L
    private var started = false

    /** A bound app: what it subscribed to and serves. */
    private class Client(val out: Messenger) { val topics = HashSet<String>(); val caps = HashSet<String>() }
    private val clients = LinkedHashMap<android.os.IBinder, Client>()
    /** A request waiting for its answer: from a bound app (client), or from Companion itself (done). */
    private class Pending(val client: Messenger?, val local: Int, val reply: String, val done: ((Frame?, String?) -> Unit)? = null)
    private val pending = HashMap<Int, Pending>()
    private var nextId = 1
    /** Commands handed to an app, by the id the result goes back under. */
    private val forwarded = HashMap<Int, Int>()
    private var nextCmd = 1

    val listeners = java.util.concurrent.CopyOnWriteArrayList<() -> Unit>()
    private fun changed() = listeners.forEach { l -> Handler(android.os.Looper.getMainLooper()).post { l() } }

    fun start(ctx: Context) {
        app = ctx.applicationContext
        h.post {
            if (started) return@post
            started = true
            app.getSystemService(ConnectivityManager::class.java).registerDefaultNetworkCallback(object : ConnectivityManager.NetworkCallback() {
                override fun onAvailable(network: Network) { h.post { if (ws == null) { backoff = 2000; h.removeCallbacks(connect); h.post(connect) } } }
            })
            h.post(connect)
        }
    }

    /** After pairing, or after signing out: connect again (or stay away). */
    fun restart() = h.post { drop("restart"); backoff = 2000; h.removeCallbacks(connect); h.post(connect) }

    private val connect: Runnable = Runnable {
        val acc = Account.get(app) ?: run { online = false; changed(); return@Runnable }
        if (ws != null) return@Runnable
        Thread {
            try {
                val s = WebSocket.open(Account.wsUrl(acc.server))
                val ch = Frame.of(s.read() ?: error("closed"))
                if (ch.t != "challenge") error("unexpected ${ch.t}")
                val mac = Mac.getInstance("HmacSHA256").apply { init(SecretKeySpec(acc.key, "HmacSHA256")) }
                mac.update(ch.bytes("nonce") ?: ByteArray(0)); mac.update("phecloud-v1".toByteArray())
                s.send(Cbor.encode(mapOf("t" to "hello", "dev" to acc.dev, "mac" to mac.doFinal())))
                val w = Frame.of(s.read() ?: error("closed"))
                if (w.t == "error") {
                    if (w.str("msg") == "unknown or revoked device") h.post { revoked() }
                    error(w.str("msg"))
                }
                if (w.t != "welcome") error("unexpected ${w.t}")
                h.post { up(s) }
                while (true) {
                    val b = s.read() ?: break
                    val f = runCatching { Frame.of(b) }.getOrNull() ?: continue
                    h.post { frame(s, f) }
                }
                h.post { down(s, "closed") }
            } catch (e: Exception) {
                Log.i(TAG, "connection: ${e.message}")
                h.post { lastError = e.message; retry() }
            }
        }.start()
    }

    private fun up(s: WebSocket) {
        ws = s; online = true; lastError = null; backoff = 2000
        Log.i(TAG, "connected")
        announce()
        h.postDelayed(ping, 45000)
        clients.values.forEach { state(it, true) }
        changed()
    }

    private fun down(s: WebSocket, why: String) {
        if (ws !== s) return
        drop(why); retry()
    }

    private fun drop(why: String) {
        val s = ws ?: return
        ws = null; online = false
        s.close()
        h.removeCallbacks(ping)
        Log.i(TAG, "disconnected: $why")
        pending.values.forEach { reply(it, null, "Cloud Companion is not connected") }; pending.clear()
        clients.values.forEach { state(it, false) }
        changed()
    }

    private fun retry() {
        if (Account.get(app) == null) return
        h.removeCallbacks(connect)
        h.postDelayed(connect, backoff)
        backoff = minOf(backoff * 2, 300_000)
    }

    private val ping: Runnable = Runnable { send(mapOf("t" to "ping")); h.postDelayed(ping, 45000) }

    /** The server forgot this phone (revoked on another device): the account goes, and the user sees why. */
    private fun revoked() {
        Account.forget(app)
        Clients.unbind(app)
        lastError = "This phone was removed from Cloud Companion"
        changed()
    }

    private fun send(m: Map<String, Any?>): Boolean {
        val s = ws ?: return false
        return runCatching { s.send(Cbor.encode(m)); true }.getOrElse { down(s, it.message ?: "write failed"); false }
    }

    /**
     * A request of Companion's own (the address book and calendar sync): [done] gets the answer (type [reply]) or why
     * there is none, on the link's thread. Within what the user allows, as an app's request.
     */
    fun ask(m: Map<String, Any?>, reply: String, done: (Frame?, String?) -> Unit) = h.post {
        val f = Frame(m)
        if (!allowedRequest(f)) return@post done(null, "not allowed on this phone")
        val id = nextId++
        pending[id] = Pending(null, 0, reply, done)
        if (!send(m + ("id" to id))) { pending.remove(id); return@post done(null, "Cloud Companion is not connected") }
        h.postDelayed({ pending.remove(id)?.let { reply(it, null, "no answer from Cloud Companion") } }, 20000)
    }

    /** What the user allows, of what something on the phone handles. */
    fun announce() = h.post {
        val caps = Grants.CONTROL.map { it.id }.filter { Grants.allowed(app, it) && provided(it) }
        val sync = Grants.SYNC.map { it.id }.filter { Grants.allowed(app, it) && handled(it) }
        send(mapOf("t" to "node", "caps" to caps, "sync" to sync,
            "info" to mapOf("model" to Build.MODEL, "os" to "Etesian")))
        clients.values.forEach { state(it, online) } // the apps hear what is allowed now (a switch turned on starts its sync)
        Pim.apply(app, online) // and the address book and calendar follow their switches
        FilesProvider.changed(app) // Files shows Cloud Companion, or no longer
        if (!Grants.allowed(app, "media.play")) Player.button(app, "stop") // switched off: music sent here stops
    }

    fun provided(cap: String) = cap in Builtins.CAPS || clients.values.any { cap in it.caps }
    fun handled(topic: String) = topic in Builtins.TOPICS || clients.values.any { topic in it.topics }
    /** Shown in the account settings: what something on the phone handles, or handled before (its app is not running). */
    fun known(id: String): Boolean = provided(id) || handled(id) ||
        app.getSharedPreferences("known", Context.MODE_PRIVATE).getBoolean(id, false)

    private fun remember(id: String) = app.getSharedPreferences("known", Context.MODE_PRIVATE).edit().putBoolean(id, true).apply()

    private fun frame(s: WebSocket, f: Frame) {
        if (ws !== s) return
        when (f.t) {
            "event" -> {
                val topic = f.str("topic")
                if (topic != "nodes" && !Grants.allowed(app, topic)) return
                if (topic in Builtins.TOPICS) Builtins.event(app, topic, f.str("kind"), f.map("data"))
                if (topic == "media.play") Player.event(app, f.str("kind"), f.map("data")) // music sent here (Player)
                // to the apps that follow the topic, or that run the command it is work for ("sms.send" → queued texts)
                clients.values.filter { topic in it.topics || topic in it.caps }.forEach { msg(it.out, Companion.EVENT, 0, f) }
            }
            "cmd" -> command(f)
            "pong" -> {}
            "error" -> Log.w(TAG, "server: ${f.str("msg")}")
            else -> {
                // An answer: by its id, or (frames the server answers without one, such as nodelist) the oldest asking for it.
                val id = f.int("id").takeIf { pending[it]?.reply == f.t }
                    ?: pending.entries.firstOrNull { it.value.reply == f.t }?.key ?: return
                reply(pending.remove(id)!!, f, null)
            }
        }
    }

    private fun command(f: Frame) {
        val id = f.int("id")
        val cap = f.str("cap")
        val done = { ok: Boolean, err: String?, data: Map<String, Any?>? ->
            h.post { send(mapOf("t" to "cmdres", "id" to id, "ok" to ok, "err" to err, "data" to data)) }; Unit
        }
        if (!Grants.allowed(app, cap)) return done(false, "not allowed on this phone", null)
        if (cap in Builtins.CAPS) {
            Builtins.run(app, cap, f.str("from_name").ifEmpty { f.str("from") }, f.map("args"), done)
            return
        }
        val c = clients.values.firstOrNull { cap in it.caps } ?: return done(false, "nothing on the phone handles $cap now", null)
        val local = nextCmd++
        forwarded[local] = id
        msg(c.out, Companion.CMD, local, f)
        h.postDelayed({ forwarded.remove(local)?.let { done(false, "no answer from the app", null) } }, 25000)
    }

    private fun msg(to: Messenger, what: Int, arg: Int, f: Frame) {
        runCatching { to.send(Message.obtain(null, what, arg, 0).apply { data = Bundle().apply { putByteArray(Companion.K_FRAME, Cbor.encode(f.m)) } }) }
    }

    private fun reply(p: Pending, f: Frame?, err: String?) {
        p.done?.let { done -> runCatching { done(f, err ?: f?.str("err")?.ifEmpty { null }) }; return }
        runCatching {
            p.client!!.send(Message.obtain(null, Companion.REPLY, p.local, 0).apply {
                data = Bundle().apply { f?.let { putByteArray(Companion.K_FRAME, Cbor.encode(it.m + ("id" to p.local))) }; putString(Companion.K_ERR, err) }
            })
        }
    }

    /** Online or not, and which pairing (the device id): an app keeps per-pairing state (what it uploaded). */
    private fun state(c: Client, up: Boolean) = runCatching {
        c.out.send(Message.obtain(null, Companion.STATE, if (up) 1 else 0, 0).apply {
            data = Bundle().apply {
                putString(Companion.K_NAME, Account.get(app)?.dev)
                putStringArrayList(Companion.K_ALLOWED, ArrayList((Grants.SYNC + Grants.CONTROL).map { it.id }.filter { Grants.allowed(app, it) }))
            }
        })
    }

    /** A message from a bound app (BridgeService). */
    fun bridge(m: Message) {
        val copy = Message.obtain(m)
        h.post { handle(copy) }
    }

    private fun handle(m: Message) {
        val out = m.replyTo ?: return
        val c = clients.getOrPut(out.binder) {
            Client(out).also { out.binder.linkToDeath({ h.post { clients.remove(out.binder); announce() } }, 0) }
        }
        when (m.what) {
            Companion.HELLO -> state(c, online)
            Companion.SUBSCRIBE -> m.data.getString(Companion.K_NAME)?.let { if (c.topics.add(it)) { remember(it); announce(); changed() } }
            Companion.SERVE -> m.data.getString(Companion.K_NAME)?.let { if (c.caps.add(it)) { remember(it); announce(); changed() } }
            Companion.REQUEST -> {
                val f = Frame.of(m.data.getByteArray(Companion.K_FRAME) ?: return)
                val reply = m.data.getString(Companion.K_NAME) ?: return
                val p = Pending(out, m.arg1, reply)
                if (!allowedRequest(f)) return reply(p, null, "not allowed on this phone")
                val id = nextId++
                pending[id] = p
                if (!send(within(f).m + ("id" to id))) { pending.remove(id); reply(p, null, "Cloud Companion is not connected") }
                h.postDelayed({ pending.remove(id)?.let { reply(it, null, "no answer from Cloud Companion") } }, 20000)
            }
            Companion.REST -> {
                val f = Frame.of(m.data.getByteArray(Companion.K_FRAME) ?: return)
                val p = Pending(out, m.arg1, "")
                val path = f.str("path")
                if (!allowedRest(f.str("method").ifEmpty { "GET" }, path)) return reply(p, null, "not allowed on this phone")
                restPool.execute {
                    val r = runCatching { Rest.raw(app, f.str("method").ifEmpty { "GET" }, path, f.m["body"] as? String) }
                    h.post {
                        r.onSuccess { (code, body) -> reply(p, Frame(mapOf("status" to code, "body" to body)), null) }
                            .onFailure { reply(p, null, it.message ?: "Cloud Companion could not be reached") }
                    }
                }
            }
            Companion.REST_STREAM -> {
                val f = Frame.of(m.data.getByteArray(Companion.K_FRAME) ?: return)
                val id = m.arg1
                val method = f.str("method").ifEmpty { "GET" }
                val path = f.str("path")
                fun to(what: Int, arg2: Int = 0, b: Bundle? = null) = runCatching {
                    out.send(Message.obtain(null, what, id, arg2).apply { if (b != null) data = b })
                }
                if (!allowedStream(method, path)) {
                    to(Companion.STREAM_END, b = Bundle().apply { putString(Companion.K_ERR, "not allowed on this phone") }); return
                }
                val key = out.binder to id
                val s = Streaming()
                streaming[key] = s
                val run = Runnable {
                    val err = try {
                        val body = (f.m["body"] as? String)?.toByteArray()
                        val c = Rest.open(app, method, path, body ?: ByteArray(0))
                        s.conn = c
                        c.readTimeout = 180_000
                        if (body != null) {
                            c.doOutput = true
                            c.setRequestProperty("Content-Type", "application/json")
                            c.setRequestProperty("Accept", "text/event-stream")
                            c.outputStream.use { it.write(body) }
                        }
                        val code = c.responseCode
                        to(Companion.STREAM_HEAD, code)
                        ((if (code < 400) c.inputStream else c.errorStream))?.use { input ->
                            val buf = ByteArray(8192)
                            while (!s.cancelled) {
                                val n = input.read(buf)
                                if (n < 0) break
                                to(Companion.STREAM_DATA, b = Bundle().apply { putByteArray(Companion.K_DATA, buf.copyOf(n)) })
                            }
                        }
                        null
                    } catch (e: Exception) {
                        if (s.cancelled) null else e.message ?: "Cloud Companion could not be reached"
                    } finally {
                        runCatching { s.conn?.disconnect() }
                        h.post { streaming.remove(key) }
                    }
                    if (!s.cancelled) to(Companion.STREAM_END, b = Bundle().apply { putString(Companion.K_ERR, err) })
                }
                try { streamPool.execute(run) } catch (e: java.util.concurrent.RejectedExecutionException) {
                    streaming.remove(key)
                    to(Companion.STREAM_END, b = Bundle().apply { putString(Companion.K_ERR, "Too many answers at once: try again") })
                }
            }
            Companion.REST_CANCEL -> streaming.remove(out.binder to m.arg1)?.let { s ->
                s.cancelled = true
                Thread { runCatching { s.conn?.disconnect() } }.start()
            }
            Companion.RESULT -> {
                val id = forwarded.remove(m.arg1) ?: return
                val r = Frame.of(m.data.getByteArray(Companion.K_FRAME) ?: return)
                send(mapOf("t" to "cmdres", "id" to id, "ok" to r.bool("ok"), "err" to r.m["err"], "data" to r.m["data"]))
            }
        }
    }

    /** Texts and read state leave the phone only when SMS sync is on (an sms frame may carry just send reports). */
    private fun within(f: Frame): Frame =
        if (f.t == "sms" && !Grants.allowed(app, "sms")) Frame(f.m - "messages" - "read") else f

    private val restPool = java.util.concurrent.Executors.newFixedThreadPool(2)

    /** A streamed call in flight, so the app can stop it. */
    private class Streaming { @Volatile var cancelled = false; @Volatile var conn: java.net.HttpURLConnection? = null }
    private val streaming = HashMap<Pair<android.os.IBinder, Int>, Streaming>()
    /** Answers that stream (a model thinking for minutes) never hold up the other apps' REST calls. */
    private val streamPool = java.util.concurrent.ThreadPoolExecutor(0, 4, 30, java.util.concurrent.TimeUnit.SECONDS,
        java.util.concurrent.SynchronousQueue())

    /**
     * A streamed call goes out only to Cloud Companion's AI gateway, for Glance's assistant: its model list and its chat
     * answers (what the user asks, to the models the server's owner connected).
     */
    private fun allowedStream(method: String, path: String): Boolean {
        val p = path.substringBefore('?')
        if (".." in p || "//" in p) return false
        return (method == "GET" && p == "/phe/ai/v1/models") || (method == "POST" && p == "/phe/ai/v1/chat/completions")
    }

    /**
     * An app's REST call goes out only for what the user lets this phone sync: Feeds' own paths, while Feeds is on. And
     * where the server's AI models are (GET /phe/ai: an address, nothing of the user's), for Glance's assistant.
     * And whether a link's site is on one of the server's lists of harmful sites (/phe/linkcheck), for Messaging's question before a link.
     */
    private fun allowedRest(method: String, path: String): Boolean {
        val p = path.substringBefore('?')
        if (".." in p || "//" in p) return false
        if (p == "/phe/ai") return method == "GET"
        if (p == "/phe/linkcheck") return method == "GET"
        if (p == "/phe/linkcheck/check") return method == "POST"
        return (p == "/phe/feeds" || p.startsWith("/phe/feeds/")) && !p.startsWith("/phe/feeds/share") && Grants.allowed(app, "feeds")
    }

    /** A request goes out only within what the user allows: the frame type's topic must be granted. */
    private fun allowedRequest(f: Frame): Boolean {
        val topic = when (f.t) {
            "sms" -> return Grants.allowed(app, "sms") || Grants.allowed(app, "sms.send")
            "smshistory" -> "sms"
            "chat" -> "chat"
            "hub" -> if (f.str("op").startsWith("events")) "calendar" else "contacts"
            "nodes", "cmd", "ping" -> return true
            else -> return false
        }
        return Grants.allowed(app, topic)
    }
}
