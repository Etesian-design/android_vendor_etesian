package com.bompotis.etesian.companion.client

import java.io.ByteArrayOutputStream

/**
 * The CBOR subset Cloud Companion's frames use (its Go side is fxamacker/cbor): maps with string keys, arrays, text,
 * byte strings, integers, floats, booleans and null. Maps decode to [Map] of String, integers to [Long], floats to
 * [Double], byte strings to [ByteArray]. Tags are read through (their content is kept).
 */
object Cbor {
    class Error(msg: String) : Exception(msg)

    fun encode(v: Any?): ByteArray = ByteArrayOutputStream().also { write(it, v) }.toByteArray()

    private fun head(o: ByteArrayOutputStream, major: Int, n: Long) {
        val m = major shl 5
        when {
            n < 24 -> o.write(m or n.toInt())
            n < 0x100 -> { o.write(m or 24); o.write(n.toInt()) }
            n < 0x10000 -> { o.write(m or 25); for (s in 8 downTo 0 step 8) o.write((n shr s).toInt() and 0xFF) }
            n < 0x100000000L -> { o.write(m or 26); for (s in 24 downTo 0 step 8) o.write((n shr s).toInt() and 0xFF) }
            else -> { o.write(m or 27); for (s in 56 downTo 0 step 8) o.write((n ushr s).toInt() and 0xFF) }
        }
    }

    private fun write(o: ByteArrayOutputStream, v: Any?) {
        when (v) {
            null -> o.write(0xF6)
            is Boolean -> o.write(if (v) 0xF5 else 0xF4)
            is Int, is Long, is Short, is Byte -> {
                val n = (v as Number).toLong()
                if (n >= 0) head(o, 0, n) else head(o, 1, -1 - n)
            }
            is Float, is Double -> {
                o.write(0xFB)
                val b = java.lang.Double.doubleToLongBits((v as Number).toDouble())
                for (s in 56 downTo 0 step 8) o.write((b ushr s).toInt() and 0xFF)
            }
            is String -> { val b = v.toByteArray(Charsets.UTF_8); head(o, 3, b.size.toLong()); o.write(b) }
            is ByteArray -> { head(o, 2, v.size.toLong()); o.write(v) }
            is Map<*, *> -> {
                val e = v.entries.filter { it.value != null } // absent rather than null: the Go side's omitempty
                head(o, 5, e.size.toLong()); for ((k, x) in e) { write(o, k.toString()); write(o, x) }
            }
            is Collection<*> -> { head(o, 4, v.size.toLong()); for (x in v) write(o, x) }
            is Array<*> -> write(o, v.toList())
            else -> throw Error("cannot encode ${v.javaClass.name}")
        }
    }

    fun decode(b: ByteArray): Any? = Reader(b).read().also { }

    private class Reader(val b: ByteArray) {
        var i = 0
        fun byte(): Int { if (i >= b.size) throw Error("truncated"); return b[i++].toInt() and 0xFF }
        fun num(info: Int): Long = when {
            info < 24 -> info.toLong()
            info == 24 -> byte().toLong()
            info == 25 -> (byte().toLong() shl 8) or byte().toLong()
            info == 26 -> { var n = 0L; repeat(4) { n = (n shl 8) or byte().toLong() }; n }
            info == 27 -> { var n = 0L; repeat(8) { n = (n shl 8) or byte().toLong() }; n }
            else -> throw Error("indefinite lengths are not used")
        }
        fun bytes(n: Long): ByteArray {
            if (n < 0 || i + n > b.size) throw Error("truncated")
            return b.copyOfRange(i, (i + n).toInt()).also { i += n.toInt() }
        }
        fun read(): Any? {
            val h = byte(); val major = h shr 5; val info = h and 31
            return when (major) {
                0 -> num(info)
                1 -> -1 - num(info)
                2 -> bytes(num(info))
                3 -> String(bytes(num(info)), Charsets.UTF_8)
                4 -> { val n = num(info); List(n.toInt()) { read() } }
                5 -> { val n = num(info); LinkedHashMap<String, Any?>().also { m -> repeat(n.toInt()) { m[read().toString()] = read() } } }
                6 -> { num(info); read() }
                else -> when (info) {
                    20 -> false; 21 -> true; 22, 23 -> null
                    25 -> half(((byte() shl 8) or byte()))
                    26 -> { var n = 0; repeat(4) { n = (n shl 8) or byte() }; java.lang.Float.intBitsToFloat(n).toDouble() }
                    27 -> { var n = 0L; repeat(8) { n = (n shl 8) or byte().toLong() }; java.lang.Double.longBitsToDouble(n) }
                    else -> throw Error("simple value $info")
                }
            }
        }
        fun half(h: Int): Double {
            val e = (h shr 10) and 0x1F; val m = h and 0x3FF
            val v = when (e) { 0 -> m * Math.pow(2.0, -24.0); 31 -> if (m == 0) Double.POSITIVE_INFINITY else Double.NaN
                else -> (m + 1024) * Math.pow(2.0, e - 25.0) }
            return if (h and 0x8000 != 0) -v else v
        }
    }
}

/** Typed reads from a decoded frame. */
@Suppress("UNCHECKED_CAST")
class Frame(val m: Map<String, Any?>) {
    val t: String get() = str("t")
    fun str(k: String) = m[k] as? String ?: ""
    fun long(k: String) = (m[k] as? Number)?.toLong() ?: 0L
    fun int(k: String) = long(k).toInt()
    fun bool(k: String) = m[k] as? Boolean ?: false
    fun bytes(k: String) = m[k] as? ByteArray
    fun map(k: String) = m[k] as? Map<String, Any?> ?: emptyMap()
    fun list(k: String) = m[k] as? List<Any?> ?: emptyList()
    fun frames(k: String) = list(k).mapNotNull { (it as? Map<String, Any?>)?.let(::Frame) }
    fun strings(k: String) = list(k).mapNotNull { it as? String }
    override fun toString() = m.toString()

    companion object {
        fun of(b: ByteArray): Frame = Frame(Cbor.decode(b) as? Map<String, Any?> ?: throw Cbor.Error("not a map"))
    }
}
