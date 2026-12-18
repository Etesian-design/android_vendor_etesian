import com.bompotis.etesian.shield.ip.GeoDb
import com.bompotis.etesian.shield.ip.IpChoices
import com.bompotis.etesian.shield.ip.IpLog
import com.bompotis.etesian.shield.ip.Ranges
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class IpTest {
    private fun all(vararg l: String) = l.mapNotNull { Ranges.parse(it) }

    @Test fun parsesListLines() {
        assertEquals("1.2.3.0/24", Ranges.parse("1.2.3.7/24")!!.toString())
        assertEquals("1.2.3.4", Ranges.parse(" 1.2.3.4 # host")!!.toString())
        assertEquals("1.2.3.4-1.2.3.9", Ranges.parse("1.2.3.4-1.2.3.9")!!.toString())
        assertEquals("5.0.0.0/8", Ranges.parse("5.0.0.0/8 ; SBL1")!!.toString())  // Spamhaus
        assertEquals("2001:db8::/32", Ranges.parse("2001:DB8::/32")!!.toString())
        assertEquals("2a00::1-2a00::ff", Ranges.parse("2a00::1-2a00::ff")!!.toString())
        for (bad in listOf("", "# c", "example.com", "1.2.3.256", "1.2.3.0/33", "1.2.3.9-1.2.3.4", "1.2.3.4-::1", "::1/129"))
            assertNull(bad, Ranges.parse(bad))
    }

    @Test fun neverLooksUpNames() {
        assertNull(Ranges.address("localhost")); assertNull(Ranges.address("example.com")); assertNull(Ranges.address("a:b:c"))
    }

    @Test fun mergesAndSubtracts() {
        assertEquals(listOf("1.0.0.0/23"), Ranges.merge(all("1.0.0.0/24", "1.0.1.0/24")).map { it.toString() })
        assertEquals(listOf("1.0.0.0/24", "2001:db8::/32"), Ranges.merge(all("2001:db8::/32", "1.0.0.0/24", "1.0.0.5")).map { it.toString() })
        assertEquals(listOf("1.0.0.0/25", "1.0.0.192/26"),
            Ranges.subtract(all("1.0.0.0/24"), all("1.0.0.128/26")).map { it.toString() })
        assertTrue(Ranges.subtract(all("1.0.0.0/24"), all("0.0.0.0/0")).isEmpty())
    }

    @Test fun neverBlocksPrivateOrCarrierAddresses() {
        // FireHOL level1 lists these for routers' internet side; on a phone they are its own network and its carrier's.
        val firehol = all("0.0.0.0/8", "10.0.0.0/8", "100.64.0.0/10", "192.168.0.0/16", "224.0.0.0/3", "1.10.16.0/20", "fe80::/10")
        assertEquals(listOf("1.10.16.0/20"), Ranges.blocked(firehol, emptyList()).map { it.toString() })
        assertEquals(listOf("1.10.16.0/21"), Ranges.blocked(firehol, all("1.10.24.0/21")).map { it.toString() })
    }

    @Test fun geoDbFindsAndLists() {
        val csv = """
            0.0.0.0,0.255.255.255,ZZ
            1.0.0.0,1.0.0.255,AU
            1.0.1.0,1.0.3.255,CN
            5.0.0.0,5.0.0.255,CN
            2001:200::,2001:200:ffff:ffff:ffff:ffff:ffff:ffff,JP
            2c0f:fff0::,2c0f:fff0:ffff:ffff:ffff:ffff:ffff:ffff,NG
        """.trimIndent()
        val f = File.createTempFile("geo", ".bin")
        assertEquals(5, GeoDb.build(csv.reader().buffered(), f))
        val db = GeoDb.open(f)!!
        assertEquals("CN", db.lookup("1.0.2.9")); assertEquals("AU", db.lookup("1.0.0.1")); assertNull(db.lookup("0.1.2.3"))
        assertEquals("JP", db.lookup("2001:200::5")); assertEquals("NG", db.lookup("2c0f:fff0::1")); assertNull(db.lookup("2001:db8::1"))
        assertEquals(listOf("1.0.1.0-1.0.3.255", "5.0.0.0/24"), db.ranges { it == "CN" }.map { it.toString() })
        f.delete()
    }

    @Test fun asnDbKeepsQuotedNames() {
        val csv = "1.1.1.0,1.1.1.255,13335,\"Cloudflare, Inc.\"\n8.8.8.0,8.8.8.255,15169,Google LLC\n"
        val f = File.createTempFile("asn", ".bin")
        GeoDb.build(csv.reader().buffered(), f)
        val db = GeoDb.open(f)!!
        assertEquals("AS13335 Cloudflare, Inc.", db.lookup("1.1.1.1"))
        assertEquals(listOf("AS15169 Google LLC"), db.search("google"))
        assertEquals(listOf("8.8.8.0/24"), db.ranges { it.startsWith("AS15169 ") }.map { it.toString() })
        f.delete()
    }

    @Test fun readsTheLog() {
        val log = IpLog.parse("o 10123 1.0.1.1 6 443 3 1700000000\ni 0 203.0.113.5 6 22 1 1700000100\nbad line\no 10123 nope 6 1 1 1\n")
        assertEquals(2, log.size)
        assertTrue(log[0].incoming); assertEquals("TCP", log[0].protocolName); assertEquals(1700000100000L, log[0].last)
        assertEquals(listOf(10123 to 3L), IpLog.top(log.filter { !it.incoming }, { it.uid }))
        assertEquals(1, IpLog.search(log, "203.0") { "" }.size)
        assertEquals(1, IpLog.search(log, "china") { if (it.address == "1.0.1.1") "China" else "" }.size)
    }

    @Test fun homeWifiIsLighter() {
        val c = IpChoices(on = true, lists = true, incoming = true, listsAtHome = true, incomingAtHome = false)
        assertEquals("out=1\nin=1\nunsolicited=1\n", c.conf(atHome = false, anythingListed = true))
        assertEquals("out=1\nin=1\n", c.conf(atHome = true, anythingListed = true))
        assertEquals("unsolicited=1\n", c.conf(atHome = false, anythingListed = false))
        assertEquals("", c.copy(on = false).conf(false, true))
        assertEquals("", IpChoices().conf(false, true))  // off by default
    }
}
