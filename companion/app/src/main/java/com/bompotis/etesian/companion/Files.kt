package com.bompotis.etesian.companion

import android.content.Context
import android.database.Cursor
import android.database.MatrixCursor
import android.os.CancellationSignal
import android.os.Handler
import android.os.HandlerThread
import android.os.ParcelFileDescriptor
import android.os.ProxyFileDescriptorCallback
import android.os.storage.StorageManager
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import android.provider.DocumentsContract.Root
import android.provider.DocumentsProvider
import android.system.ErrnoException
import android.system.OsConstants
import android.util.Log
import android.webkit.MimeTypeMap
import org.json.JSONObject
import java.io.FileNotFoundException
import java.net.HttpURLConnection
import java.net.URL
import java.time.Instant

/**
 * Your Cloud Companion files in Files and in every app's file picker ("Cloud Companion"), while Files is switched on in the
 * account settings: your own files, which you can add to, rename and delete here, and the folders of your other clouds
 * (Nextcloud, WebDAV, Seafile, Immich albums), read-only as on the server. A file opens streamed from the server, read as
 * it is needed (a video seeks without downloading first); a file written here is uploaded when the app closes it.
 *
 * Document ids are the server's paths ("Music/a.mp3", "~<account>/..."); the top is [TOP].
 */
class FilesProvider : DocumentsProvider() {
    companion object {
        const val AUTHORITY = "com.bompotis.etesian.companion.files"
        private const val TAG = "EtesianCompanion"
        private const val TOP = "top"
        private const val CHUNK = 256 * 1024

        /** Files switched on or off, or the phone paired or signed out: Files shows the root or drops it. */
        fun changed(ctx: Context) = ctx.contentResolver.notifyChange(DocumentsContract.buildRootsUri(AUTHORITY), null)

        private val ROOT_COLS = arrayOf(Root.COLUMN_ROOT_ID, Root.COLUMN_FLAGS, Root.COLUMN_TITLE, Root.COLUMN_SUMMARY,
            Root.COLUMN_DOCUMENT_ID, Root.COLUMN_ICON, Root.COLUMN_MIME_TYPES)
        private val DOC_COLS = arrayOf(Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME, Document.COLUMN_MIME_TYPE,
            Document.COLUMN_SIZE, Document.COLUMN_LAST_MODIFIED, Document.COLUMN_FLAGS, Document.COLUMN_SUMMARY)

        fun path(id: String) = if (id == TOP) "" else id
        fun id(path: String) = path.ifEmpty { TOP }
        fun parentOf(p: String) = p.substringBeforeLast('/', "")
        fun nameOf(p: String) = p.substringAfterLast('/')
    }

    /** What a listing said about each path, for queryDocument and opening. */
    private data class Entry(val path: String, val name: String, val dir: Boolean, val size: Long, val mod: Long,
                             val type: String, val readOnly: Boolean, val source: String)

    private val known = java.util.concurrent.ConcurrentHashMap<String, Entry>()
    private val io by lazy { Handler(HandlerThread("companion-files").apply { start() }.looper) }

    override fun onCreate() = true

    private fun ctx() = context!!
    private fun on() = Account.paired(ctx()) && Grants.allowed(ctx(), "files")

    override fun queryRoots(projection: Array<out String>?): Cursor = MatrixCursor(projection ?: ROOT_COLS).also { c ->
        if (!on()) return@also
        c.newRow().add(Root.COLUMN_ROOT_ID, "cloud").add(Root.COLUMN_DOCUMENT_ID, TOP)
            .add(Root.COLUMN_TITLE, ctx().getString(R.string.app_name))
            .add(Root.COLUMN_SUMMARY, Account.get(ctx())?.name)
            .add(Root.COLUMN_FLAGS, Root.FLAG_SUPPORTS_CREATE or Root.FLAG_SUPPORTS_IS_CHILD)
            .add(Root.COLUMN_ICON, R.drawable.ic_companion)
    }

    private fun list(p: String): List<Entry> {
        if (!on()) throw FileNotFoundException("Files is switched off")
        val j = try { Rest.json(ctx(), "GET", "/phe/files?path=" + Rest.q(p)) } catch (e: Exception) {
            Log.w(TAG, "files: list $p: ${e.message}"); throw FileNotFoundException(e.message)
        }
        val ro = j.optBoolean("readonly")
        val a = j.optJSONArray("entries") ?: return emptyList()
        return (0 until a.length()).map { i ->
            val e = a.getJSONObject(i)
            val dir = e.optBoolean("dir")
            val name = e.optString("name")
            Entry(e.optString("path"), name, dir, e.optLong("size"), mod(e.optString("mod")),
                if (dir) Document.MIME_TYPE_DIR else e.optString("type").ifEmpty { mimeOf(name) },
                ro || e.optBoolean("readonly"), e.optString("source")).also { known[it.path] = it }
        }
    }

