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
import java.util.concurrent.LinkedBlockingQueue
import kotlin.math.max
import kotlin.math.min

/** Plays what lib/audio/speaker_phone.dart hands over: a steady stream, and single sounds for the pads. */
class SoundOut(private val context: Context, private val onLost: () -> Unit) {
    private companion object {
        const val RATE = 44100
        const val FRAME = 4 // two channels of 16 bits
    }

    private class Stream(val track: AudioTrack) {
        val waiting = LinkedBlockingQueue<ByteArray>()
        @Volatile var running = true
        @Volatile var written = 0L
        val stamp = AudioTimestamp()
    }

    private var stream: Stream? = null
    private val shots = HashMap<Int, AudioTrack>()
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
            .setBufferSizeInBytes(max(least, RATE * FRAME / 20))
            .build()
        val next = Stream(track)
        stream = next
        track.play()
        Thread({
            while (next.running) {
                val data = next.waiting.take()
                var at = 0
                while (next.running && at < data.size) {
                    val count = track.write(data, at, data.size - at)
                    if (count <= 0) break
                    at += count
                    next.written += count / FRAME
                }
            }
            track.release()
        }, "sound").start()
    }

    /** Adds sound and returns how many frames have been heard since [start]. */
    fun write(data: ByteArray): Long {
        val now = stream ?: return 0
        now.waiting.add(data)
        return heard(now)
    }

    fun heard(): Long = stream?.let { heard(it) } ?: 0

    private fun heard(s: Stream): Long = try {
        if (s.track.getTimestamp(s.stamp) && s.stamp.framePosition > 0) {
            val since = (System.nanoTime() - s.stamp.nanoTime) * RATE / 1_000_000_000L
            min(s.written, s.stamp.framePosition + since)
        } else {
            s.track.playbackHeadPosition.toLong() and 0xffffffffL
        }
    } catch (_: IllegalStateException) {
        0
    }

    private fun end() {
        val old = stream ?: return
        stream = null
        old.running = false
        try {
            old.track.pause()
            old.track.flush()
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
        shots.remove(id)?.release()
        val track = AudioTrack.Builder()
            .setAudioAttributes(attributes)
            .setAudioFormat(format(if (channels == 2) AudioFormat.CHANNEL_OUT_STEREO else AudioFormat.CHANNEL_OUT_MONO))
            .setTransferMode(AudioTrack.MODE_STATIC)
            .setPerformanceMode(AudioTrack.PERFORMANCE_MODE_LOW_LATENCY)
            .setBufferSizeInBytes(data.size)
            .build()
        track.write(data, 0, data.size)
        shots[id] = track
    }

    fun fire(id: Int, volume: Float) {
        val track = shots[id] ?: return
        if (track.playState != AudioTrack.PLAYSTATE_STOPPED) track.stop()
        track.reloadStaticData()
        track.setVolume(volume.coerceIn(0f, 1f))
        track.play()
    }

    fun release() {
        stop()
        shots.values.forEach { it.release() }
        shots.clear()
    }
}
