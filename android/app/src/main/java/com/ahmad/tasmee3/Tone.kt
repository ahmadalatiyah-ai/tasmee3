package com.ahmad.tasmee3

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import kotlin.math.PI
import kotlin.math.exp
import kotlin.math.min
import kotlin.math.sin

/** The soft notes heard when listening starts, and after a wrong word; the same as ios/Tasmee3/Tone.swift. */
object Tone {
    const val LENGTH_MS = 420L
    private const val RATE = 44_100
    private var track: AudioTrack? = null

    private val start by lazy { make(listOf(0.0 to 659.26, 0.13 to 987.77), 0.3) }
    private val error by lazy { make(listOf(0.0 to 329.63, 0.12 to 246.94), 0.4) }

    private fun make(notes: List<Pair<Double, Double>>, level: Double): ShortArray {
        val length = LENGTH_MS / 1000.0
        return ShortArray((RATE * length).toInt()) { i ->
            val t = i.toDouble() / RATE
            var v = 0.0
            for ((start, f) in notes) if (t >= start) {
                val u = t - start
                val w = 2 * PI * f * u
                v += min(u / 0.012, 1.0) * exp(-u * 11) * (sin(w) + 0.25 * sin(2 * w))
            }
            (v * min(1.0, (length - t) / 0.04) * level * Short.MAX_VALUE).toInt().coerceIn(-32768, 32767).toShort()
        }
    }

    /** False when the phone is on silent: then there is nothing to wait for. */
    fun play(context: Context) = play(context, start)

    fun error(context: Context) = play(context, error)

    private fun play(context: Context, pcm: ShortArray): Boolean {
        val audio = context.getSystemService(AudioManager::class.java)
        if (audio.ringerMode != AudioManager.RINGER_MODE_NORMAL) return false
        return runCatching {
            track?.release()
            track = AudioTrack.Builder()
                .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build())
                .setAudioFormat(AudioFormat.Builder().setEncoding(AudioFormat.ENCODING_PCM_16BIT).setSampleRate(RATE)
                    .setChannelMask(AudioFormat.CHANNEL_OUT_MONO).build())
                .setTransferMode(AudioTrack.MODE_STATIC).setBufferSizeInBytes(pcm.size * 2).build()
                .apply { write(pcm, 0, pcm.size); play() }
        }.isSuccess
    }
}
