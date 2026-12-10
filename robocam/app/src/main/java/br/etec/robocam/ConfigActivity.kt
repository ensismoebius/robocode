package br.etec.robocam

import android.app.Activity
import android.os.Bundle
import android.text.Editable
import android.text.TextWatcher
import android.widget.ArrayAdapter
import android.widget.Button
import android.widget.CheckBox
import android.widget.EditText
import android.widget.Spinner
import android.widget.TextView
import java.util.Locale

class ConfigActivity : Activity() {

  private lateinit var edServidor: EditText
  private lateinit var edPorta: EditText
  private lateinit var edNome: EditText
  private lateinit var edLatencia: EditText
  private lateinit var spResolucao: Spinner
  private lateinit var spFps: Spinner
  private lateinit var edBitrate: EditText
  private lateinit var ckAdaptativo: CheckBox
  private lateinit var ckFrontal: CheckBox
  private lateinit var ckRuido: CheckBox
  private lateinit var txtUrl: TextView
  private lateinit var txtErro: TextView

  private val fpsOpcoes = listOf(30, 25, 60)

  override fun onCreate(savedInstanceState: Bundle?) {
    super.onCreate(savedInstanceState)
    setContentView(R.layout.activity_config)
    edServidor = findViewById(R.id.ed_servidor)
    edPorta = findViewById(R.id.ed_porta)
    edNome = findViewById(R.id.ed_nome)
    edLatencia = findViewById(R.id.ed_latencia)
    spResolucao = findViewById(R.id.sp_resolucao)
    spFps = findViewById(R.id.sp_fps)
    edBitrate = findViewById(R.id.ed_bitrate)
    ckAdaptativo = findViewById(R.id.ck_adaptativo)
    ckFrontal = findViewById(R.id.ck_frontal)
    ckRuido = findViewById(R.id.ck_ruido)
    txtUrl = findViewById(R.id.txt_url)
    txtErro = findViewById(R.id.txt_erro)

    spResolucao.adapter = ArrayAdapter(this, R.layout.item_spinner,
      Config.RESOLUCOES.map { (w, h) -> "${w}x$h" })
    spFps.adapter = ArrayAdapter(this, R.layout.item_spinner, fpsOpcoes.map { "$it fps" })

    val c = Config.carregar(this)
    edServidor.setText(c.servidor)
    edPorta.setText(c.porta.toString())
    edNome.setText(c.nome)
    edLatencia.setText(c.latenciaMs.toString())
    spResolucao.setSelection(Config.RESOLUCOES.indexOf(c.largura to c.altura).coerceAtLeast(0))
    spFps.setSelection(fpsOpcoes.indexOf(c.fps).coerceAtLeast(0))
    edBitrate.setText(c.bitrateKbps.toString())
    ckAdaptativo.isChecked = c.adaptativo
    ckFrontal.isChecked = c.cameraFrontal
    ckRuido.isChecked = c.reducaoRuido

    val vigia = object : TextWatcher {
      override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}
      override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) {}
      override fun afterTextChanged(s: Editable?) = mostrarUrl()
    }
    listOf(edServidor, edPorta, edNome, edLatencia).forEach { it.addTextChangedListener(vigia) }
    mostrarUrl()

    findViewById<Button>(R.id.b_salvar).setOnClickListener { salvar() }
    findViewById<Button>(R.id.b_cancelar).setOnClickListener { finish() }
  }

  private fun lerConfig(): Config? {
    val servidor = edServidor.text.toString().trim()
    val nome = edNome.text.toString().trim().lowercase(Locale.ROOT)
    val porta = edPorta.text.toString().toIntOrNull()
    val latencia = edLatencia.text.toString().toIntOrNull()
    val bitrate = edBitrate.text.toString().toIntOrNull()
    val erro = when {
      servidor.isEmpty() -> R.string.erro_servidor
      porta == null || porta !in 1..65535 -> R.string.erro_porta
      !nome.matches(Regex("[A-Za-z0-9_-]+")) -> R.string.erro_nome
      latencia == null || latencia !in 20..8000 -> R.string.erro_latencia
      bitrate == null || bitrate !in 300..20000 -> R.string.erro_bitrate
      else -> null
    }
    if (erro != null) {
      txtErro.setText(erro)
      return null
    }
    txtErro.text = ""
    val (w, h) = Config.RESOLUCOES[spResolucao.selectedItemPosition]
    return Config(servidor, porta!!, nome, latencia!!, w, h, fpsOpcoes[spFps.selectedItemPosition],
      bitrate!!, ckAdaptativo.isChecked, ckFrontal.isChecked, ckRuido.isChecked)
  }

  private fun mostrarUrl() {
    val porta = edPorta.text.toString().ifBlank { "?" }
    txtUrl.text = "srt://${edServidor.text.toString().trim()}:$porta?streamid=publish:" +
        "${edNome.text.toString().trim().lowercase(Locale.ROOT)}&latency=${edLatencia.text}"
  }

  private fun salvar() {
    val c = lerConfig() ?: return
    c.salvar(this)
    finish()
  }
}
