package com.bompotis.etesian.companion

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.net.Uri
import android.os.Handler
import android.os.Looper

/**
 * What the Companion app does itself for other devices (the rest is served by the app that owns it, through the
 * bridge): ring the phone, open a page, show a notification. Each only when the user allows it ([Grants]).
 */
object Builtins {
    val CAPS = setOf("device.ring", "page.open", "notify", "media.play")
    /** The address book and calendar: kept in step by Companion's own sync adapters ([Pim]); files: [FilesProvider]. */
    val TOPICS = setOf("contacts", "calendar", "files")

    private const val CHANNEL = "devices"
    private const val RING_ID = 1
    const val ACTION_STOP_RING = "com.bompotis.etesian.companion.STOP_RING"
    private var player: MediaPlayer? = null
    private var ringEnd: Runnable? = null
    private val main = Handler(Looper.getMainLooper())
    private var nextNote = 100

    fun event(ctx: Context, topic: String, kind: String, data: Map<String, Any?>) = Pim.changed(ctx, topic)

    fun run(ctx: Context, cap: String, from: String, args: Map<String, Any?>, done: (Boolean, String?, Map<String, Any?>?) -> Unit) {
        main.post {
            runCatching {
                when (cap) {
                    "device.ring" -> { ring(ctx, from, (args["seconds"] as? Number)?.toLong() ?: 60); done(true, null, null) }
                    "page.open" -> {
                        val url = args["url"] as? String ?: return@post done(false, "no address", null)
                        val u = Uri.parse(url)
                        if (u.scheme != "http" && u.scheme != "https") return@post done(false, "only web pages", null)
                        ctx.startActivity(Intent(Intent.ACTION_VIEW, u).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        done(true, null, null)
                    }
                    "notify" -> {
                        val title = (args["title"] as? String)?.take(100) ?: from
                        val body = (args["body"] as? String)?.take(1000) ?: ""
                        notes(ctx).notify(nextNote++, Notification.Builder(ctx, channel(ctx))
                            .setSmallIcon(R.drawable.ic_companion).setContentTitle(title).setContentText(body)
                            .setStyle(Notification.BigTextStyle().bigText(body)).setSubText(from).setAutoCancel(true).build())
                        done(true, null, null)
                    }
                    "media.play" -> { // the same as the event: music to play here, or what to do with it
                        Player.event(ctx, if (args["op"] != null) "control" else "play", args); done(true, null, null)
                    }
                    else -> done(false, "unknown command", null)
                }
            }.onFailure { done(false, it.message ?: "failed", null) }
        }
    }

    private fun notes(ctx: Context) = ctx.getSystemService(NotificationManager::class.java)

    private fun channel(ctx: Context): String {
        notes(ctx).createNotificationChannel(NotificationChannel(CHANNEL, "From your other devices", NotificationManager.IMPORTANCE_HIGH))
        return CHANNEL
    }

    /** Rings loudly (the alarm stream, at full volume even when silent) until stopped or [seconds] pass. */
    fun ring(ctx: Context, from: String, seconds: Long) {
        stopRing(ctx)
        val uri = RingtoneManager.getActualDefaultRingtoneUri(ctx, RingtoneManager.TYPE_RINGTONE)
            ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
        val am = ctx.getSystemService(AudioManager::class.java)
        am.setStreamVolume(AudioManager.STREAM_ALARM, am.getStreamMaxVolume(AudioManager.STREAM_ALARM), 0)
        player = MediaPlayer().apply {
            setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).build())
            setDataSource(ctx, uri); isLooping = true; prepare(); start()
        }
        val stop = PendingIntent.getBroadcast(ctx, 0, Intent(ACTION_STOP_RING).setPackage(ctx.packageName), PendingIntent.FLAG_IMMUTABLE)
        notes(ctx).notify(RING_ID, Notification.Builder(ctx, channel(ctx)).setSmallIcon(R.drawable.ic_companion)
            .setContentTitle("Ringing").setContentText("$from is looking for this phone").setOngoing(true)
            .setContentIntent(stop).addAction(Notification.Action.Builder(null, "Stop", stop).build()).build())
        val end = Runnable { stopRing(ctx) }
        ringEnd = end
        main.postDelayed(end, seconds.coerceIn(5, 300) * 1000)
    }

    val ringing get() = player != null

    fun stopRing(ctx: Context) {
        ringEnd?.let(main::removeCallbacks); ringEnd = null
        player?.let { runCatching { it.stop() }; it.release() }
        player = null
        notes(ctx).cancel(RING_ID)
    }
}
