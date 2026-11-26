package com.bompotis.etesian.companion

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * The phone's Cloud Companion account: the server, the device id and key from pairing (the key wrapped by the Android
 * Keystore, never stored in the clear), and what the user lets it sync and others control ([Grants]).
 */
class Account private constructor(val server: String, val dev: String, val key: ByteArray, val name: String) {
    companion object {
        private const val PREFS = "account"
        private const val ALIAS = "companion-device-key"

        private fun prefs(ctx: Context) = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

        fun get(ctx: Context): Account? {
            val p = prefs(ctx)
            val server = p.getString("server", null) ?: return null
            val dev = p.getString("dev", null) ?: return null
            val wrapped = p.getString("key", null) ?: return null
            val key = runCatching { unwrap(wrapped) }.getOrNull() ?: return null
            return Account(server, dev, key, p.getString("name", "") ?: "")
        }

        fun paired(ctx: Context) = prefs(ctx).contains("key")

        fun save(ctx: Context, server: String, dev: String, key: ByteArray, name: String) {
            prefs(ctx).edit().putString("server", server).putString("dev", dev).putString("key", wrap(key))
                .putString("name", name).apply()
        }

        /** Signs out: the key goes, and so does what was allowed (a new pairing starts with nothing switched on). */
        fun forget(ctx: Context) {
            prefs(ctx).edit().clear().apply()
            ctx.getSharedPreferences("grants", Context.MODE_PRIVATE).edit().clear().apply()
            runCatching { KeyStore.getInstance("AndroidKeyStore").apply { load(null) }.deleteEntry(ALIAS) }
            FilesProvider.changed(ctx) // signed out: Files drops Cloud Companion
        }

        /** "cloud.example.org", "https://cloud.example.org", "192.168.1.5:8080" → the WebSocket URL. */
        fun wsUrl(server: String): String {
            var s = server.trim().trimEnd('/')
            s = when {
                s.startsWith("https://") -> "wss://" + s.removePrefix("https://")
                s.startsWith("http://") -> "ws://" + s.removePrefix("http://")
                s.startsWith("ws://") || s.startsWith("wss://") -> s
                Regex("^[0-9.]+(:\\d+)?$").matches(s) || s.startsWith("localhost") -> "ws://$s"
                else -> "wss://$s"
            }
            return if (s.endsWith("/ws")) s else "$s/ws"
        }

        private fun secret(): SecretKey {
            val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
            (ks.getEntry(ALIAS, null) as? KeyStore.SecretKeyEntry)?.let { return it.secretKey }
            return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").apply {
                init(KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build())
            }.generateKey()
        }

        private fun wrap(b: ByteArray): String {
            val c = Cipher.getInstance("AES/GCM/NoPadding").apply { init(Cipher.ENCRYPT_MODE, secret()) }
            return java.util.Base64.getEncoder().encodeToString(c.iv + c.doFinal(b))
        }

        private fun unwrap(s: String): ByteArray {
            val all = java.util.Base64.getDecoder().decode(s)
            val c = Cipher.getInstance("AES/GCM/NoPadding").apply {
                init(Cipher.DECRYPT_MODE, secret(), GCMParameterSpec(128, all, 0, 12))
            }
            return c.doFinal(all, 12, all.size - 12)
        }
    }
}

/**
 * What the user allows, in Settings → Accounts → Cloud Companion: the data this phone syncs (topics) and what other
 * devices may do with it (caps). Off unless turned on. An item shows only when something on the phone handles it.
 */
object Grants {
    class Item(val id: String, val title: String, val about: String, val control: Boolean)

    val SYNC = listOf(
        Item("sms", "Text messages", "Your texts are copied to Cloud Companion and kept in step: read them on the web desktop and other devices, and get them back on a new phone.", false),
        Item("chat", "Messages from other networks", "Matrix, XMPP, Signal, Telegram, IRC and Nextcloud Talk conversations from Cloud Companion appear in Messaging, beside your texts.", false),
        Item("contacts", "Contacts", "Contacts on Cloud Companion are kept in step with this phone's Contacts.", false),
        Item("calendar", "Calendar", "Events on Cloud Companion are kept in step with this phone's Calendar.", false),
        Item("files", "Files", "Your Cloud Companion files appear in the Files app.", false),
        Item("music", "Music", "Your Cloud Companion music library on this phone.", false),
        Item("feeds", "Feeds", "Your feeds, and what you have read, in step with Cloud Companion.", false),
    )
    val CONTROL = listOf(
        Item("sms.send", "Send texts through this phone", "Texts written on the web desktop or another device are sent from this phone's number.", true),
        Item("device.ring", "Ring this phone", "Another device can make this phone ring loudly, to find it.", true),
        Item("page.open", "Open pages sent to it", "A page sent from another device opens here.", true),
        Item("notify", "Notifications from other devices", "Other devices can show a notification here.", true),
        Item("media.play", "Play music sent to it", "Music started on another device plays here, and can be paused or skipped from there.", true),
    )

    private fun prefs(ctx: Context) = ctx.getSharedPreferences("grants", Context.MODE_PRIVATE)
    fun allowed(ctx: Context, id: String) = prefs(ctx).getBoolean(id, false)
    fun set(ctx: Context, id: String, on: Boolean) = prefs(ctx).edit().putBoolean(id, on).apply()
}
