package com.bompotis.etesian.companion

import android.accounts.Account as AndroidAccount
import android.accounts.AccountManager
import android.app.Service
import android.content.AbstractThreadedSyncAdapter
import android.content.ContentProviderClient
import android.content.ContentProviderOperation
import android.content.ContentResolver
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.SyncResult
import android.net.Uri
import android.os.Bundle
import android.os.IBinder
import android.provider.CalendarContract
import android.provider.CalendarContract.Calendars
import android.provider.CalendarContract.Events
import android.provider.ContactsContract
import android.provider.ContactsContract.CommonDataKinds.Email
import android.provider.ContactsContract.CommonDataKinds.Note
import android.provider.ContactsContract.CommonDataKinds.Organization
import android.provider.ContactsContract.CommonDataKinds.Phone
import android.provider.ContactsContract.CommonDataKinds.StructuredName
import android.provider.ContactsContract.Data
import android.provider.ContactsContract.RawContacts
import android.util.Log
import com.bompotis.etesian.companion.client.Frame
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * The address book and calendar on Cloud Companion (its hub, `hub` frames), kept in step with the phone's Contacts and
 * Calendar under the Cloud Companion account, both ways: what changes on either side reaches the other. Each runs as
 * Android's sync adapter for the account, so Contacts and Calendar edit it as any account's, and only while its switch
 * ("Contacts", "Calendar") is on in the account settings; switched off, its copy leaves the phone.
 *
 * The server tells the phone of a change made elsewhere (event contacts/changed, calendar/changed); the phone syncs
 * then, when it connects, when something is edited here, and every few hours. Where both sides changed the same item,
 * the server's version wins (the hub refuses the stale edit) and the phone shows it.
 */
object Pim {
    private const val TAG = "EtesianCompanion"
    const val CONTACTS = ContactsContract.AUTHORITY
    const val CALENDAR = CalendarContract.AUTHORITY
    private val KINDS = mapOf("contacts" to CONTACTS, "calendar" to CALENDAR)

    fun account(ctx: Context): AndroidAccount? = AccountManager.get(ctx).getAccountsByType(Authenticator.TYPE).firstOrNull()

    /** Each switch decides whether its sync runs; turned off, the phone's copy goes. Called whenever the grants are announced. */
    fun apply(ctx: Context, online: Boolean) {
        val acc = account(ctx) ?: return
        for ((topic, auth) in KINDS) {
            val on = Grants.allowed(ctx, topic)
            val was = ContentResolver.getIsSyncable(acc, auth) > 0
            if (on) {
                if (!was) {
                    ContentResolver.setIsSyncable(acc, auth, 1)
                    ContentResolver.setSyncAutomatically(acc, auth, true)
                    ContentResolver.addPeriodicSync(acc, auth, Bundle.EMPTY, 6 * 3600L)
                }
                if (online) request(acc, auth)
            } else {
                if (was || ContentResolver.getSyncAutomatically(acc, auth)) {
                    ContentResolver.cancelSync(acc, auth)
                    ContentResolver.setSyncAutomatically(acc, auth, false)
                    ContentResolver.removePeriodicSync(acc, auth, Bundle.EMPTY)
                    ContentResolver.setIsSyncable(acc, auth, 0)
                }
                Thread { runCatching { wipe(ctx, acc, auth) }.onFailure { Log.w(TAG, "wipe $topic", it) } }.start()
            }
        }
    }

    /** Changed on another device: fetch it. */
    fun changed(ctx: Context, topic: String) {
        val auth = KINDS[topic] ?: return
        val acc = account(ctx) ?: return
        if (Grants.allowed(ctx, topic)) request(acc, auth)
    }

    private fun request(acc: AndroidAccount, auth: String) = ContentResolver.requestSync(acc, auth, Bundle().apply {
        putBoolean(ContentResolver.SYNC_EXTRAS_MANUAL, true)
        putBoolean(ContentResolver.SYNC_EXTRAS_EXPEDITED, true)
    })

