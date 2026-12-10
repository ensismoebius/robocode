package br.etec.robocam

import com.pedro.encoder.input.audio.CustomAudioEffect
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.log10
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt
import kotlin.math.tanh

/**
 * Everything the sound goes through before going on air (16-bit mono PCM from the microphone),
 * in this order:
 *  1. noise filter ([filtro]): a high-pass that removes rumble (wind, handling, mains hum) and an
 *     expander that lowers the background while nobody speaks;
 *  2. volume ([ganho]), with a soft limiter so a loud voice is rounded instead of clipped;
 *  3. the level meter the screen reads ([lerPicoDb]).
 * Volume and filter change on the fly, while on air.
 */
class TratamentoAudio(private val taxa: Int = 48000) : CustomAudioEffect() {

  enum class Filtro(val corteHz: Double, val profundidadeDb: Float) {
    DESLIGADO(0.0, 0f),
    LEVE(100.0, -8f),
    FORTE(150.0, -18f),
  }

  /** Volume: 1 = as the microphone delivers it */
  @Volatile var ganho: Float = 1f

  @Volatile var filtro: Filtro = Filtro.DESLIGADO

  // --- high-pass (biquad, Butterworth), recalculated when the filter changes
  private var filtroAplicado: Filtro? = null
  private var b0 = 1.0; private var b1 = 0.0; private var b2 = 0.0; private var a1 = 0.0; private var a2 = 0.0
  private var x1 = 0.0; private var x2 = 0.0; private var y1 = 0.0; private var y2 = 0.0

  // --- expander: compares short blocks with the estimated background noise
  private val tamanhoBloco = taxa / 400                    // 2.5 ms
  private var somaBloco = 0.0
  private var amostrasBloco = 0
  private var pisoDb = -60f                                // background noise estimate
  private var abertoAte = 0L                               // sample count until which the voice is "on"
  private var contador = 0L
  private var ganhoExpansor = 1.0
  private val ataque = coef(0.003)                         // opens in ~3 ms (the start of a word is not lost)
  private val liberacao = coef(0.150)                      // closes in ~150 ms (no pumping between words)
  private val segura = (taxa * 0.200).toLong()             // keeps open 200 ms after the voice

  // --- meter
  private val trava = Any()
  private var pico = 0
  private var chegouAudio = false

  private fun coef(segundos: Double) = exp(-1.0 / (segundos * taxa))

  private fun prepararFiltro(f: Filtro) {
    filtroAplicado = f
    x1 = 0.0; x2 = 0.0; y1 = 0.0; y2 = 0.0
    if (f == Filtro.DESLIGADO) return
    // RBJ cookbook high-pass, Q = 1/sqrt(2)
    val w = 2 * PI * f.corteHz / taxa
    val alfa = sin(w) / (2 * (1 / sqrt(2.0)))
    val a0 = 1 + alfa
    b0 = (1 + cos(w)) / 2 / a0
    b1 = -(1 + cos(w)) / a0
    b2 = (1 + cos(w)) / 2 / a0
    a1 = -2 * cos(w) / a0
    a2 = (1 - alfa) / a0
  }

  override fun process(pcmBuffer: ByteArray): ByteArray {
    val f = filtro
    if (f != filtroAplicado) prepararFiltro(f)
    val g = ganho.toDouble()
    if (f == Filtro.DESLIGADO && g == 1.0) return medir(pcmBuffer)   // untouched, exactly as before
    val profundidade = 10.0.pow(f.profundidadeDb / 20.0)
    var maior = 0
    var i = 0
    while (i + 1 < pcmBuffer.size) {
      var x = ((pcmBuffer[i + 1].toInt() shl 8) or (pcmBuffer[i].toInt() and 0xff)).toShort() / 32768.0
      if (f != Filtro.DESLIGADO) {
        // 1a. high-pass
        val y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        x2 = x1; x1 = x; y2 = y1; y1 = y
        x = y
        // 1b. expander: decides per block whether there is voice above the background
        somaBloco += x * x
        if (++amostrasBloco == tamanhoBloco) blocoCompleto()
        val alvo = if (contador < abertoAte) 1.0 else profundidade
        val c = if (alvo > ganhoExpansor) ataque else liberacao
        ganhoExpansor = alvo + (ganhoExpansor - alvo) * c
        x *= ganhoExpansor
      }
      contador++
      // 2. volume and soft limit (linear up to -1 dB, then rounded towards 0 dB)
      x = limitar(x * g)
      val amostra = (x * 32768).roundToInt().coerceIn(-32768, 32767)
      pcmBuffer[i] = amostra.toByte()
      pcmBuffer[i + 1] = (amostra shr 8).toByte()
      // 3. meter
      val v = abs(amostra)
      if (v > maior) maior = v
      i += 2
    }
    registrarPico(maior)
    return pcmBuffer
  }

  private fun medir(pcmBuffer: ByteArray): ByteArray {
    var maior = 0
    var i = 0
    while (i + 1 < pcmBuffer.size) {
      val v = abs(((pcmBuffer[i + 1].toInt() shl 8) or (pcmBuffer[i].toInt() and 0xff)).toShort().toInt())
      if (v > maior) maior = v
      i += 2
    }
    contador += pcmBuffer.size / 2
    registrarPico(maior)
    return pcmBuffer
  }

  private fun registrarPico(maior: Int) {
    synchronized(trava) {
      if (maior > pico) pico = maior
      chegouAudio = true
    }
  }

  private fun blocoCompleto() {
    val db = (10 * log10(somaBloco / amostrasBloco + 1e-12)).toFloat()
    somaBloco = 0.0
    amostrasBloco = 0
    // The background is the quietest the sound gets: drops at once, rises slowly (4 dB/s), so a long
    // sentence does not become "background" (the short pauses between syllables pull it back down)
    pisoDb = if (db < pisoDb) db else pisoDb + 4f / 400f
    pisoDb = pisoDb.coerceIn(-80f, -25f)
    if (db > pisoDb + LIMIAR_DB) abertoAte = contador + segura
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
    /** Voice is this much above the background noise */
    const val LIMIAR_DB = 9f
    private const val JOELHO = 0.891                       // -1 dBFS

    /** Linear below -1 dBFS; above it, rounded so it never passes 0 dBFS */
    fun limitar(x: Double): Double {
      val a = abs(x)
      if (a <= JOELHO) return x
      val r = JOELHO + (1 - JOELHO) * tanh((a - JOELHO) / (1 - JOELHO))
      return if (x < 0) -r else r
    }

    /** Volume steps of the screen, in percent (about 3 dB apart) */
    val VOLUMES = listOf(25, 35, 50, 70, 100, 140, 200, 280, 400)
  }
}
