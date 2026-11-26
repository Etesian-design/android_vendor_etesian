package com.bompotis.etesian.companion

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaMetadata
import android.media.MediaPlayer
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Handler
import android.os.HandlerThread
import android.util.Log
import org.json.JSONObject

/**
 * Music sent to this phone from another device (Files or Music there → Play on), while "Play music sent to it" is on:
 * the songs play here, streamed from Cloud Companion, one after another. It shows as any player does (the notification,
 * the lock screen, headset buttons), and the device that sent it can pause, resume, skip or stop it (events media.play).
 */
object Player {
    private const val TAG = "EtesianCompanion"
    private const val CHANNEL = "music"
    private const val NOTE = 2
    const val ACTION = "com.bompotis.etesian.companion.MEDIA"

    private class Track(val path: String, val title: String, val artist: String, val album: String)

    private lateinit var app: Context
    private val h by lazy { Handler(HandlerThread("companion-player").apply { start() }.looper) }
    private var session: MediaSession? = null
    private var mp: MediaPlayer? = null
    private var queue = listOf<Track>()
    private var i = -1
    private var from = ""
    private var focus: AudioFocusRequest? = null

    /** An event media.play from the server: play (from, paths, index) or control (op). */
    fun event(ctx: Context, kind: String, data: Map<String, Any?>) {
        app = ctx.applicationContext
        h.post {
            runCatching {
                when (kind) {
                    "play" -> play((data["paths"] as? List<*>)?.filterIsInstance<String>().orEmpty(),
                        (data["index"] as? Number)?.toInt() ?: 0, data["from"] as? String ?: "")
                    "control" -> control(data["op"] as? String ?: "")
                }
            }.onFailure { Log.w(TAG, "player: ${it.message}") }
        }
    }

    /** From the notification's buttons. */
    fun button(ctx: Context, op: String) { app = ctx.applicationContext; h.post { control(op) } }

    private fun control(op: String) {
        when (op) {
            "pause" -> pause()
            "resume" -> resume()
            "next" -> go(i + 1)
            "prev" -> if ((mp?.currentPosition ?: 0) > 3000) { mp?.seekTo(0); state() } else go(maxOf(0, i - 1))
            "stop" -> stop()
            else -> Log.w(TAG, "player: unknown op $op")
        }
    }

    private fun play(paths: List<String>, index: Int, sender: String) {
        if (paths.isEmpty()) return
        from = sender
        // titles and artists as the server's Music has them; a song it does not know shows by its file name
        val known = runCatching {
            val a = Rest.json(app, "GET", "/phe/music").optJSONArray("tracks")
            (0 until (a?.length() ?: 0)).map { a!!.getJSONObject(it) }.associateBy { it.optString("path") }
        }.getOrDefault(emptyMap())
        queue = paths.map { p ->
            val t: JSONObject? = known[p]
            Track(p, t?.optString("title")?.ifEmpty { null } ?: p.substringAfterLast('/').substringBeforeLast('.'),
                t?.optString("artist").orEmpty(), t?.optString("album").orEmpty())
        }
        go(index.coerceIn(0, queue.size - 1))
    }

