package com.bompotis.etesian.shield.ip

/**
 * What netd blocked lately (/data/misc/etesian_dns/iplog): "<o|i> <uid> <address> <protocol> <port> <count> <last>"
 * a line. Out: an app's connection to a listed address; in: a connection to the phone from outside (uid 0).
 */
object IpLog {
    data class Entry(val incoming: Boolean, val uid: Int, val address: String, val protocol: Int, val port: Int,
                     val count: Long, val last: Long) {
        val protocolName get() = when (protocol) { 6 -> "TCP"; 17 -> "UDP"; 1, 58 -> "ICMP"; else -> "IP $protocol" }
    }

    fun parse(text: String): List<Entry> = text.lineSequence().mapNotNull { l ->
        val p = l.trim().split(' ')
        if (p.size != 7 || (p[0] != "o" && p[0] != "i")) return@mapNotNull null
        val uid = p[1].toIntOrNull() ?: return@mapNotNull null
        if (Ranges.address(p[2]) == null) return@mapNotNull null
        Entry(p[0] == "i", uid % 100000, p[2], p[3].toIntOrNull() ?: 0, p[4].toIntOrNull() ?: 0,
            p[5].toLongOrNull() ?: 0, (p[6].toLongOrNull() ?: 0) * 1000)
    }.sortedByDescending { it.last }.toList()

    /** Counts per key, biggest first. */
    fun <K> top(entries: List<Entry>, key: (Entry) -> K?, limit: Int = 5): List<Pair<K, Long>> =
        entries.mapNotNull { e -> key(e)?.let { it to e.count } }.groupBy({ it.first }, { it.second })
            .mapValues { it.value.sum() }.entries.sortedByDescending { it.value }.take(limit).map { it.key to it.value }

    /**
     * Entries matching [query] in the address, the app's name, the country or the network ([describe] gives the
     * last three for an entry). Empty query: all.
     */
    fun search(entries: List<Entry>, query: String, describe: (Entry) -> String): List<Entry> {
        val q = query.trim().lowercase()
        if (q.isEmpty()) return entries
        return entries.filter { it.address.lowercase().contains(q) || describe(it).lowercase().contains(q) || it.port.toString() == q }
    }
}

/**
 * Which parts of IP protection apply on the network the phone is on now: home Wi-Fi can be lighter (an incoming
 * connection there is usually the user's own device), everything applies on mobile data and other Wi-Fi.
 */
data class IpChoices(
    val on: Boolean = false,
    val lists: Boolean = true,          // blocklists, countries, networks, the user's own (out and in)
    val incoming: Boolean = false,      // unsolicited incoming connections
    val listsAtHome: Boolean = true,
    val incomingAtHome: Boolean = false,
) {
    /** The ipconf netd reads: "out=1", "in=1", "unsolicited=1" lines; empty when nothing applies. */
    fun conf(atHome: Boolean, anythingListed: Boolean): String {
        if (!on) return ""
        val lists = lists && anythingListed && (!atHome || listsAtHome)
        val incoming = incoming && (!atHome || incomingAtHome)
        return buildString {
            if (lists) append("out=1\nin=1\n")
            if (incoming) append("unsolicited=1\n")
        }
    }
}
