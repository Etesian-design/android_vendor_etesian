package com.bompotis.etesian.companion

import java.io.BufferedInputStream
import java.io.DataInputStream
import java.io.IOException
import java.io.OutputStream
import java.net.InetSocketAddress
import java.net.Socket
import java.net.URI
import java.security.MessageDigest
import java.security.SecureRandom
import java.util.Base64
import javax.net.ssl.SSLSocketFactory

/**
 * A WebSocket client for Cloud Companion's /ws (RFC 6455, binary messages only): one CBOR frame per message. Reading is
 * blocking ([read]); writing may come from any thread ([send] is synchronised). Pings are answered here.
 */
class WebSocket private constructor(private val sock: Socket) {
    private val input = DataInputStream(BufferedInputStream(sock.getInputStream()))
    private val output: OutputStream = sock.getOutputStream()
    private val rnd = SecureRandom()

    companion object {
        const val MAX = 8 shl 20

        /** Opens [url] (ws:// or wss://, the path is /ws). Throws on any failure. */
        fun open(url: String, timeoutMs: Int = 15000): WebSocket {
            val u = URI(url)
            val tls = u.scheme == "wss"
            val port = if (u.port > 0) u.port else if (tls) 443 else 80
            val raw = Socket().apply { connect(InetSocketAddress(u.host, port), timeoutMs); soTimeout = timeoutMs; tcpNoDelay = true }
            val sock = if (tls) (SSLSocketFactory.getDefault() as SSLSocketFactory).createSocket(raw, u.host, port, true).also {
                (it as javax.net.ssl.SSLSocket).startHandshake()
            } else raw
            val ws = WebSocket(sock)
            ws.handshake(u)
            sock.soTimeout = 0
            return ws
        }
    }

    private fun handshake(u: URI) {
        val key = Base64.getEncoder().encodeToString(ByteArray(16).also(rnd::nextBytes))
        val host = if (u.port > 0) "${u.host}:${u.port}" else u.host
        val path = (u.rawPath ?: "").ifEmpty { "/" } + (u.rawQuery?.let { "?$it" } ?: "")
        output.write(("GET $path HTTP/1.1\r\nHost: $host\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n" +
            "Sec-WebSocket-Key: $key\r\nSec-WebSocket-Version: 13\r\nUser-Agent: EtesianCompanion\r\n\r\n").toByteArray())
        output.flush()
        val status = line()
        if (!status.startsWith("HTTP/1.1 101")) throw IOException("the server did not accept the connection ($status)")
        var accept = ""
        while (true) {
            val l = line()
            if (l.isEmpty()) break
            val i = l.indexOf(':')
            if (i > 0 && l.substring(0, i).trim().equals("Sec-WebSocket-Accept", true)) accept = l.substring(i + 1).trim()
        }
        val want = Base64.getEncoder().encodeToString(MessageDigest.getInstance("SHA-1")
            .digest((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").toByteArray()))
        if (accept != want) throw IOException("not a WebSocket server")
    }

    private fun line(): String {
        val sb = StringBuilder()
        while (true) {
            val c = input.read()
            if (c < 0) throw IOException("closed")
            if (c == '\n'.code) return sb.toString().trimEnd('\r')
            sb.append(c.toChar())
            if (sb.length > 8192) throw IOException("header too long")
        }
    }

    /** The next binary message; null when the server closed. */
    fun read(): ByteArray? {
        val msg = java.io.ByteArrayOutputStream()
        while (true) {
            val b0 = input.read()
            if (b0 < 0) return null
            val b1 = input.readUnsignedByte()
            val fin = b0 and 0x80 != 0
            val op = b0 and 0x0F
            var len = (b1 and 0x7F).toLong()
            if (len == 126L) len = input.readUnsignedShort().toLong() else if (len == 127L) len = input.readLong()
            if (len < 0 || len > MAX) throw IOException("message too large")
            val mask = if (b1 and 0x80 != 0) ByteArray(4).also { input.readFully(it) } else null
            val data = ByteArray(len.toInt()).also { input.readFully(it) }
            if (mask != null) for (i in data.indices) data[i] = (data[i].toInt() xor mask[i % 4].toInt()).toByte()
            when (op) {
                0x8 -> { runCatching { write(0x8, ByteArray(0)) }; return null }
                0x9 -> write(0xA, data)
                0xA -> {}
                0x0, 0x1, 0x2 -> {
                    msg.write(data)
                    if (msg.size() > MAX) throw IOException("message too large")
                    if (fin) return msg.toByteArray()
                }
            }
        }
    }

    fun send(data: ByteArray) = write(0x2, data)

    @Synchronized
    private fun write(op: Int, data: ByteArray) {
        val h = java.io.ByteArrayOutputStream()
        h.write(0x80 or op)
        val n = data.size
        when {
            n < 126 -> h.write(0x80 or n)
            n < 65536 -> { h.write(0x80 or 126); h.write(n shr 8); h.write(n and 0xFF) }
            else -> { h.write(0x80 or 127); for (s in 56 downTo 0 step 8) h.write(((n.toLong() ushr s) and 0xFF).toInt()) }
        }
        val mask = ByteArray(4).also(rnd::nextBytes)
        h.write(mask)
        val body = ByteArray(n) { (data[it].toInt() xor mask[it % 4].toInt()).toByte() }
        output.write(h.toByteArray()); output.write(body); output.flush()
    }

    fun close() {
        runCatching { write(0x8, byteArrayOf(0x03, 0xE8.toByte())) }
        runCatching { sock.close() }
    }
}