    private fun wipe(ctx: Context, acc: AndroidAccount, auth: String) {
        val cr = ctx.contentResolver
        if (auth == CONTACTS) {
            cr.delete(asSync(RawContacts.CONTENT_URI, acc), null, null)
        } else {
            cr.delete(asSync(Calendars.CONTENT_URI, acc), "${Calendars.ACCOUNT_NAME}=? AND ${Calendars.ACCOUNT_TYPE}=?", arrayOf(acc.name, acc.type))
        }
    }

    private fun asSync(u: Uri, acc: AndroidAccount): Uri = u.buildUpon()
        .appendQueryParameter(ContactsContract.CALLER_IS_SYNCADAPTER, "true") // the same name in CalendarContract
        .appendQueryParameter(RawContacts.ACCOUNT_NAME, acc.name)
        .appendQueryParameter(RawContacts.ACCOUNT_TYPE, acc.type).build()

    /** One hub request, waited for (sync adapters run on their own thread). */
    private class HubError(msg: String) : Exception(msg)
    private fun hub(op: String, vararg kv: Pair<String, Any?>): Frame {
        val latch = CountDownLatch(1)
        var res: Frame? = null
        var err: String? = null
        Link.ask(mapOf("t" to "hub", "op" to op) + kv.filter { it.second != null }, "hubres") { f, e -> res = f; err = e; latch.countDown() }
        if (!latch.await(30, TimeUnit.SECONDS)) throw HubError("no answer from Cloud Companion")
        err?.let { throw HubError(it) }
        return res ?: throw HubError("no answer")
    }

    private fun gone(e: HubError) = e.message.orEmpty().contains("404")

    // ---- contacts ----

    fun syncContacts(ctx: Context, acc: AndroidAccount, p: ContentProviderClient, sr: SyncResult) {
        if (!Grants.allowed(ctx, "contacts") || !Link.online) return
        val raw = asSync(RawContacts.CONTENT_URI, acc)
        class Local(val id: Long, val href: String?, val etag: String?, val dirty: Boolean, val deleted: Boolean)
        fun locals() = p.query(raw, arrayOf(RawContacts._ID, RawContacts.SOURCE_ID, RawContacts.SYNC1, RawContacts.DIRTY, RawContacts.DELETED),
            null, null, null)!!.use { c ->
            buildList { while (c.moveToNext()) add(Local(c.getLong(0), c.getString(1), c.getString(2), c.getInt(3) != 0, c.getInt(4) != 0)) }
        }
        // what changed here goes up first
        for (l in locals()) {
            val one = ContentUris.withAppendedId(raw, l.id)
            try {
                if (l.deleted) {
                    if (l.href != null) try { hub("contacts.delete", "href" to l.href, "etag" to l.etag) } catch (e: HubError) { if (!gone(e)) throw e }
                    p.delete(one, null, null); sr.stats.numDeletes++
                } else if (l.dirty) {
                    val c = readContact(p, l.id) + mapOf("href" to l.href, "etag" to l.etag).filterValues { it != null }
                    val saved = hub("contacts.save", "contact" to c).map("contact")
                    p.update(one, ContentValues().apply {
                        put(RawContacts.SOURCE_ID, saved["href"] as? String); put(RawContacts.SYNC1, saved["etag"] as? String); put(RawContacts.DIRTY, 0)
                    }, null, null)
                    sr.stats.numUpdates++
                }
            } catch (e: HubError) {
                Log.w(TAG, "contacts: ${e.message}")
                // refused (changed elsewhere first): the server's version is fetched below and shown
                if (l.href != null) p.update(one, ContentValues().apply { put(RawContacts.DIRTY, 0); putNull(RawContacts.SYNC1) }, null, null)
                else sr.stats.numIoExceptions++
            }
        }
        // then the server's
        val server = hub("contacts.list").frames("contacts").associateBy { it.str("href") }
        val mine = locals().filter { !it.deleted }.associateBy { it.href }
        for ((href, c) in server) {
            val l = mine[href]
            if (l == null) { insertContact(p, raw, acc, c); sr.stats.numInserts++ }
            else if (l.etag != c.str("etag")) { writeContact(p, l.id, c); sr.stats.numUpdates++ }
        }
        for (l in mine.values) if (l.href != null && l.href !in server && !l.dirty) {
            p.delete(ContentUris.withAppendedId(raw, l.id), null, null); sr.stats.numDeletes++
        }
    }

