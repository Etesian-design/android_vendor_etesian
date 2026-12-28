import com.bompotis.etesian.shield.ip.SiteLookup
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class SiteLookupTest {
    private val list = "# Title: a list\n#\nevil.example\nbad.shared.example\r\n"
    private fun has(site: String) = SiteLookup.has(list.reader(), SiteLookup.names(site))

    @Test fun aListedSiteAndThoseBelowIt() {
        assertTrue(has("evil.example")); assertTrue(has("www.EVIL.example.")); assertTrue(has("evil.example:8443")); assertTrue(has("a.b.bad.shared.example"))
    }

    @Test fun notItsNeighbours() {
        for (s in listOf("shared.example", "notevil.example", "evil.example.com", "example", "", "good.example")) assertFalse(s, has(s))
    }

    @Test fun whatIsNoNameIsNotLookedUp() {
        for (s in listOf("192.0.2.1", "[2001:db8::1]", "a b.example", "# Title: a list", "x".repeat(300) + ".example")) assertEquals(s, emptySet<String>(), SiteLookup.names(s))
    }
}
