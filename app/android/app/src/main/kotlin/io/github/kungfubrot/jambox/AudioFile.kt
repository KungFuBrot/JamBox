package io.github.kungfubrot.jambox

import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import java.io.BufferedOutputStream
import java.io.File
import java.io.IOException
import java.nio.ByteBuffer
import java.nio.ByteOrder

/** Turns MP3, M4A and whatever else the phone understands into plain numbers. */
object AudioFile {
    private const val WAIT = 10_000L // microseconds

    /** Writes 16 bit samples, the channels in turn, to [target]. Returns rate and channels, title and artist. */
    fun decode(source: String, target: File, seconds: Int): Map<String, Any?> {
        val extractor = MediaExtractor()
        try {
            extractor.setDataSource(source)
            val index = (0 until extractor.trackCount).firstOrNull {
                extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true
            } ?: throw IOException("no sound in this file")
            extractor.selectTrack(index)
            val input = extractor.getTrackFormat(index)
            val codec = MediaCodec.createDecoderByType(input.getString(MediaFormat.KEY_MIME)!!)
            try {
                codec.configure(input, null, null, 0)
                codec.start()
                val (rate, channels) = BufferedOutputStream(target.outputStream(), 1 shl 18).use { run(extractor, codec, input, it, seconds) }
                return mapOf("rate" to rate, "channels" to channels) + tags(source)
            } finally {
                codec.release()
            }
        } finally {
            extractor.release()
        }
    }

    private fun run(extractor: MediaExtractor, codec: MediaCodec, input: MediaFormat, out: BufferedOutputStream, seconds: Int): Pair<Int, Int> {
        var rate = input.getInteger(MediaFormat.KEY_SAMPLE_RATE)
        var channels = input.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
        var float = false
        var written = 0L
        var fed = false
        val info = MediaCodec.BufferInfo()
        while (true) {
            if (!fed) {
                val slot = codec.dequeueInputBuffer(WAIT)
                if (slot >= 0) {
                    val size = extractor.readSampleData(codec.getInputBuffer(slot)!!, 0)
                    if (size < 0) {
                        codec.queueInputBuffer(slot, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                        fed = true
                    } else {
                        codec.queueInputBuffer(slot, 0, size, extractor.sampleTime, 0)
                        extractor.advance()
                    }
                }
            }
            val slot = codec.dequeueOutputBuffer(info, WAIT)
            if (slot == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                val format = codec.outputFormat
                rate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                float = format.containsKey(MediaFormat.KEY_PCM_ENCODING) && format.getInteger(MediaFormat.KEY_PCM_ENCODING) == AudioFormat.ENCODING_PCM_FLOAT
            } else if (slot >= 0) {
                val data = codec.getOutputBuffer(slot)!!
                data.position(info.offset)
                data.limit(info.offset + info.size)
                val bytes = if (float) fromFloat(data) else ByteArray(data.remaining()).also { data.get(it) }
                out.write(bytes)
                written += bytes.size
                codec.releaseOutputBuffer(slot, false)
                if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
                if (written > seconds.toLong() * rate * channels * 2) break
            }
        }
        codec.stop()
        return rate to channels
    }

    private fun fromFloat(data: ByteBuffer): ByteArray {
        val floats = data.order(ByteOrder.nativeOrder()).asFloatBuffer()
        val out = ByteBuffer.allocate(floats.remaining() * 2).order(ByteOrder.LITTLE_ENDIAN)
        while (floats.hasRemaining()) out.putShort((floats.get().coerceIn(-1f, 1f) * 32767).toInt().toShort())
        return out.array()
    }

    private fun tags(source: String): Map<String, Any?> {
        val reader = MediaMetadataRetriever()
        return try {
            reader.setDataSource(source)
            mapOf(
                "title" to reader.extractMetadata(MediaMetadataRetriever.METADATA_KEY_TITLE),
                "artist" to reader.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ARTIST),
            )
        } catch (_: RuntimeException) {
            emptyMap()
        } finally {
            reader.release()
        }
    }
}