    private fun readContact(p: ContentProviderClient, id: Long): Map<String, Any?> {
        val m = HashMap<String, Any?>()
        val phones = ArrayList<Map<String, String>>(); val emails = ArrayList<Map<String, String>>()
        p.query(Data.CONTENT_URI, arrayOf(Data.MIMETYPE, Data.DATA1, Data.DATA2, Data.DATA3, Data.DATA5),
            "${Data.RAW_CONTACT_ID}=?", arrayOf(id.toString()), null)!!.use { c ->
            while (c.moveToNext()) {
                val v = c.getString(1).orEmpty()
                when (c.getString(0)) {
                    StructuredName.CONTENT_ITEM_TYPE -> { m["name"] = v; m["given"] = c.getString(2).orEmpty(); m["family"] = c.getString(3).orEmpty() }
                    Phone.CONTENT_ITEM_TYPE -> if (v.isNotBlank()) phones += mapOf("type" to phoneLabel(c.getInt(2)), "value" to v)
                    Email.CONTENT_ITEM_TYPE -> if (v.isNotBlank()) emails += mapOf("type" to emailLabel(c.getInt(2)), "value" to v)
                    Organization.CONTENT_ITEM_TYPE -> m["org"] = v
                    Note.CONTENT_ITEM_TYPE -> m["note"] = v
                }
            }
        }
        if ((m["name"] as? String).isNullOrBlank()) m["name"] = listOf(m["given"], m["family"]).filterIsInstance<String>().filter { it.isNotBlank() }.joinToString(" ")
        m["phones"] = phones; m["emails"] = emails
        return m
    }

    private fun insertContact(p: ContentProviderClient, raw: Uri, acc: AndroidAccount, c: Frame) {
        val ops = arrayListOf(ContentProviderOperation.newInsert(raw)
            .withValue(RawContacts.ACCOUNT_NAME, acc.name).withValue(RawContacts.ACCOUNT_TYPE, acc.type)
            .withValue(RawContacts.SOURCE_ID, c.str("href")).withValue(RawContacts.SYNC1, c.str("etag")).build())
        ops += dataOps(c) { it.withValueBackReference(Data.RAW_CONTACT_ID, 0) }
        p.applyBatch(ops)
    }

    private fun writeContact(p: ContentProviderClient, id: Long, c: Frame) {
        val sync = { u: Uri -> u.buildUpon().appendQueryParameter(ContactsContract.CALLER_IS_SYNCADAPTER, "true").build() }
        val ops = arrayListOf(
            ContentProviderOperation.newDelete(sync(Data.CONTENT_URI)).withSelection("${Data.RAW_CONTACT_ID}=? AND ${Data.MIMETYPE} IN (?,?,?,?,?)",
                arrayOf(id.toString(), StructuredName.CONTENT_ITEM_TYPE, Phone.CONTENT_ITEM_TYPE, Email.CONTENT_ITEM_TYPE,
                    Organization.CONTENT_ITEM_TYPE, Note.CONTENT_ITEM_TYPE)).build(),
            ContentProviderOperation.newUpdate(sync(ContentUris.withAppendedId(RawContacts.CONTENT_URI, id)))
                .withValue(RawContacts.SYNC1, c.str("etag")).withValue(RawContacts.DIRTY, 0).build())
        ops += dataOps(c) { it.withValue(Data.RAW_CONTACT_ID, id) }
        p.applyBatch(ops)
    }

