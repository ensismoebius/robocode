package br.etec.robocam

import com.pedro.encoder.input.audio.CustomAudioEffect
import kotlin.math.abs
import kotlin.math.log10

/**
 * Looks at the sound that goes on air (16-bit PCM from the microphone) without changing it.
 * The screen reads the loudest sample since the last reading, a few times per second.
 */
class MedidorAudio : CustomAudioEffect() {

  private val trava = Any()
  private var pico = 0
  private var chegouAudio = false

  override fun process(pcmBuffer: ByteArray): ByteArray {
    var maior = 0
    var i = 0
    while (i + 1 < pcmBuffer.size) {
      val amostra = ((pcmBuffer[i + 1].toInt() shl 8) or (pcmBuffer[i].toInt() and 0xff)).toShort().toInt()
      val v = abs(amostra)
      if (v > maior) maior = v
      i += 2
    }
    synchronized(trava) {
      if (maior > pico) pico = maior
      chegouAudio = true
    }
    return pcmBuffer
  }

  /** Peak in dBFS since the last call (0 = the loudest possible), or null if no sound arrived meanwhile */
  fun lerPicoDb(): Float? {
    val p: Int
    synchronized(trava) {
      if (!chegouAudio) return null
      p = pico
      pico = 0
      chegouAudio = false
    }
    return if (p <= 0) SILENCIO_DB else (20 * log10(p / 32768.0)).toFloat().coerceAtLeast(SILENCIO_DB)
  }

  companion object {
    const val SILENCIO_DB = -90f
  }
}
