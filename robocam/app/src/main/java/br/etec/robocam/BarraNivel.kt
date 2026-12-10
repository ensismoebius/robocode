package br.etec.robocam

import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.os.SystemClock
import android.util.AttributeSet
import android.view.View

/**
 * Sound level bar, from -60 dB (left) to 0 dB (right):
 * green = voice at a good level, yellow = loud, red = about to distort.
 * A thin mark holds the loudest point of the last 1.5 s.
 */
class BarraNivel @JvmOverloads constructor(context: Context, attrs: AttributeSet? = null) : View(context, attrs) {

  private companion object {
    const val MINIMO_DB = -60f
    const val AMARELO_DB = -12f
    const val VERMELHO_DB = -3f
    const val QUEDA_DB = 1.5f          // how fast the bar falls on each reading
    const val SEGURA_PICO_MS = 1500L
  }

  private val fundo = Paint().apply { color = context.getColor(R.color.surface2) }
  private val verde = Paint().apply { color = context.getColor(R.color.success) }
  private val amarelo = Paint().apply { color = context.getColor(R.color.accent) }
  private val vermelho = Paint().apply { color = context.getColor(R.color.danger) }
  private val marca = Paint().apply { color = context.getColor(R.color.text) }

  private var nivel = MINIMO_DB
  private var pico = MINIMO_DB
  private var momentoPico = 0L

  /** null = microphone not running (stopped): the bar empties */
  fun mostrar(db: Float?) {
    val agora = SystemClock.elapsedRealtime()
    val novo = db ?: MINIMO_DB
    nivel = if (novo >= nivel) novo else maxOf(novo, nivel - QUEDA_DB)
    if (novo >= pico || agora - momentoPico > SEGURA_PICO_MS) {
      pico = novo
      momentoPico = agora
    }
    invalidate()
  }

  private fun x(db: Float) = width * ((db.coerceIn(MINIMO_DB, 0f) - MINIMO_DB) / -MINIMO_DB)

  override fun onDraw(canvas: Canvas) {
    val h = height.toFloat()
    canvas.drawRect(0f, 0f, width.toFloat(), h, fundo)
    val fim = x(nivel)
    val xAmarelo = x(AMARELO_DB)
    val xVermelho = x(VERMELHO_DB)
    canvas.drawRect(0f, 0f, minOf(fim, xAmarelo), h, verde)
    if (fim > xAmarelo) canvas.drawRect(xAmarelo, 0f, minOf(fim, xVermelho), h, amarelo)
    if (fim > xVermelho) canvas.drawRect(xVermelho, 0f, fim, h, vermelho)
    if (pico > MINIMO_DB) {
      val xp = x(pico)
      canvas.drawRect(maxOf(0f, xp - 3f), 0f, xp, h, marca)
    }
  }
}