    private fun dataOps(c: Frame, to: (ContentProviderOperation.Builder) -> ContentProviderOperation.Builder): List<ContentProviderOperation> {
        val dataUri = Data.CONTENT_URI.buildUpon().appendQueryParameter(ContactsContract.CALLER_IS_SYNCADAPTER, "true").build()
        fun row(mime: String, vararg kv: Pair<String, Any?>) =
            to(ContentProviderOperation.newInsert(dataUri)).withValue(Data.MIMETYPE, mime).apply { kv.forEach { (k, v) -> withValue(k, v) } }.build()
        val out = ArrayList<ContentProviderOperation>()
        out += row(StructuredName.CONTENT_ITEM_TYPE, StructuredName.DISPLAY_NAME to c.str("name").ifEmpty { null },
            StructuredName.GIVEN_NAME to c.str("given").ifEmpty { null }, StructuredName.FAMILY_NAME to c.str("family").ifEmpty { null })
        c.frames("phones").forEach { out += row(Phone.CONTENT_ITEM_TYPE, Phone.NUMBER to it.str("value"), Phone.TYPE to phoneType(it.str("type"))) }
        c.frames("emails").forEach { out += row(Email.CONTENT_ITEM_TYPE, Email.ADDRESS to it.str("value"), Email.TYPE to emailType(it.str("type"))) }
        if (c.str("org").isNotEmpty()) out += row(Organization.CONTENT_ITEM_TYPE, Organization.COMPANY to c.str("org"))
        if (c.str("note").isNotEmpty()) out += row(Note.CONTENT_ITEM_TYPE, Note.NOTE to c.str("note"))
        return out
    }

    /** vCard TYPE (lower case, maybe several: "cell,pref") to Android's kinds and back. */
    fun phoneType(t: String) = t.split(',').let { ts ->
        when {
            ts.any { it == "cell" || it == "mobile" } -> Phone.TYPE_MOBILE
            "fax" in ts -> if ("home" in ts) Phone.TYPE_FAX_HOME else Phone.TYPE_FAX_WORK
            "pager" in ts -> Phone.TYPE_PAGER
            "home" in ts -> Phone.TYPE_HOME
            "work" in ts -> Phone.TYPE_WORK
            "main" in ts -> Phone.TYPE_MAIN
            else -> Phone.TYPE_OTHER
        }
    }

    fun phoneLabel(t: Int) = when (t) {
        Phone.TYPE_MOBILE -> "cell"; Phone.TYPE_HOME -> "home"; Phone.TYPE_WORK -> "work"; Phone.TYPE_MAIN -> "main"
        Phone.TYPE_PAGER -> "pager"; Phone.TYPE_FAX_HOME -> "home,fax"; Phone.TYPE_FAX_WORK -> "work,fax"; else -> ""
    }

    fun emailType(t: String) = t.split(',').let { ts ->
        when { "home" in ts -> Email.TYPE_HOME; "work" in ts -> Email.TYPE_WORK; else -> Email.TYPE_OTHER }
    }

    fun emailLabel(t: Int) = when (t) { Email.TYPE_HOME -> "home"; Email.TYPE_WORK -> "work"; else -> "" }

    // ---- calendar ----

    private const val NAME = "Cloud Companion"