    private fun mod(s: String) = runCatching { Instant.parse(s).toEpochMilli() }.getOrDefault(0L)

    private fun mimeOf(name: String) =
        MimeTypeMap.getSingleton().getMimeTypeFromExtension(name.substringAfterLast('.', "").lowercase()) ?: "application/octet-stream"

    private fun entry(p: String): Entry {
        if (!on()) { known.clear(); throw FileNotFoundException("Files is switched off") }
        if (p.isEmpty()) return Entry("", ctx().getString(R.string.app_name), true, 0, 0, Document.MIME_TYPE_DIR, false, "")
        known[p]?.let { return it }
        list(parentOf(p))
        return known[p] ?: throw FileNotFoundException(p)
    }

    private fun row(c: MatrixCursor, e: Entry) {
        var flags = 0
        if (!e.readOnly) {
            flags = if (e.dir) Document.FLAG_DIR_SUPPORTS_CREATE else Document.FLAG_SUPPORTS_WRITE
            if (e.path.isNotEmpty()) flags = flags or Document.FLAG_SUPPORTS_DELETE or Document.FLAG_SUPPORTS_RENAME
        }
        c.newRow().add(Document.COLUMN_DOCUMENT_ID, id(e.path)).add(Document.COLUMN_DISPLAY_NAME, e.name)
            .add(Document.COLUMN_MIME_TYPE, e.type).add(Document.COLUMN_SIZE, if (e.dir) null else e.size)
            .add(Document.COLUMN_LAST_MODIFIED, e.mod.takeIf { it > 0 }).add(Document.COLUMN_FLAGS, flags)
            .add(Document.COLUMN_SUMMARY, e.source.ifEmpty { null })
    }

    override fun queryDocument(documentId: String, projection: Array<out String>?): Cursor =
        MatrixCursor(projection ?: DOC_COLS).also { row(it, entry(path(documentId))) }

    override fun queryChildDocuments(parentDocumentId: String, projection: Array<out String>?, sortOrder: String?): Cursor {
        val p = path(parentDocumentId)
        return MatrixCursor(projection ?: DOC_COLS).also { c -> list(p).forEach { row(c, it) } }.apply {
            setNotificationUri(ctx().contentResolver, DocumentsContract.buildChildDocumentsUri(AUTHORITY, parentDocumentId))
        }
    }

    override fun isChildDocument(parentDocumentId: String, documentId: String): Boolean {
        val parent = path(parentDocumentId)
        return parent.isEmpty() || path(documentId).startsWith("$parent/")
    }

    override fun getDocumentType(documentId: String): String = entry(path(documentId)).type

    private fun refresh(dir: String) =
        ctx().contentResolver.notifyChange(DocumentsContract.buildChildDocumentsUri(AUTHORITY, id(dir)), null)

    private fun post(op: String, body: JSONObject) = try { Rest.json(ctx(), "POST", "/phe/files/$op", body) } catch (e: Exception) {
        throw IllegalStateException(e.message ?: "Cloud Companion could not do that", e)
    }

    override fun createDocument(parentDocumentId: String, mimeType: String, displayName: String): String {
        val dir = path(parentDocumentId)
        var name = displayName.replace('/', '_')
        // a file needs its extension, as Files' own providers give it
        if (mimeType != Document.MIME_TYPE_DIR && !name.contains('.')) {
            MimeTypeMap.getSingleton().getExtensionFromMimeType(mimeType)?.let { name = "$name.$it" }
        }
        val names = list(dir).map { it.name }.toSet()
        if (name in names) { // as Files does: "a (1).txt"
            val base = name.substringBeforeLast('.', name); val ext = name.substring(base.length)
            name = generateSequence(1) { it + 1 }.map { "$base ($it)$ext" }.first { it !in names }
        }
        val p = if (dir.isEmpty()) name else "$dir/$name"
        if (mimeType == Document.MIME_TYPE_DIR) post("mkdir", JSONObject().put("path", p))
        else try { Rest.upload(ctx(), dir, name, ByteArray(0).inputStream()) } catch (e: Exception) { throw IllegalStateException(e.message, e) }
        known[p] = Entry(p, name, mimeType == Document.MIME_TYPE_DIR, 0, System.currentTimeMillis(), mimeType, false, "")
        refresh(dir)
        return id(p)
    }

