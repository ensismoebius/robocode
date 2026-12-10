package br.etec.robocam

import br.etec.robocam.TratamentoAudio.Filtro
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.log10
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt
import kotlin.random.Random

/** Runs the sound processing on the computer, with test signals, the way the microphone feeds it */
class TratamentoAudioTest {

  private val taxa = 48000

  private fun db(amplitude: Double) = 20 * log10(amplitude)
  private fun amp(db: Double) = 10.0.pow(db / 20)

  private fun seno(hz: Double, dbfs: Double, segundos: Double) =
    DoubleArray((taxa * segundos).toInt()) { amp(dbfs) * sin(2 * PI * hz * it / taxa) }

  private fun ruido(dbfs: Double, segundos: Double, semente: Int = 7): DoubleArray {
    val r = Random(semente)
    val a = amp(dbfs) * sqrt(3.0)                 // uniform noise with this RMS
    return DoubleArray((taxa * segundos).toInt()) { (r.nextDouble() * 2 - 1) * a }
  }

  /** Sends the signal in blocks of 8192 bytes (the buffer size of the library) and returns the result */
  private fun processar(t: TratamentoAudio, x: DoubleArray): DoubleArray {
    val bytes = ByteArray(x.size * 2)
    x.forEachIndexed { i, v ->
      val s = (v * 32768).roundToInt().coerceIn(-32768, 32767)
      bytes[2 * i] = s.toByte(); bytes[2 * i + 1] = (s shr 8).toByte()
    }
    val saida = ByteArray(bytes.size)
    var pos = 0
    while (pos < bytes.size) {
      val n = minOf(8192, bytes.size - pos)
      val bloco = bytes.copyOfRange(pos, pos + n)
      t.process(bloco).copyInto(saida, pos, 0, n)
      pos += n
    }
    return DoubleArray(x.size) { ((saida[2 * it + 1].toInt() shl 8) or (saida[2 * it].toInt() and 0xff)).toShort() / 32768.0 }
  }

  private fun rmsDb(x: DoubleArray, de: Double, ate: Double): Double {
    val a = (de * taxa).toInt(); val b = (ate * taxa).toInt()
    var s = 0.0
    for (i in a until b) s += x[i] * x[i]
    return 10 * log10(s / (b - a) + 1e-20)
  }

  /** Amplitude of one frequency (Goertzel), in dB */
  private fun componenteDb(x: DoubleArray, hz: Double, de: Double): Double {
    val a = (de * taxa).toInt()
    val k = 2 * cos(2 * PI * hz / taxa)
    var s1 = 0.0; var s2 = 0.0
    for (i in a until x.size) { val s = x[i] + k * s1 - s2; s2 = s1; s1 = s }
    val n = x.size - a
    return db(sqrt(s1 * s1 + s2 * s2 - k * s1 * s2) * 2 / n)
  }

  @Test
  fun semFiltroEEm100PorCentoNaoMudaNenhumByte() {
    val t = TratamentoAudio(taxa)
    val entrada = Random(1).nextBytes(8192)
    assertArrayEquals(entrada.copyOf(), t.process(entrada.copyOf()))
  }

  @Test
  fun volumeEm200PorCentoSobeSeisDb() {
    val t = TratamentoAudio(taxa).apply { ganho = 2f }
    val saida = processar(t, seno(1000.0, -30.0, 1.0))
    assertEquals(-30.0 - 3.01 + 6.02, rmsDb(saida, 0.1, 1.0), 0.1)   // RMS of a sine = peak - 3 dB
  }

  @Test
  fun volumeAltoArredondaEmVezDeEstourar() {
    val t = TratamentoAudio(taxa).apply { ganho = 4f }           // -6 dBFS x4 would be +6 dBFS
    val saida = processar(t, seno(1000.0, -6.0, 0.5))
    val pico = saida.maxOf { abs(it) }
    assertTrue("pico ${db(pico)} dB passou de 0 dBFS", pico <= 1.0)
    assertTrue("pico ${db(pico)} dB ficou baixo demais", db(pico) > -1.0)
    // no wrap-around: a clipped 16-bit sample would jump to the opposite sign
    for (i in 1 until saida.size) assertTrue(abs(saida[i] - saida[i - 1]) < 0.5)
  }

  @Test
  fun filtroCortaZumbidoESegueAVoz() {
    for (f in listOf(Filtro.LEVE, Filtro.FORTE)) {
      val t = TratamentoAudio(taxa).apply { filtro = f }
      val zumbido = seno(50.0, -20.0, 2.0)
      val voz = seno(1000.0, -20.0, 2.0)
      val saida = processar(t, DoubleArray(zumbido.size) { zumbido[it] + voz[it] })
      val diferenca = componenteDb(saida, 1000.0, 0.5) - componenteDb(saida, 50.0, 0.5)
      assertTrue("$f: o zumbido de 50 Hz caiu só $diferenca dB em relação à voz", diferenca > 11)
    }
  }

  /** Background noise at -50 dBFS all the time; "voice" (1 kHz, -20 dBFS) in syllables from 3 s on */
  private fun fundoEVoz(): DoubleArray {
    val x = ruido(-50.0, 6.0)
    val voz = seno(1000.0, -20.0, 6.0)
    for (i in x.indices) {
      val s = i.toDouble() / taxa
      if (s >= 3.0 && ((s - 3.0) % 0.5) < 0.3) x[i] += voz[i]   // 300 ms on, 200 ms off
    }
    return x
  }

  @Test
  fun filtroAbaixaOFundoQuandoNinguemFala() {
    val entrada = fundoEVoz()
    for ((f, minimo) in listOf(Filtro.LEVE to 6.0, Filtro.FORTE to 14.0)) {
      val saida = processar(TratamentoAudio(taxa).apply { filtro = f }, entrada)
      val queda = rmsDb(entrada, 1.0, 3.0) - rmsDb(saida, 1.0, 3.0)
      assertTrue("$f: o fundo caiu só $queda dB", queda > minimo)
    }
  }

  @Test
  fun filtroNaoAbaixaAVozNemOComecoDasPalavras() {
    val entrada = fundoEVoz()
    for (f in listOf(Filtro.LEVE, Filtro.FORTE)) {
      val saida = processar(TratamentoAudio(taxa).apply { filtro = f }, entrada)
      for (silaba in 0 until 6) {
        val ini = 3.0 + silaba * 0.5
        assertEquals("$f: meio da sílaba $silaba", rmsDb(entrada, ini + 0.05, ini + 0.25), rmsDb(saida, ini + 0.05, ini + 0.25), 1.0)
        // first 20 ms of the word: the expander opens in ~3 ms, so almost nothing is lost
        val perda = rmsDb(entrada, ini, ini + 0.02) - rmsDb(saida, ini, ini + 0.02)
        assertTrue("$f: o começo da sílaba $silaba perdeu $perda dB", perda < 2.0)
      }
    }
  }

  @Test
  fun medidorLeOSomQueVaiAoAr() {
    val t = TratamentoAudio(taxa).apply { ganho = 2f }
    processar(t, seno(1000.0, -20.0, 0.2))
    assertEquals(-20.0 + 6.02, t.lerPicoDb()!!.toDouble(), 0.3)
  }
}
