package com.bompotis.etesian.companion.client

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.Message
import android.os.Messenger
import java.util.concurrent.atomic.AtomicInteger

/**
 * An Etesian app's way to Cloud Companion: the Companion app holds the phone's one connection (the /ws frames of
 * docs/nodes.md) and the account; other apps (Messaging, Contacts…) bind to it and use that connection.
 *
 * - [request]: send a frame, get the server's answer (matched by type and id).
 * - [subscribe]: events in a topic (only if the user lets this phone sync it).
 * - [serve]: run a command other devices send (only if the user allows it; the Companion app refuses the rest).
 * - [rest]: a call to Cloud Companion's REST API, signed as this phone (only the paths of what the user lets it sync).
 * - [stream]: the same, its answer handed over piece by piece as it comes (server-sent events: the AI gateway's answers).
 * Callbacks run on the main thread. Needs the signature permission com.bompotis.etesian.companion.permission.BRIDGE.
 */
class Companion(private val ctx: Context) {
    fun interface Events { fun on(topic: String, kind: String, data: Map<String, Any?>) }
    /** A streamed REST answer: [head] once with the HTTP status, [data] for each piece, then [end] (an error, or null). */
    interface Stream {
        fun head(status: Int)
        fun data(bytes: ByteArray)
        fun end(err: String?)
    }
    fun interface Commands { fun run(from: String, args: Map<String, Any?>, done: (ok: Boolean, err: String?, data: Map<String, Any?>?) -> Unit) }

    /** Connected to the server (signed in and online). */
    var connected = false; private set
    /** This phone's device id on Cloud Companion (a new one each time it is paired); null while not paired. */
    var device: String? = null; private set
    /** What the user allows in the account settings (sync topics and commands), as of the last state change. */
    var allowed: Set<String> = emptySet(); private set
    var onState: ((Boolean) -> Unit)? = null

    private val main = Handler(Looper.getMainLooper())
    private var out: Messenger? = null
    private val ids = AtomicInteger()
    private val waiting = HashMap<Int, (Frame?, String?) -> Unit>()
    private val events = HashMap<String, MutableList<Events>>()
    private val served = HashMap<String, Commands>()
    private val queue = ArrayList<Message>()
    private val streams = HashMap<Int, Stream>()

    private val inbox = Messenger(Handler(Looper.getMainLooper()) { m ->
        val b = m.data
        when (m.what) {
            REPLY -> waiting.remove(m.arg1)?.invoke(b.getByteArray(K_FRAME)?.let(Frame::of), b.getString(K_ERR))
            EVENT -> Frame.of(b.getByteArray(K_FRAME)!!).let { f ->
                events[f.str("topic")]?.forEach { it.on(f.str("topic"), f.str("kind"), f.map("data")) }
            }
            CMD -> Frame.of(b.getByteArray(K_FRAME)!!).let { f ->
                val h = served[f.str("cap")]
                val id = m.arg1
                if (h == null) result(id, false, "not served here", null)
                else h.run(f.str("from_name").ifEmpty { f.str("from") }, f.map("args")) { ok, err, data -> result(id, ok, err, data) }
            }
            STREAM_HEAD -> streams[m.arg1]?.head(m.arg2)
            STREAM_DATA -> b.getByteArray(K_DATA)?.let { d -> streams[m.arg1]?.data(d) }
            STREAM_END -> streams.remove(m.arg1)?.end(b.getString(K_ERR))
            STATE -> { connected = m.arg1 == 1; device = b.getString(K_NAME); allowed = b.getStringArrayList(K_ALLOWED)?.toSet() ?: emptySet(); onState?.invoke(connected) }
        }
        true
    })

    private val conn = object : ServiceConnection {
        override fun onServiceConnected(n: ComponentName, b: IBinder) {
            out = Messenger(b)
            post(Message.obtain(null, HELLO))
            events.keys.forEach { t -> post(Message.obtain(null, SUBSCRIBE).apply { data = Bundle().apply { putString(K_NAME, t) } }) }
            served.keys.forEach { c -> post(Message.obtain(null, SERVE).apply { data = Bundle().apply { putString(K_NAME, c) } }) }
            queue.forEach(::post); queue.clear()
        }
        override fun onServiceDisconnected(n: ComponentName) {
            out = null; connected = false; onState?.invoke(false)
            waiting.values.forEach { it(null, "Cloud Companion stopped") }; waiting.clear()
            streams.values.forEach { it.end("Cloud Companion stopped") }; streams.clear()
        }
    }