    override fun deleteDocument(documentId: String) {
        val p = path(documentId)
        post("delete", JSONObject().put("path", p))
        known.keys.removeIf { it == p || it.startsWith("$p/") }
        refresh(parentOf(p))
    }

    override fun renameDocument(documentId: String, displayName: String): String {
        val p = path(documentId)
        val to = parentOf(p).let { if (it.isEmpty()) displayName else "$it/$displayName" }
        post("move", JSONObject().put("from", p).put("to", to))
        known.keys.removeIf { it == p || it.startsWith("$p/") }
        refresh(parentOf(p))
        return id(to)
    }

    override fun openDocument(documentId: String, mode: String, signal: CancellationSignal?): ParcelFileDescriptor {
        if (!on()) { known.clear(); throw FileNotFoundException("Files is switched off") }
        val p = path(documentId)
        val e = entry(p)
        if (e.dir) throw FileNotFoundException("a folder")
        return if (mode.startsWith("r") && !mode.contains('w')) read(e) else write(e, mode)
    }

    /** Read as it is needed: the file is a stream of ranges of the server's copy (seeking costs one request). */
    private fun read(e: Entry): ParcelFileDescriptor {
        var url = ticket(e.path)
        val cb = object : ProxyFileDescriptorCallback() {
            var bufStart = -1L
            var buf = ByteArray(0)

            override fun onGetSize() = e.size

            override fun onRead(offset: Long, size: Int, data: ByteArray): Int {
                if (offset >= e.size) return 0
                var done = 0
                while (done < size && offset + done < e.size) {
                    val at = offset + done
                    if (bufStart < 0 || at < bufStart || at >= bufStart + buf.size) fill(at)
                    val n = minOf(size - done, (bufStart + buf.size - at).toInt())
                    if (n <= 0) break
                    System.arraycopy(buf, (at - bufStart).toInt(), data, done, n)
                    done += n
                }
                return done
            }

            private fun fill(at: Long) {
                for (attempt in 0..1) {
                    val c = URL(url).openConnection() as HttpURLConnection
                    try {
                        c.connectTimeout = 15_000; c.readTimeout = 60_000
                        c.setRequestProperty("Range", "bytes=$at-${minOf(at + CHUNK, e.size) - 1}")
                        when (c.responseCode) {
                            206 -> { buf = c.inputStream.use { it.readBytes() }; bufStart = at; return }
                            200 -> { // no ranges: skip to the place
                                c.inputStream.use { s -> var k = at; while (k > 0) { val n = s.skip(k); if (n <= 0) break; k -= n }; buf = s.readNBytes(CHUNK) }
                                bufStart = at; return
                            }
                            403 -> url = ticket(e.path) // the link ran out: a new one
                            else -> throw ErrnoException("read", OsConstants.EIO)
                        }
                    } catch (x: java.io.IOException) {
                        Log.w(TAG, "files: read ${e.path}: ${x.message}")
                        throw ErrnoException("read", OsConstants.EIO)
                    } finally { c.disconnect() }
                }
                throw ErrnoException("read", OsConstants.EIO)
            }

            override fun onRelease() {}
        }
        return ctx().getSystemService(StorageManager::class.java)
            .openProxyFileDescriptor(ParcelFileDescriptor.MODE_READ_ONLY, cb, io)
    }

    private fun ticket(p: String): String {
        val acc = Account.get(ctx()) ?: throw FileNotFoundException("not signed in")
        val u = try { Rest.json(ctx(), "POST", "/phe/files/ticket", JSONObject().put("path", p)).optString("url") } catch (x: Exception) {
            throw FileNotFoundException(x.message)
        }
        return Rest.base(acc) + u
    }

    /** Written here: what the app writes is uploaded when it closes the file (the server's copy is replaced). */
    private fun write(e: Entry, mode: String): ParcelFileDescriptor {
        if (e.readOnly) throw FileNotFoundException("read-only on Cloud Companion")
        if (!mode.contains('t') && mode != "w") Log.i(TAG, "files: $mode treated as a new file")
        // a plain pipe: apps just close the file when done (a reliable pipe calls that "remote side is dead")
        val (readEnd, writeEnd) = ParcelFileDescriptor.createPipe()
        Thread {
            ParcelFileDescriptor.AutoCloseInputStream(readEnd).use { input ->
                try {
                    Rest.upload(ctx(), parentOf(e.path), e.name, input)
                    known.remove(e.path)
                    refresh(parentOf(e.path))
                } catch (x: Exception) {
                    Log.w(TAG, "files: upload ${e.path}: ${x.message}")
                }
            }
        }.start()
        return writeEnd
    }
}
