package com.bompotis.etesian.shield.ip

import java.io.BufferedReader
import java.io.DataOutputStream
import java.io.File
import java.io.RandomAccessFile
import java.math.BigInteger
import java.nio.ByteBuffer
import java.nio.channels.FileChannel

/**
 * Where an address is, from DB-IP's free "IP to Country Lite" and "IP to ASN Lite" files (CC BY 4.0: "IP Geolocation by
 * DB-IP", https://db-ip.com, shown wherever the data is). The CSV ("start,end,CC" or "start,end,ASN,organisation") is
 * turned once into a compact file of sorted ranges, read through a memory map: nothing big stays in memory.
 *
 * File: "ETGEO1", IPv4 count, (start, end, name index) ints; IPv6 count, (start hi, lo, end hi, lo) longs + index;
 * name count, names (UTF). A name is a country code, or "AS<number> <organisation>".
 */
class GeoDb private constructor(private val buf: ByteBuffer, private val names: Array<String>, private val n4: Int,
                                private val off6: Int, private val n6: Int) {

    /** The name for [address] (a country code, or "AS13335 Cloudflare, Inc."), or null. */
    fun lookup(v6: Boolean, address: BigInteger): String? {
        var lo = 0; var hi = (if (v6) n6 else n4) - 1
        while (lo <= hi) {
            val mid = (lo + hi) ushr 1
            val (s, e) = if (v6) start6(mid) to end6(mid) else start4(mid) to end4(mid)
            when {
                address < s -> hi = mid - 1
                address > e -> lo = mid + 1
                else -> return names[if (v6) buf.getInt(off6 + 4 + mid * ROW6 + 32) else buf.getInt(HEADER + 4 + mid * ROW4 + 8)]
            }
        }
        return null
    }

    fun lookup(text: String): String? = Ranges.address(text)?.let { (v6, a) -> lookup(v6, a) }

    /** Every range whose name [wanted] accepts. */
    fun ranges(wanted: (String) -> Boolean): List<IpRange> {
        val ok = BooleanArray(names.size) { wanted(names[it]) }
        val out = ArrayList<IpRange>()
        for (i in 0 until n4) if (ok[buf.getInt(HEADER + 4 + i * ROW4 + 8)]) out += IpRange(false, start4(i), end4(i))
        for (i in 0 until n6) if (ok[buf.getInt(off6 + 4 + i * ROW6 + 32)]) out += IpRange(true, start6(i), end6(i))
        return Ranges.merge(out)
    }

    /** The names (deduplicated) containing [query], case ignored; for ASN search. */
    fun search(query: String, limit: Int = 50): List<String> {
        val q = query.trim().lowercase()
        if (q.isEmpty()) return emptyList()
        return names.asSequence().filter { it.lowercase().contains(q) }.distinct().take(limit).toList()
    }

    private fun start4(i: Int) = BigInteger.valueOf(buf.getInt(HEADER + 4 + i * ROW4).toLong() and 0xffffffffL)
    private fun end4(i: Int) = BigInteger.valueOf(buf.getInt(HEADER + 4 + i * ROW4 + 4).toLong() and 0xffffffffL)
    private fun start6(i: Int) = u128(buf.getLong(off6 + 4 + i * ROW6), buf.getLong(off6 + 4 + i * ROW6 + 8))
    private fun end6(i: Int) = u128(buf.getLong(off6 + 4 + i * ROW6 + 16), buf.getLong(off6 + 4 + i * ROW6 + 24))

    companion object {
        private val MAGIC = "ETGEO1".toByteArray()
        private const val HEADER = 6
        private const val ROW4 = 12
        private const val ROW6 = 36
        private val TWO64 = BigInteger.ONE.shiftLeft(64)

        private fun u128(hi: Long, lo: Long): BigInteger {
            fun u(v: Long) = if (v >= 0) BigInteger.valueOf(v) else BigInteger.valueOf(v) + TWO64
            return u(hi).shiftLeft(64) + u(lo)
        }

        private fun read(buf: ByteBuffer, at: Int, into: ByteArray) {
            val d = buf.duplicate(); d.position(at); d.get(into)
        }

        fun open(f: File): GeoDb? = runCatching {
            RandomAccessFile(f, "r").use { raf ->
                val buf = raf.channel.map(FileChannel.MapMode.READ_ONLY, 0, raf.length())
                val magic = ByteArray(HEADER); read(buf, 0, magic)
                if (!magic.contentEquals(MAGIC)) return null
                val n4 = buf.getInt(HEADER)
                val off6 = HEADER + 4 + n4 * ROW4
                val n6 = buf.getInt(off6)
                var p = off6 + 4 + n6 * ROW6
                val count = buf.getInt(p); p += 4
                val names = Array(count) {
                    val len = buf.getShort(p).toInt() and 0xffff; p += 2
                    val b = ByteArray(len); read(buf, p, b); p += len
                    String(b, Charsets.UTF_8)
                }
                GeoDb(buf, names, n4, off6, n6)
            }
        }.getOrNull()

        /** One CSV line's fields: commas inside quotes (organisation names) kept. */
        internal fun fields(line: String): List<String> {
            val out = ArrayList<String>(); val cur = StringBuilder(); var quoted = false
            for (c in line) when {
                c == '"' -> quoted = !quoted
                c == ',' && !quoted -> { out += cur.toString(); cur.setLength(0) }
                else -> cur.append(c)
            }
            out += cur.toString()
            return out
        }

        /** Builds [to] from DB-IP CSV lines (either file); the old file stays until the new one is complete. */
        fun build(csv: BufferedReader, to: File): Int {
            val names = LinkedHashMap<String, Int>()
            val t4 = File(to.path + ".v4"); val t6 = File(to.path + ".v6")
            var n4 = 0; var n6 = 0
            DataOutputStream(t4.outputStream().buffered()).use { o4 ->
                DataOutputStream(t6.outputStream().buffered()).use { o6 ->
                    csv.lineSequence().forEach { line ->
                        val f = fields(line)
                        if (f.size < 3) return@forEach
                        val name = if (f.size >= 4) "AS${f[2].trim()} ${f[3].trim()}".trim() else f[2].trim()
                        if (name.isEmpty() || name == "ZZ") return@forEach
                        val (v6a, a) = Ranges.address(f[0]) ?: return@forEach
                        val (v6b, b) = Ranges.address(f[1]) ?: return@forEach
                        if (v6a != v6b) return@forEach
                        val idx = names.getOrPut(name) { names.size }
                        if (!v6a) { o4.writeInt(a.toInt()); o4.writeInt(b.toInt()); o4.writeInt(idx); n4++ }
                        else {
                            o6.writeLong(a.shiftRight(64).toLong()); o6.writeLong(a.toLong())
                            o6.writeLong(b.shiftRight(64).toLong()); o6.writeLong(b.toLong()); o6.writeInt(idx); n6++
                        }
                    }
                }
            }
            val tmp = File(to.path + ".new")
            DataOutputStream(tmp.outputStream().buffered()).use { o ->
                o.write(MAGIC)
                o.writeInt(n4); t4.inputStream().use { it.copyTo(o) }
                o.writeInt(n6); t6.inputStream().use { it.copyTo(o) }
                o.writeInt(names.size)
                for (n in names.keys) {
                    val b = n.toByteArray(Charsets.UTF_8).let { if (it.size > 0xffff) it.copyOf(0xffff) else it }
                    o.writeShort(b.size); o.write(b)
                }
            }
            t4.delete(); t6.delete()
            if (!tmp.renameTo(to)) { tmp.delete(); throw java.io.IOException("can't write $to") }
            return n4 + n6
        }
    }
}