    fun syncCalendar(ctx: Context, acc: AndroidAccount, p: ContentProviderClient, sr: SyncResult) {
        if (!Grants.allowed(ctx, "calendar") || !Link.online) return
        val cal = calendar(p, acc)
        val events = asSync(Events.CONTENT_URI, acc)
        val today = LocalDate.now()
        val from = today.minusDays(365); val to = today.plusYears(3)
        val lo = from.atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli(); val hi = to.atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli()
        class Local(val id: Long, val href: String?, val etag: String?, val dirty: Boolean, val deleted: Boolean, val start: Long)
        fun locals() = p.query(events, arrayOf(Events._ID, Events._SYNC_ID, Events.SYNC_DATA1, Events.DIRTY, Events.DELETED, Events.DTSTART),
            "${Events.CALENDAR_ID}=?", arrayOf(cal.toString()), null)!!.use { c ->
            buildList { while (c.moveToNext()) add(Local(c.getLong(0), c.getString(1), c.getString(2), c.getInt(3) != 0, c.getInt(4) != 0, c.getLong(5))) }
        }
        for (l in locals()) {
            val one = ContentUris.withAppendedId(events, l.id)
            try {
                if (l.deleted) {
                    if (l.href != null) try { hub("events.delete", "href" to l.href, "etag" to l.etag) } catch (e: HubError) { if (!gone(e)) throw e }
                    p.delete(one, null, null); sr.stats.numDeletes++
                } else if (l.dirty) {
                    val e = readEvent(p, l.id) + mapOf("href" to l.href, "etag" to l.etag).filterValues { it != null }
                    val saved = hub("events.save", "event" to e).map("event")
                    p.update(one, ContentValues().apply {
                        put(Events._SYNC_ID, saved["href"] as? String); put(Events.SYNC_DATA1, saved["etag"] as? String); put(Events.DIRTY, 0)
                    }, null, null)
                    sr.stats.numUpdates++
                }
            } catch (e: HubError) {
                Log.w(TAG, "calendar: ${e.message}")
                if (l.href != null) p.update(one, ContentValues().apply { put(Events.DIRTY, 0); putNull(Events.SYNC_DATA1) }, null, null)
                else sr.stats.numIoExceptions++
            }
        }
        val server = hub("events.list", "from" to from.toString(), "to" to to.toString()).frames("events").associateBy { it.str("href") }
        val mine = locals().filter { !it.deleted }.associateBy { it.href }
        for ((href, e) in server) {
            val l = mine[href]
            val v = eventValues(e) ?: continue
            if (l == null) {
                p.insert(events, v.apply { put(Events.CALENDAR_ID, cal); put(Events._SYNC_ID, href); put(Events.SYNC_DATA1, e.str("etag")) }); sr.stats.numInserts++
            } else if (l.etag != e.str("etag")) {
                p.update(ContentUris.withAppendedId(events, l.id), v.apply { put(Events.SYNC_DATA1, e.str("etag")); put(Events.DIRTY, 0) }, null, null); sr.stats.numUpdates++
            }
        }
        // gone from the server: only what the server was asked about (the window) can be known gone
        for (l in mine.values) if (l.href != null && l.href !in server && !l.dirty && l.start in lo until hi) {
            p.delete(ContentUris.withAppendedId(events, l.id), null, null); sr.stats.numDeletes++
        }
    }

    /** The account's one calendar, made the first time. */
    private fun calendar(p: ContentProviderClient, acc: AndroidAccount): Long {
        val u = asSync(Calendars.CONTENT_URI, acc)
        p.query(u, arrayOf(Calendars._ID), "${Calendars.ACCOUNT_NAME}=? AND ${Calendars.ACCOUNT_TYPE}=?", arrayOf(acc.name, acc.type), null)!!.use {
            if (it.moveToFirst()) return it.getLong(0)
        }
        return ContentUris.parseId(p.insert(u, ContentValues().apply {
            put(Calendars.ACCOUNT_NAME, acc.name); put(Calendars.ACCOUNT_TYPE, acc.type)
            put(Calendars.NAME, NAME); put(Calendars.CALENDAR_DISPLAY_NAME, NAME)
            put(Calendars.CALENDAR_COLOR, 0xFF0B5CAD.toInt()) // Cloud Companion's blue
            put(Calendars.CALENDAR_ACCESS_LEVEL, Calendars.CAL_ACCESS_OWNER); put(Calendars.OWNER_ACCOUNT, acc.name)
            put(Calendars.SYNC_EVENTS, 1); put(Calendars.VISIBLE, 1)
            put(Calendars.CALENDAR_TIME_ZONE, ZoneId.systemDefault().id)
            put(Calendars.ALLOWED_REMINDERS, "${CalendarContract.Reminders.METHOD_ALERT}")
        })!!)
    }

    /** Event times: "2026-10-24" all day, "2026-10-24T09:00:00Z" UTC, or a local time (in its tz, else the phone's zone). */
    fun millis(s: String, allDay: Boolean, tz: String): Long? = runCatching {
        when {
            allDay || s.length == 10 -> LocalDate.parse(s.take(10)).atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli()
            s.endsWith("Z") -> Instant.parse(s).toEpochMilli()
            else -> LocalDateTime.parse(s).atZone(runCatching { ZoneId.of(tz) }.getOrDefault(ZoneId.systemDefault())).toInstant().toEpochMilli()
        }
    }.getOrNull()

