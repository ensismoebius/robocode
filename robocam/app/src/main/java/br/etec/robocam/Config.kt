package br.etec.robocam

import android.content.Context
import java.util.Locale

/** Everything the camera needs to send its picture to the MediaMTX of the broadcast computer */
data class Config(
  val servidor: String,
  val porta: Int,
  val nome: String,
  val latenciaMs: Int,
  val largura: Int,
  val altura: Int,
  val fps: Int,
  val bitrateKbps: Int,
  val adaptativo: Boolean,
  val cameraFrontal: Boolean,
  /** Android noise reduction on the microphone: helps beside the band, may make the voice sound "underwater" */
  val reducaoRuido: Boolean = false,
) {

  /** Same streamid format as the OBS laptops: MediaMTX needs "publish:<name>" */
  fun url(): String = "srt://$servidor:$porta?streamid=publish:$nome&latency=$latenciaMs"

  fun salvar(context: Context) {
    context.getSharedPreferences(ARQUIVO, Context.MODE_PRIVATE).edit()
      .putString("servidor", servidor)
      .putInt("porta", porta)
      .putString("nome", nome)
      .putInt("latencia", latenciaMs)
      .putInt("largura", largura)
      .putInt("altura", altura)
      .putInt("fps", fps)
      .putInt("bitrate", bitrateKbps)
      .putBoolean("adaptativo", adaptativo)
      .putBoolean("frontal", cameraFrontal)
      .putBoolean("reducao_ruido", reducaoRuido)
      .apply()
  }

  companion object {
    private const val ARQUIVO = "robocam"

    val RESOLUCOES = listOf(1920 to 1080, 1280 to 720, 854 to 480)

    fun carregar(context: Context): Config {
      val p = context.getSharedPreferences(ARQUIVO, Context.MODE_PRIVATE)
      return Config(
        servidor = p.getString("servidor", "192.168.68.10")!!,
        porta = p.getInt("porta", 8890),
        nome = p.getString("nome", "cel1")!!.lowercase(Locale.ROOT),
        latenciaMs = p.getInt("latencia", 300),
        largura = p.getInt("largura", 1280),
        altura = p.getInt("altura", 720),
        fps = p.getInt("fps", 30),
        bitrateKbps = p.getInt("bitrate", 3000),
        adaptativo = p.getBoolean("adaptativo", true),
        cameraFrontal = p.getBoolean("frontal", false),
        reducaoRuido = p.getBoolean("reducao_ruido", false),
      )
    }
  }
}