    private fun go(n: Int) {
        if (n !in queue.indices) return stop()
        i = n
        val t = queue[n]
        val url = runCatching {
            val acc = Account.get(app) ?: error("not signed in")
            Rest.base(acc) + Rest.json(app, "POST", "/phe/files/ticket", JSONObject().put("path", t.path)).optString("url")
        }.getOrElse { Log.w(TAG, "player: ${t.path}: ${it.message}"); return go(n + 1) }
        mp?.release()
        mp = MediaPlayer().apply {
            setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build())
            setDataSource(url)
            setOnPreparedListener { h.post { if (takeFocus()) { start(); state() } } }
            setOnCompletionListener { h.post { go(i + 1) } }
            setOnErrorListener { _, what, extra -> Log.w(TAG, "player: error $what/$extra on ${t.path}"); h.post { go(i + 1) }; true }
            prepareAsync()
        }
        session().setMetadata(MediaMetadata.Builder()
            .putString(MediaMetadata.METADATA_KEY_TITLE, t.title).putString(MediaMetadata.METADATA_KEY_ARTIST, t.artist)
            .putString(MediaMetadata.METADATA_KEY_ALBUM, t.album).build())
        state(PlaybackState.STATE_BUFFERING)
    }

    private fun pause() { mp?.takeIf { it.isPlaying }?.pause(); state() }
    private fun resume() { mp?.let { if (!it.isPlaying && takeFocus()) it.start() }; state() }

    private fun stop() {
        mp?.release(); mp = null; queue = emptyList(); i = -1
        focus?.let { app.getSystemService(AudioManager::class.java).abandonAudioFocusRequest(it) }
        session?.run { setPlaybackState(PlaybackState.Builder().setState(PlaybackState.STATE_STOPPED, 0, 0f).build()); isActive = false; release() }
        session = null
        app.getSystemService(NotificationManager::class.java).cancel(NOTE)
    }

    private fun takeFocus(): Boolean {
        val f = focus ?: AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
            .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build())
            .setOnAudioFocusChangeListener({ c -> if (c == AudioManager.AUDIOFOCUS_LOSS || c == AudioManager.AUDIOFOCUS_LOSS_TRANSIENT) pause() }, h)
            .build().also { focus = it }
        return app.getSystemService(AudioManager::class.java).requestAudioFocus(f) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
    }

    private fun session(): MediaSession = session ?: MediaSession(app, "CloudCompanion").apply {
        setCallback(object : MediaSession.Callback() {
            override fun onPlay() = resume()
            override fun onPause() = pause()
            override fun onSkipToNext() = go(i + 1)
            override fun onSkipToPrevious() = control("prev")
            override fun onStop() = stop()
        }, h)
        isActive = true
        session = this
    }

    private fun state(s: Int? = null) {
        val p = mp
        val st = s ?: if (p?.isPlaying == true) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED
        session().setPlaybackState(PlaybackState.Builder()
            .setActions(PlaybackState.ACTION_PLAY or PlaybackState.ACTION_PAUSE or PlaybackState.ACTION_PLAY_PAUSE or
                PlaybackState.ACTION_SKIP_TO_NEXT or PlaybackState.ACTION_SKIP_TO_PREVIOUS or PlaybackState.ACTION_STOP)
            .setState(st, runCatching { p?.currentPosition?.toLong() }.getOrNull() ?: 0L, if (st == PlaybackState.STATE_PLAYING) 1f else 0f)
            .build())
        notify(st == PlaybackState.STATE_PLAYING || st == PlaybackState.STATE_BUFFERING)
    }

    private fun notify(playing: Boolean) {
        val t = queue.getOrNull(i) ?: return
        val nm = app.getSystemService(NotificationManager::class.java)
        if (nm.getNotificationChannel(CHANNEL) == null) nm.createNotificationChannel(NotificationChannel(CHANNEL, "Music from other devices", NotificationManager.IMPORTANCE_LOW))
        fun act(icon: Int, label: String, op: String) = Notification.Action.Builder(
            android.graphics.drawable.Icon.createWithResource(app, icon), label,
            PendingIntent.getBroadcast(app, op.hashCode(), Intent(ACTION).setPackage(app.packageName).putExtra("op", op),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)).build()
        nm.notify(NOTE, Notification.Builder(app, CHANNEL)
            .setSmallIcon(R.drawable.ic_companion).setContentTitle(t.title).setContentText(t.artist.ifEmpty { null })
            .setSubText(if (from.isNotEmpty()) "Cloud Companion" else null)
            .setOngoing(playing).setShowWhen(false)
            .addAction(act(android.R.drawable.ic_media_previous, "Previous", "prev"))
            .addAction(if (playing) act(android.R.drawable.ic_media_pause, "Pause", "pause") else act(android.R.drawable.ic_media_play, "Play", "resume"))
            .addAction(act(android.R.drawable.ic_media_next, "Next", "next"))
            .setDeleteIntent(PendingIntent.getBroadcast(app, 9, Intent(ACTION).setPackage(app.packageName).putExtra("op", "stop"), PendingIntent.FLAG_IMMUTABLE))
            .setStyle(Notification.MediaStyle().setMediaSession(session().sessionToken).setShowActionsInCompactView(0, 1, 2))
            .build())
    }
}