    fun bind(): Boolean = ctx.bindService(Intent(ACTION).setPackage(PACKAGE), conn, Context.BIND_AUTO_CREATE)
    fun unbind() { runCatching { ctx.unbindService(conn) }; out = null }

    private fun post(m: Message) {
        m.replyTo = inbox
        val o = out
        if (o == null) { queue.add(m); return }
        runCatching { o.send(m) }
    }

    /** Sends [frame] (a map with "t"; its "id" is set here) and calls [done] with the answer of type [reply]. */
    fun request(frame: Map<String, Any?>, reply: String, done: (Frame?, String?) -> Unit) {
        val id = ids.incrementAndGet()
        waiting[id] = done
        post(Message.obtain(null, REQUEST, id, 0).apply {
            data = Bundle().apply { putByteArray(K_FRAME, Cbor.encode(frame + ("id" to id))); putString(K_NAME, reply) }
        })
    }

    /**
     * A REST call signed as this phone (Feeds: /phe/feeds/..., while Feeds is switched on): [done] gets the HTTP status and
     * body, or an error (not allowed, not signed in, offline) with status 0.
     */
    fun rest(method: String, path: String, body: String?, done: (status: Int, body: String?, err: String?) -> Unit) {
        val id = ids.incrementAndGet()
        waiting[id] = { f, err -> done(f?.int("status") ?: 0, f?.str("body"), err) }
        post(Message.obtain(null, REST, id, 0).apply {
            data = Bundle().apply { putByteArray(K_FRAME, Cbor.encode(mapOf("method" to method, "path" to path, "body" to body))) }
        })
    }

    /**
     * A REST call signed as this phone whose answer comes piece by piece (only the AI gateway's paths: /phe/ai/v1/models,
     * /phe/ai/v1/chat/completions). Returns its id for [cancel]. Callbacks on the main thread.
     */
    fun stream(method: String, path: String, body: String?, s: Stream): Int {
        val id = ids.incrementAndGet()
        streams[id] = s
        post(Message.obtain(null, REST_STREAM, id, 0).apply {
            data = Bundle().apply { putByteArray(K_FRAME, Cbor.encode(mapOf("method" to method, "path" to path, "body" to body))) }
        })
        return id
    }

    /** Stops a [stream]: no more callbacks for it. */
    fun cancel(id: Int) {
        if (streams.remove(id) == null) return
        post(Message.obtain(null, REST_CANCEL, id, 0))
    }

    fun subscribe(topic: String, l: Events) {
        val first = events[topic] == null
        events.getOrPut(topic) { ArrayList() }.add(l)
        if (first) post(Message.obtain(null, SUBSCRIBE).apply { data = Bundle().apply { putString(K_NAME, topic) } })
    }

    fun serve(cap: String, h: Commands) {
        served[cap] = h
        post(Message.obtain(null, SERVE).apply { data = Bundle().apply { putString(K_NAME, cap) } })
    }

    private fun result(id: Int, ok: Boolean, err: String?, data: Map<String, Any?>?) {
        post(Message.obtain(null, RESULT, id, 0).apply {
            this.data = Bundle().apply { putByteArray(K_FRAME, Cbor.encode(mapOf("ok" to ok, "err" to err, "data" to data))) }
        })
    }

    companion object {
        const val PACKAGE = "com.bompotis.etesian.companion"
        const val ACTION = "com.bompotis.etesian.companion.BRIDGE"
        const val PERMISSION = "com.bompotis.etesian.companion.permission.BRIDGE"
        /** A service an app declares (protected by [PERMISSION]) for Companion to bind while the phone is paired: the app
         *  is then kept running to serve its commands and follow its topics, and starts its [Companion] in onCreate. */
        const val CLIENT_ACTION = "com.bompotis.etesian.companion.CLIENT"
        // client -> service
        const val HELLO = 1; const val REQUEST = 2; const val SUBSCRIBE = 3; const val SERVE = 4; const val RESULT = 5; const val REST = 6
        const val REST_STREAM = 7; const val REST_CANCEL = 8
        // service -> client
        const val REPLY = 101; const val EVENT = 102; const val CMD = 103; const val STATE = 104
        const val STREAM_HEAD = 105; const val STREAM_DATA = 106; const val STREAM_END = 107
        const val K_FRAME = "frame"; const val K_NAME = "name"; const val K_ERR = "err"; const val K_ALLOWED = "allowed"; const val K_DATA = "data"
    }
}
