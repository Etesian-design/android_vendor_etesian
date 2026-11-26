package com.bompotis.etesian.companion

import android.accounts.AccountAuthenticatorResponse
import android.accounts.AccountManager
import android.app.Activity
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.widget.LinearLayout
import android.widget.TextView
import com.bompotis.etesian.companion.client.Cbor
import com.bompotis.etesian.companion.client.Frame
import com.bompotis.etesian.pages.DarkPage

/**
 * Settings → Accounts → Cloud Companion, in the settings' dark N9 look (DarkPage).
 * - Not paired: the server's address and the pairing code (from the web app's Devices page, or `phecloud paircode`).
 * - Paired: the server and whether it is connected; what this phone syncs; what other devices may do with it (each the
 *   N9 switch with its i button); Sign out. Nothing is synced or allowed until switched on here.
 */
class AccountActivity : Activity() {
    private val main = Handler(Looper.getMainLooper())
    private val refresh: () -> Unit = { if (!isFinishing) show() }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        show()
    }

    override fun onResume() { super.onResume(); Link.listeners.add(refresh) }
    override fun onPause() { super.onPause(); Link.listeners.remove(refresh) }

    private fun show() = if (Account.get(this) == null) pairPage() else accountPage()

    private fun pairPage() {
        val body = DarkPage.body(this)
        body.addView(DarkPage.note(this, "Pair this phone with your Cloud Companion. Get a pairing code from its Devices page on the web, or with phecloud paircode on the server."))
        Link.lastError?.let { body.addView(DarkPage.note(this, it).apply { setTextColor(DarkPage.ERROR) }) }
        val (sv, server) = DarkPage.field(this, "Server", "cloud.example.org", uri = true)
        val (cv, code) = DarkPage.field(this, "Pairing code", "ABCD-EF12")
        body.addView(sv); body.addView(cv)
        val status = DarkPage.note(this, "")
        body.addView(DarkPage.button(this, "Pair", true) {
            val s = server.text.toString().trim(); val c = code.text.toString().trim().uppercase()
            if (s.isEmpty() || c.isEmpty()) { status.text = "Enter the server and the code"; return@button }
            status.setTextColor(DarkPage.SECONDARY); status.text = "Pairing…"
            Thread {
                val err = runCatching { pair(s, c) }.exceptionOrNull()
                main.post {
                    if (err != null) { status.setTextColor(DarkPage.ERROR); status.text = err.message ?: "Could not pair" }
                    else {
                        intent.getParcelableExtra(AccountManager.KEY_ACCOUNT_AUTHENTICATOR_RESPONSE, AccountAuthenticatorResponse::class.java)
                            ?.onResult(Bundle().apply { putString(AccountManager.KEY_ACCOUNT_NAME, s); putString(AccountManager.KEY_ACCOUNT_TYPE, Authenticator.TYPE) })
                        show()
                    }
                }
            }.start()
        })
        body.addView(status)
        DarkPage.page(this, "Cloud Companion", body)
    }

    /** Pairs over the same /ws frames as every device: challenge, pair{code, name} → welcome{dev, key}. */
    private fun pair(server: String, code: String) {
        val ws = try { WebSocket.open(Account.wsUrl(server)) } catch (e: Exception) { throw Exception("Cannot reach $server") }
        try {
            if (Frame.of(ws.read() ?: error("closed")).t != "challenge") throw Exception("$server is not a Cloud Companion")
            val name = Build.MODEL
            ws.send(Cbor.encode(mapOf("t" to "pair", "code" to code, "name" to name)))
            val w = Frame.of(ws.read() ?: throw Exception("The server closed the connection"))
            if (w.t != "welcome") throw Exception(if (w.t == "error") "That code is wrong or expired" else "Unexpected answer")
            val key = w.bytes("key") ?: throw Exception("No key in the answer")
            Account.save(this, server, w.str("dev"), key, name)
            Clients.bind(this)
            Authenticator.add(this, server.removePrefix("https://").removePrefix("http://"))
            Link.restart()
        } finally { ws.close() }
    }

    private fun accountPage() {
        val acc = Account.get(this)!!
        val body = DarkPage.body(this)
        body.addView(DarkPage.detail(this, "Server", acc.server.removePrefix("https://").removePrefix("http://")))
        body.addView(DarkPage.detail(this, "Status", when {
            Link.online -> "Connected"
            Link.lastError != null -> "Not connected: ${Link.lastError}"
            else -> "Connecting…"
        }).also { it.contentDescription = "status" })
        fun section(title: String, items: List<Grants.Item>) {
            val shown = items.filter { Link.known(it.id) }
            if (shown.isEmpty()) return
            body.addView(DarkPage.heading(this, title))
            for (it in shown) {
                body.addView(DarkPage.switchRow(this, it.title, it.about, Grants.allowed(this, it.id)) { on ->
                    Grants.set(this, it.id, on); Link.announce()
                })
            }
        }
        section("Sync with this phone", Grants.SYNC)
        section("Other devices may", Grants.CONTROL)
        body.addView(DarkPage.button(this, "Sign out", false) {
            Account.forget(this); Authenticator.remove(this); Link.restart(); Clients.unbind(this); show()
        })
        DarkPage.page(this, "Cloud Companion", body)
    }
}
