package com.bompotis.etesian.shield.ip

import java.io.Reader

/** Whether a site is in a list of names, one a line. Plain Kotlin, tested off the phone. */
object SiteLookup {
    private val NAME = Regex("[a-z0-9_-]+(\\.[a-z0-9_-]+)+")
    private val NUMBER = Regex("[0-9.]+")

    /** The site's own name and every name above it, but not the last part alone: a.b.example, b.example. Empty for a number or no name. */
    fun names(site: String): Set<String> {
        var n = site.trim().lowercase().substringBefore(':').removeSuffix(".")
        if (n.length > 253 || !NAME.matches(n) || NUMBER.matches(n)) return emptySet()
        val out = LinkedHashSet<String>()
        while ('.' in n) { out += n; n = n.substringAfter('.') }
        return out
    }

    /** The list is read through once and not kept in memory: questions are rare. A site below a listed one is meant as well. */
    fun has(list: Reader, names: Set<String>): Boolean =
        names.isNotEmpty() && list.buffered().useLines { lines -> lines.any { it.isNotEmpty() && it[0] != '#' && it.trim() in names } }
}