    fun eventValues(e: Frame): ContentValues? {
        val allDay = e.bool("allday") || e.str("start").length == 10
        val start = millis(e.str("start"), allDay, e.str("tz")) ?: return null
        val end = millis(e.str("end"), allDay, e.str("tz")) ?: (start + if (allDay) 86_400_000L else 3_600_000L)
        return ContentValues().apply {
            put(Events.TITLE, e.str("title")); put(Events.EVENT_LOCATION, e.str("location")); put(Events.DESCRIPTION, e.str("notes"))
            put(Events.DTSTART, start); put(Events.DTEND, maxOf(end, start)); put(Events.ALL_DAY, if (allDay) 1 else 0)
            put(Events.EVENT_TIMEZONE, if (allDay) "UTC" else e.str("tz").ifEmpty { ZoneId.systemDefault().id })
        }
    }

    private val UTC: DateTimeFormatter = DateTimeFormatter.ofPattern("yyyy-MM-dd'T'HH:mm:ss'Z'").withZone(ZoneOffset.UTC)

    private fun readEvent(p: ContentProviderClient, id: Long): Map<String, Any?> =
        p.query(ContentUris.withAppendedId(Events.CONTENT_URI, id),
            arrayOf(Events.TITLE, Events.DTSTART, Events.DTEND, Events.ALL_DAY, Events.EVENT_LOCATION, Events.DESCRIPTION, Events.DURATION),
            null, null, null)!!.use { c ->
            if (!c.moveToFirst()) return emptyMap()
            val allDay = c.getInt(3) != 0
            val start = c.getLong(1)
            // an event made with a duration (repeating) has no end: its length from the duration ("P3600S", "P1D")
            val end = if (!c.isNull(2)) c.getLong(2) else start + duration(c.getString(6))
            fun iso(ms: Long) = if (allDay) Instant.ofEpochMilli(ms).atZone(ZoneOffset.UTC).toLocalDate().toString() else UTC.format(Instant.ofEpochMilli(ms))
            mapOf("title" to c.getString(0).orEmpty().ifBlank { "(no title)" }, "start" to iso(start), "end" to iso(end), "allday" to allDay,
                "location" to c.getString(4).orEmpty(), "notes" to c.getString(5).orEmpty())
        }

    fun duration(d: String?): Long {
        val m = Regex("""P(?:(\d+)W)?(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?)?""").matchEntire(d ?: return 3_600_000L) ?: return 3_600_000L
        val (w, dd, hh, mm, ss) = m.destructured
        fun n(s: String) = s.toLongOrNull() ?: 0
        return ((n(w) * 7 + n(dd)) * 86400 + n(hh) * 3600 + n(mm) * 60 + n(ss)) * 1000
    }
}

private class PimAdapter(ctx: Context, val auth: String) : AbstractThreadedSyncAdapter(ctx, true) {
    override fun onPerformSync(acc: AndroidAccount, extras: Bundle, authority: String, p: ContentProviderClient, sr: SyncResult) {
        try {
            if (auth == Pim.CONTACTS) Pim.syncContacts(context, acc, p, sr) else Pim.syncCalendar(context, acc, p, sr)
        } catch (e: Exception) {
            Log.w("EtesianCompanion", "sync $authority: ${e.message}")
            sr.stats.numIoExceptions++
        }
    }
}

/** Android's sync adapter for the account's contacts (xml/sync_contacts, xml/contacts for what Contacts lets you edit). */
class ContactsSyncService : Service() {
    private val adapter by lazy { PimAdapter(applicationContext, Pim.CONTACTS) }
    override fun onBind(intent: Intent): IBinder = adapter.syncAdapterBinder
}

/** Android's sync adapter for the account's calendar (xml/sync_calendar). */
class CalendarSyncService : Service() {
    private val adapter by lazy { PimAdapter(applicationContext, Pim.CALENDAR) }
    override fun onBind(intent: Intent): IBinder = adapter.syncAdapterBinder
}
