package com.bompotis.etesian.companion

import android.content.Context
import org.json.JSONObject
import java.io.IOException
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.security.MessageDigest
import java.security.SecureRandom
import javax.crypto.Mac
import javax.crypto.spec.SecretKeySpec

/**
 * Cloud Companion's REST API as this phone (a paired device): each request signed with the device key, as the web app
 * signs them (X-Phe-Auth v2: good once, within a minute, for this method, path, query and body). Blocking: call it off the
 * main thread.
 */
object Rest {
    class Err(val code: Int, msg: String) : IOException(msg)

    private val rnd = SecureRandom()

    /** The server's HTTP address, from the one the phone paired with. */
    fun base(acc: Account): String = Account.wsUrl(acc.server).removeSuffix("/ws")
        .replaceFirst("wss://", "https://").replaceFirst("ws://", "http://")

    fun q(v: String): String = URLEncoder.encode(v, "UTF-8")

    private fun hex(b: ByteArray) = b.joinToString("") { "%02x".format(it) }

    private fun sign(acc: Account, method: String, target: String, bodyHash: String): String {
        val nonce = ByteArray(16).also(rnd::nextBytes)
        val pre = "v2.${acc.dev}.${System.currentTimeMillis() / 1000}.${hex(nonce)}.$bodyHash"
        val mac = Mac.getInstance("HmacSHA256").apply { init(SecretKeySpec(acc.key, "HmacSHA256")) }
        return pre + "." + hex(mac.doFinal("$pre.$method $target".toByteArray()))
    }

    /** A signed connection for [target] (path?query), not yet sent. [body] null: the body is a multipart upload. */
    fun open(ctx: Context, method: String, target: String, body: ByteArray? = ByteArray(0)): HttpURLConnection {
        val acc = Account.get(ctx) ?: throw Err(0, "This phone is not signed in to Cloud Companion")
        val c = URL(base(acc) + target).openConnection() as HttpURLConnection
        c.requestMethod = method
        c.connectTimeout = 15_000; c.readTimeout = 60_000
        c.setRequestProperty("X-Phe-Auth", sign(acc, method, target,
            if (body == null) "u" else hex(MessageDigest.getInstance("SHA-256").digest(body))))
        return c
    }

    /** Any call: the status and the body as text (an app's call through the bridge, Link.REST). */
    fun raw(ctx: Context, method: String, target: String, body: String?): Pair<Int, String> {
        val b = body?.toByteArray() ?: ByteArray(0)
        val c = open(ctx, method, target, b)
        try {
            if (body != null) {
                c.doOutput = true
                c.setRequestProperty("Content-Type", "application/json")
                c.outputStream.use { it.write(b) }
            }
            val code = c.responseCode
            return code to ((if (code < 400) c.inputStream else c.errorStream)?.use { it.readBytes().decodeToString() }.orEmpty())
        } finally { c.disconnect() }
    }

    /** A JSON call: the answer, or Err with the server's message. */
    fun json(ctx: Context, method: String, target: String, body: JSONObject? = null): JSONObject {
        val b = body?.toString()?.toByteArray() ?: ByteArray(0)
        val c = open(ctx, method, target, b)
        try {
            if (body != null) {
                c.doOutput = true
                c.setRequestProperty("Content-Type", "application/json")
                c.outputStream.use { it.write(b) }
            }
            return answer(c)
        } finally { c.disconnect() }
    }

    /** Uploads one file into the folder [dir] as [name] (replacing a file of that name). */
    fun upload(ctx: Context, dir: String, name: String, data: InputStream): JSONObject {
        val boundary = "phe" + hex(ByteArray(12).also(rnd::nextBytes))
        val c = open(ctx, "POST", "/phe/files/upload?path=" + q(dir), null)
        try {
            c.doOutput = true
            c.setChunkedStreamingMode(64 * 1024)
            c.setRequestProperty("Content-Type", "multipart/form-data; boundary=$boundary")
            c.outputStream.use { o ->
                val safe = name.replace("\"", "%22").replace("\r", "").replace("\n", "")
                o.write("--$boundary\r\nContent-Disposition: form-data; name=\"file\"; filename=\"$safe\"\r\nContent-Type: application/octet-stream\r\n\r\n".toByteArray())
                data.copyTo(o, 64 * 1024)
                o.write("\r\n--$boundary--\r\n".toByteArray())
            }
            return answer(c)
        } finally { c.disconnect() }
    }

    private fun answer(c: HttpURLConnection): JSONObject {
        val code = c.responseCode
        val text = (if (code < 400) c.inputStream else c.errorStream)?.use { it.readBytes().decodeToString() }.orEmpty()
        val j = runCatching { JSONObject(text) }.getOrDefault(JSONObject())
        if (code >= 300) throw Err(code, j.optString("error").ifEmpty { "Cloud Companion answered $code" })
        return j
    }
}
