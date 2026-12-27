package io.github.kungfubrot.jambox

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTimestamp
import android.media.AudioTrack
import android.os.Handler
import android.os.Looper
import android.os.Process
import java.util.concurrent.LinkedBlockingQueue
import kotlin.math.max
import kotlin.math.min

/** Plays what lib/audio/speaker_phone.dart hands over: a steady stream, and single sounds for the pads. */
class SoundOut(private val context: Context, private val onLost: () -> Unit) {
    private companion object {
        const val RATE = 44100
        const val FRAME = 4 // two channels of 16 bits
        const val FADE = 60L // milliseconds in which Android turns a paused or muted track down
    }

    private class Stream(val track: AudioTrack) {
        val waiting = LinkedBlockingQueue<ByteArray>()
        @Volatile var running = true
        val stamp = AudioTimestamp()
    }

    /** A single sound. Two tracks take turns, so that a new hit does not cut off the last one, which would click. */
    private class Shot(val channels: Int, val data: ByteArray) {
        val tracks = arrayOfNulls<AudioTrack>(2)
        var turn = 0
    }

    private var stream: Stream? = null
    private val shots = HashMap<Int, Shot>()
    private val main = Handler(Looper.getMainLooper())
    private val attributes = AudioAttributes.Builder()
        .setUsage(AudioAttributes.USAGE_MEDIA)
        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
        .build()

    private val manager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val focus = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
        .setAudioAttributes(attributes)
        .setOnAudioFocusChangeListener { change ->
            if (change == AudioManager.AUDIOFOCUS_LOSS || change == AudioManager.AUDIOFOCUS_LOSS_TRANSIENT) onLost()
        }
        .build()

    /** Headphones pulled out: do not go on through the loudspeaker. */
    private val unplugged = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) = onLost()
    }
    private var listening = false

    private fun format(channels: Int) = AudioFormat.Builder()
        .setSampleRate(RATE)
        .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
        .setChannelMask(channels)
        .build()

    fun start() {
        end()
        if (!listening) {
            manager.requestAudioFocus(focus)
            context.registerReceiver(unplugged, IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY))
            listening = true
        }
        val least = AudioTrack.getMinBufferSize(RATE, AudioFormat.CHANNEL_OUT_STEREO, AudioFormat.ENCODING_PCM_16BIT)
        val track = AudioTrack.Builder()
            .setAudioAttributes(attributes)
            .setAudioFormat(format(AudioFormat.CHANNEL_OUT_STEREO))
            .setTransferMode(AudioTrack.MODE_STREAM)
            // From 100 ms on, Android would choose a way to the loudspeaker with a longer delay.
            .setBufferSizeInBytes(max(least, RATE / 100 * 9 * FRAME))
            .build()
        val next = Stream(track)
        stream = next
        track.play()
        Thread({
            // Before everything else, or the sound breaks off while the screen is drawn.
            Process.setThreadPriority(Process.THREAD_PRIORITY_URGENT_AUDIO)
            while (next.running) {
                val data = next.waiting.take()
                var at = 0
                while (next.running && at < data.size) {
                    val count = track.write(data, at, data.size - at)
                    if (count <= 0) break
                    at += count
                }
            }
            Thread.sleep(FADE)
            track.release()
        }, "sound").start()
    }

    /** Adds sound and returns the same as [where]. */
    fun write(data: ByteArray): LongArray? {
        stream?.waiting?.add(data)
        return where()
    }

    /**
     * Since [start]: frames heard, frames Android has fetched, and how often it found nothing to fetch. Then the
     * frames that fit into the track. The sound has a long way from fetched to heard, over Bluetooth even longer.
     */
    fun where(): LongArray? {
        val s = stream ?: return null
        return try {
            val taken = s.track.playbackHeadPosition.toLong() and 0xffffffffL
            val heard = if (s.track.getTimestamp(s.stamp) && s.stamp.framePosition > 0) {
                min(taken, s.stamp.framePosition + (System.nanoTime() - s.stamp.nanoTime) * RATE / 1_000_000_000L)
            } else {
                taken
            }
            longArrayOf(heard, taken, s.track.underrunCount.toLong(), s.track.bufferSizeInFrames.toLong())
        } catch (_: IllegalStateException) {
            null
        }
    }

    private fun end() {
        val old = stream ?: return
        stream = null
        old.running = false
        try {
            old.track.pause()
        } catch (_: IllegalStateException) {
            // Already gone.
        }
        old.waiting.add(ByteArray(0)) // wakes the thread, which then releases the track
    }

    fun stop() {
        end()
        if (!listening) return
        listening = false
        manager.abandonAudioFocusRequest(focus)
        context.unregisterReceiver(unplugged)
    }

    /** Loads a sound of one or two channels, so that [fire] can play it at once. */
    fun prepare(id: Int, channels: Int, data: ByteArray) {
        shots.remove(id)?.tracks?.filterNotNull()?.forEach { old ->
            if (sounds(old)) {
                old.setVolume(0f)
                main.postDelayed({ old.release() }, FADE)
            } else {
                old.release()
            }
        }
        shots[id] = Shot(channels, data).also { it.tracks[0] = load(it) }
    }

    /** Null if Android has no track left. */
    private fun load(shot: Shot): AudioTrack? = try {
        AudioTrack.Builder()
            .setAudioAttributes(attributes)
            .setAudioFormat(format(if (shot.channels == 2) AudioFormat.CHANNEL_OUT_STEREO else AudioFormat.CHANNEL_OUT_MONO))
            .setTransferMode(AudioTrack.MODE_STATIC)
            .setPerformanceMode(AudioTrack.PERFORMANCE_MODE_LOW_LATENCY)
            .setBufferSizeInBytes(shot.data.size)
            .build()
            .also { it.write(shot.data, 0, shot.data.size) }
    } catch (_: UnsupportedOperationException) {
        null
    }

    /** A track counts as playing until it is stopped, even if all of it has been played. */
    private fun sounds(track: AudioTrack) = track.playState == AudioTrack.PLAYSTATE_PLAYING && track.playbackHeadPosition < track.bufferSizeInFrames

    fun fire(id: Int, volume: Float) {
        val shot = shots[id] ?: return
        val last = shot.tracks[shot.turn]
        if (last != null && sounds(last)) {
            last.setVolume(0f)
            shot.turn = 1 - shot.turn
        }
        val track = shot.tracks[shot.turn] ?: load(shot)?.also { shot.tracks[shot.turn] = it } ?: last ?: return
        if (track.playState != AudioTrack.PLAYSTATE_STOPPED) track.stop()
        track.reloadStaticData()
        track.setVolume(volume.coerceIn(0f, 1f))
        track.play()
    }

    fun release() {
        stop()
        shots.values.forEach { shot -> shot.tracks.forEach { it?.release() } }
        shots.clear()
    }
}
