package com.bompotis.etesian.shield.ip

import java.math.BigInteger
import java.net.Inet4Address
import java.net.Inet6Address
import java.net.InetAddress

/** IPv4 or IPv6 addresses from [lo] to [hi], both included. Plain JVM: tested off the phone (shield/jvmtest). */
data class IpRange(val v6: Boolean, val lo: BigInteger, val hi: BigInteger) {
    /** "1.2.3.0/24" when it is a whole prefix, "1.2.3.4" for one address, else "a-b": what netd reads (ipblock, ipallow). */
    override fun toString(): String {
        if (lo == hi) return Ranges.text(v6, lo)
        val size = hi - lo + BigInteger.ONE
        if (size.bitCount() == 1 && lo.mod(size) == BigInteger.ZERO) return "${Ranges.text(v6, lo)}/${Ranges.bits(v6) - (size.bitLength() - 1)}"
        return "${Ranges.text(v6, lo)}-${Ranges.text(v6, hi)}"
    }

    operator fun contains(a: BigInteger) = a in lo..hi
}

object Ranges {
    fun bits(v6: Boolean) = if (v6) 128 else 32

    /** The addresses never blocked whatever a list says: this phone's own networks, its carrier's, loopback, multicast. */
    val NEVER: List<IpRange> by lazy {
        merge(listOf("0.0.0.0/8", "10.0.0.0/8", "100.64.0.0/10", "127.0.0.0/8", "169.254.0.0/16", "172.16.0.0/12",
            "192.0.0.0/24", "192.168.0.0/16", "198.18.0.0/15", "224.0.0.0/3",
            "::/127", "::ffff:0:0/96", "64:ff9b::/96", "fc00::/7", "fe80::/10", "ff00::/8").mapNotNull { parse(it) })
    }

    /** A numeric address (no name lookups: a name here would be a DNS request), or null. */
    fun address(s: String): Pair<Boolean, BigInteger>? {
        val t = s.trim()
        if (t.isEmpty() || t.length > 45) return null
        val v4 = Regex("^(\\d{1,3})\\.(\\d{1,3})\\.(\\d{1,3})\\.(\\d{1,3})$").matchEntire(t)
        if (v4 != null) {
            val parts = v4.groupValues.drop(1).map { it.toInt() }
            if (parts.any { it > 255 }) return null
            return false to parts.fold(BigInteger.ZERO) { acc, p -> acc.shiftLeft(8) + BigInteger.valueOf(p.toLong()) }
        }
        if (':' !in t || !Regex("^[0-9a-fA-F:.]+$").matches(t)) return null
        val a = runCatching { InetAddress.getByName(t) }.getOrNull() ?: return null  // literal only: checked above
        return when (a) {
            is Inet6Address -> true to BigInteger(1, a.address)
            is Inet4Address -> false to BigInteger(1, a.address)
            else -> null
        }
    }

    fun text(v6: Boolean, v: BigInteger): String {
        val bytes = ByteArray(if (v6) 16 else 4)
        val raw = v.toByteArray()
        for (i in raw.indices.reversed()) {
            val j = bytes.size - (raw.size - i)
            if (j >= 0) bytes[j] = raw[i]
        }
        if (!v6) return bytes.joinToString(".") { (it.toInt() and 0xff).toString() }
        val groups = (0 until 8).map { (((bytes[2 * it].toInt() and 0xff) shl 8) or (bytes[2 * it + 1].toInt() and 0xff)).toString(16) }
        return compact(groups)
    }

    /** RFC 5952: the longest run of two or more zero groups as "::". */
    private fun compact(groups: List<String>): String {
        var bestStart = -1; var bestLen = 0; var i = 0
        while (i < groups.size) {
            if (groups[i] == "0") {
                var j = i; while (j < groups.size && groups[j] == "0") j++
                if (j - i > bestLen && j - i > 1) { bestStart = i; bestLen = j - i }
                i = j
            } else i++
        }
        if (bestStart < 0) return groups.joinToString(":")
        val head = groups.subList(0, bestStart).joinToString(":")
        val tail = groups.subList(bestStart + bestLen, groups.size).joinToString(":")
        return "$head::$tail"
    }

    /**
     * One line of a list: "1.2.3.4", "1.2.3.0/24", "1.2.3.4-1.2.3.9", either family. Comments after '#' or ';' (FireHOL,
     * Spamhaus) and anything else are skipped (null).
     */
    fun parse(line: String): IpRange? {
        val l = line.substringBefore('#').substringBefore(';').trim()
        if (l.isEmpty()) return null
        val dash = l.indexOf('-')
        val slash = l.indexOf('/')
        return when {
            dash > 0 -> {
                val (v6a, a) = address(l.substring(0, dash)) ?: return null
                val (v6b, b) = address(l.substring(dash + 1)) ?: return null
                if (v6a != v6b || b < a) null else IpRange(v6a, a, b)
            }
            slash > 0 -> {
                val (v6, a) = address(l.substring(0, slash)) ?: return null
                val len = l.substring(slash + 1).toIntOrNull() ?: return null
                if (len !in 0..bits(v6)) return null
                val host = bits(v6) - len
                val mask = BigInteger.ONE.shiftLeft(host) - BigInteger.ONE
                val lo = a.andNot(mask)
                IpRange(v6, lo, lo.or(mask))
            }
            else -> address(l)?.let { (v6, a) -> IpRange(v6, a, a) }
        }
    }

    fun parseAll(text: String): List<IpRange> = text.lineSequence().mapNotNull { parse(it) }.toList()

    /** Sorted, overlapping and touching ranges joined; each family on its own, IPv4 first. */
    fun merge(r: List<IpRange>): List<IpRange> {
        val out = ArrayList<IpRange>()
        for (fam in listOf(false, true)) {
            val sorted = r.filter { it.v6 == fam }.sortedBy { it.lo }
            var cur: IpRange? = null
            for (x in sorted) {
                val c = cur
                cur = if (c != null && x.lo <= c.hi + BigInteger.ONE) IpRange(fam, c.lo, c.hi.max(x.hi)) else { c?.let { out += it }; x }
            }
            cur?.let { out += it }
        }
        return out
    }

    /** [r] less every address in [holes]. */
    fun subtract(r: List<IpRange>, holes: List<IpRange>): List<IpRange> {
        val h = merge(holes)
        val out = ArrayList<IpRange>()
        for (x in merge(r)) {
            var lo = x.lo
            var gone = false
            for (hole in h) {
                if (hole.v6 != x.v6 || hole.hi < lo || hole.lo > x.hi) continue
                if (hole.lo > lo) out += IpRange(x.v6, lo, hole.lo - BigInteger.ONE)
                if (hole.hi >= x.hi) { gone = true; break }
                lo = hole.hi + BigInteger.ONE
            }
            if (!gone) out += IpRange(x.v6, lo, x.hi)
        }
        return out
    }

    /** What netd blocks: every listed range less the allowed ones and [NEVER]. */
    fun blocked(listed: List<IpRange>, allowed: List<IpRange>): List<IpRange> = subtract(listed, allowed + NEVER)

    fun count(r: List<IpRange>): BigInteger = r.fold(BigInteger.ZERO) { a, x -> a + (x.hi - x.lo + BigInteger.ONE) }
}
