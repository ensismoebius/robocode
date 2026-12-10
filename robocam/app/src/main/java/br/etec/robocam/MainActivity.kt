package br.etec.robocam

import android.Manifest
import android.app.Activity
import android.app.AlertDialog
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.content.pm.PackageManager
import android.media.AudioDeviceInfo
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.SystemClock
import android.view.KeyEvent
import android.view.SurfaceHolder
import android.view.SurfaceView
import android.view.View
import android.view.WindowManager
import android.widget.Button
import android.widget.TextView
import br.etec.robocam.Transmissao.Estado
import java.util.Locale

/** Preview and buttons. The camera, the microphone and the connection live in [Transmissao] */
class MainActivity : Activity(), SurfaceHolder.Callback {

  private companion object {
    const val PEDIDO_PERMISSOES = 1
    const val PEDIDO_NOTIFICACOES = 2
    const val ALTO_DEMAIS_DB = -1f      // peak this close to 0 dB: the voice distorts
    const val SEM_SOM_DB = -55f         // quieter than this for a while: microphone dead or unplugged
    const val SEM_SOM_MS = 3000L
    const val MOSTRA_ALTO_MS = 1500L
    const val ESTADO_ABERTO = "controles_abertos"
    const val REPETICOES_POR_PASSO = 5  // a held key repeats every ~50 ms: one volume step per ~250 ms
  }

  private lateinit var preview: SurfaceView
  private lateinit var txtEstado: TextView
  private lateinit var txtTempo: TextView
  private lateinit var txtInfo: TextView
  private lateinit var txtNome: TextView
  private lateinit var txtMic: TextView
  private lateinit var txtNivel: TextView
  private lateinit var barraNivel: BarraNivel
  private lateinit var bTransmitir: Button
  private lateinit var bMudo: Button
  private lateinit var bCamera: Button
  private lateinit var bConfig: Button
  private lateinit var bVolMenos: Button
  private lateinit var bVolMais: Button
  private lateinit var txtVolume: TextView
  private lateinit var bFiltro: Button
  private lateinit var detalhes: View
  private lateinit var botoes: View
  private lateinit var txtSeta: TextView
  private lateinit var txtAlerta: TextView

  /** Sound problem from the level bar (MUDO, ALTO DEMAIS, SEM SOM), or null */
  private var alertaSom: String? = null
  /** An external microphone is plugged in but Android records from the phone's own */
  private var alertaMic = false

  /** Controls on screen. Closed by default: only the title line shows over the camera image */
  private var aberto = false

  private var servico: Transmissao? = null
  private var superficiePronta = false
  private var pediuNotificacoes = false
  private var silencioDesde = 0L
  private var altoAte = 0L
  private val relogio = Handler(Looper.getMainLooper())

  private val tique = object : Runnable {
    override fun run() {
      atualizarTempo()
      atualizarMicrofone()
      relogio.postDelayed(this, 1000)
    }
  }

  private val medidor = object : Runnable {
    override fun run() {
      atualizarNivel()
      relogio.postDelayed(this, 100)
    }
  }

  private val conexao = object : ServiceConnection {
    override fun onServiceConnected(name: ComponentName, binder: IBinder) {
      val s = (binder as Transmissao.Ligacao).servico
      servico = s
      s.aoMudar = { atualizarTela() }
      prepararSePreciso()
      if (superficiePronta) s.mostrarPreview(preview)
      atualizarTela()
    }

    override fun onServiceDisconnected(name: ComponentName) {
      servico = null
      atualizarTela()
    }
  }

  override fun onCreate(savedInstanceState: Bundle?) {
    super.onCreate(savedInstanceState)
    window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    setContentView(R.layout.activity_main)
    telaCheia()

    preview = findViewById(R.id.preview)
    detalhes = findViewById(R.id.detalhes)
    botoes = findViewById(R.id.botoes)
    txtSeta = findViewById(R.id.txt_seta)
    txtAlerta = findViewById(R.id.txt_alerta)
    findViewById<View>(R.id.titulo).setOnClickListener { mostrarControles(!aberto) }
    mostrarControles(savedInstanceState?.getBoolean(ESTADO_ABERTO) ?: false)
    txtEstado = findViewById(R.id.txt_estado)
    txtTempo = findViewById(R.id.txt_tempo)
    txtInfo = findViewById(R.id.txt_info)
    txtNome = findViewById(R.id.txt_nome)
    txtMic = findViewById(R.id.txt_mic)
    txtNivel = findViewById(R.id.txt_nivel)
    barraNivel = findViewById(R.id.barra_nivel)
    bTransmitir = findViewById(R.id.b_transmitir)
    bMudo = findViewById(R.id.b_mudo)
    bCamera = findViewById(R.id.b_camera)
    bConfig = findViewById(R.id.b_config)
    bVolMenos = findViewById(R.id.b_vol_menos)
    bVolMais = findViewById(R.id.b_vol_mais)
    txtVolume = findViewById(R.id.txt_volume)
    bFiltro = findViewById(R.id.b_filtro)

    preview.holder.addCallback(this)
    bTransmitir.setOnClickListener {
      val s = servico ?: return@setOnClickListener
      if (s.aoVivo) confirmarParada(R.string.confirmar_parar) { s.parar() } else s.transmitir()
    }
    bMudo.setOnClickListener { servico?.alternarMudo() }
    bCamera.setOnClickListener { servico?.trocarCamera() }
    bVolMenos.setOnClickListener { mudarVolume(-1) }
    bVolMais.setOnClickListener { mudarVolume(+1) }
    bFiltro.setOnClickListener {
      val s = servico ?: return@setOnClickListener
      val todos = TratamentoAudio.Filtro.entries
      s.definirFiltro(todos[(s.filtro.ordinal + 1) % todos.size])
    }
    bConfig.setOnClickListener {
      if (servico?.aoVivo == true) {
        confirmarParada(R.string.confirmar_config) { servico?.parar(); abrirConfig() }
      } else {
        abrirConfig()
      }
    }
    atualizarTela()
  }

  override fun onStart() {
    super.onStart()
    bindService(Intent(this, Transmissao::class.java), conexao, Context.BIND_AUTO_CREATE)
  }

  override fun onStop() {
    super.onStop()
    // While on air the service was also started, so it keeps going without the screen; when idle it closes
    // and frees the camera
    servico?.aoMudar = null
    servico?.esconderPreview()   // the surface may only be destroyed after this, when we no longer hold the service
    unbindService(conexao)
    servico = null
  }

  @Deprecated("Still called while the app does not opt in to predictive back")
  override fun onBackPressed() {
    if (servico?.aoVivo == true) {
      confirmarParada(R.string.confirmar_sair) { servico?.parar(); finish() }
    } else {
      @Suppress("DEPRECATION")
      super.onBackPressed()
    }
  }

  private fun abrirConfig() = startActivity(Intent(this, ConfigActivity::class.java))

  /** Stopping the camera by accident takes it off the show, so every way of stopping asks first */
  private fun confirmarParada(mensagem: Int, aoConfirmar: () -> Unit) {
    AlertDialog.Builder(this, android.R.style.Theme_Material_Dialog_Alert)
      .setTitle(getString(R.string.confirmar_titulo, servico?.config?.nome?.uppercase(Locale.ROOT) ?: ""))
      .setMessage(mensagem)
      .setPositiveButton(R.string.continuar_ao_vivo, null)
      .setNegativeButton(R.string.parar) { _, _ -> aoConfirmar() }
      .show()
  }

  override fun onResume() {
    super.onResume()
    telaCheia()
    relogio.post(tique)
    relogio.post(medidor)
    if (!temPermissoes()) {
      requestPermissions(arrayOf(Manifest.permission.CAMERA, Manifest.permission.RECORD_AUDIO), PEDIDO_PERMISSOES)
      return
    }
    pedirNotificacoes()
    prepararSePreciso()
  }

  override fun onPause() {
    super.onPause()
    relogio.removeCallbacks(tique)
    relogio.removeCallbacks(medidor)
  }

  override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
    super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    if (requestCode != PEDIDO_PERMISSOES) return
    if (temPermissoes()) {
      prepararSePreciso()
      pedirNotificacoes()
    } else {
      txtInfo.text = getString(R.string.sem_permissao)
    }
  }

  private fun temPermissoes() = Build.VERSION.SDK_INT < Build.VERSION_CODES.M ||
      (checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED &&
          checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED)

  /** Android 13+: without it the "on air" notification is hidden. Streaming works either way, so ask only once */
  private fun pedirNotificacoes() {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU || pediuNotificacoes) return
    if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) return
    pediuNotificacoes = true
    requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), PEDIDO_NOTIFICACOES)
  }

  /** The settings may have changed in ConfigActivity: the camera is reopened while not on air */
  private fun prepararSePreciso() {
    val s = servico ?: return
    if (!temPermissoes() || s.aoVivo) return
    val nova = Config.carregar(this)
    if (!s.pronto || nova != s.config) {
      s.preparar(nova)
      if (superficiePronta) s.mostrarPreview(preview)
    }
  }

  private fun atualizarTela() {
    val s = servico
    val estado = s?.estado ?: Estado.PARADO
    val (texto, cor) = when (estado) {
      Estado.PARADO -> R.string.estado_parado to R.color.muted
      Estado.CONECTANDO -> R.string.estado_conectando to R.color.warning
      Estado.AO_VIVO -> R.string.estado_ao_vivo to R.color.danger
      Estado.RECONECTANDO -> R.string.estado_reconectando to R.color.warning
    }
    txtEstado.setText(texto)
    txtEstado.setTextColor(getColor(cor))
    bTransmitir.setText(if (estado == Estado.PARADO) R.string.transmitir else R.string.parar)
    bTransmitir.isActivated = estado != Estado.PARADO
    bTransmitir.isEnabled = s?.pronto == true
    if (estado == Estado.PARADO) txtTempo.text = ""
    if (s == null) return
    txtNome.text = s.config?.nome?.uppercase(Locale.ROOT) ?: ""
    txtInfo.text = s.info
    bMudo.setText(if (s.mudo) R.string.mic_mudo else R.string.mic_ligado)
    bMudo.isActivated = s.mudo
    atualizarAjustesDeSom(s)
    atualizarTempo()
    atualizarMicrofone()
  }

  override fun onSaveInstanceState(estado: Bundle) {
    super.onSaveInstanceState(estado)
    estado.putBoolean(ESTADO_ABERTO, aberto)
  }

  /** Shows or hides the whole panel and the buttons; the title line always stays */
  private fun mostrarControles(mostrar: Boolean) {
    aberto = mostrar
    val v = if (mostrar) View.VISIBLE else View.GONE
    detalhes.visibility = v
    botoes.visibility = v
    txtSeta.setText(if (mostrar) R.string.seta_aberto else R.string.seta_fechado)
    atualizarAlerta()
  }

  /**
   * With the controls hidden, the title line still shows any problem in red, so the operator does not
   * have to open the panel to find out. With them open, the panel already shows it.
   */
  private fun atualizarAlerta() {
    val texto = listOfNotNull(alertaSom, if (alertaMic) getString(R.string.alerta_mic_ignorado) else null)
      .joinToString(" · ")
    val visivel = !aberto && texto.isNotEmpty()
    if (txtAlerta.text.toString() != texto) txtAlerta.text = texto   // called 10 times a second: avoid relayouts
    val v = if (visivel) View.VISIBLE else View.GONE
    if (txtAlerta.visibility != v) txtAlerta.visibility = v
  }

  private fun mudarVolume(direcao: Int) {
    servico?.mudarVolume(direcao)
  }

  /**
   * The phone's own volume keys change the MICROPHONE volume while RoboCam is open, so the operator can
   * adjust it by feel during an interview. RoboCam plays no sound, so nothing is lost.
   */
  override fun onKeyDown(keyCode: Int, event: KeyEvent): Boolean {
    val direcao = direcaoDaTecla(keyCode) ?: return super.onKeyDown(keyCode, event)
    // Held down: one step about every quarter second instead of racing to the end of the list
    if (event.repeatCount % REPETICOES_POR_PASSO == 0) mudarVolume(direcao)
    return true
  }

  override fun onKeyUp(keyCode: Int, event: KeyEvent): Boolean =
    direcaoDaTecla(keyCode) != null || super.onKeyUp(keyCode, event)

  private fun direcaoDaTecla(keyCode: Int): Int? = when {
    servico == null -> null
    keyCode == KeyEvent.KEYCODE_VOLUME_UP -> +1
    keyCode == KeyEvent.KEYCODE_VOLUME_DOWN -> -1
    else -> null
  }

  private fun atualizarAjustesDeSom(s: Transmissao) {
    val pct = s.volumePct
    txtVolume.text = getString(R.string.volume, pct)
    txtVolume.setTextColor(getColor(if (pct == 100) R.color.text else R.color.accent))
    bVolMenos.isEnabled = pct > TratamentoAudio.VOLUMES.first()
    bVolMais.isEnabled = pct < TratamentoAudio.VOLUMES.last()
    bFiltro.setText(s.filtro.rotulo)
    bFiltro.setTextColor(getColor(if (s.filtro == TratamentoAudio.Filtro.DESLIGADO) R.color.text else R.color.accent))
  }

  private fun atualizarTempo() {
    val s = servico ?: return
    if (s.estado != Estado.AO_VIVO) return
    val seg = (SystemClock.elapsedRealtime() - s.inicioAoVivo) / 1000
    txtTempo.text = String.format(Locale.ROOT, "%02d:%02d:%02d", seg / 3600, (seg / 60) % 60, seg % 60)
  }

  /**
   * Which microphone goes on air. While streaming it is the one Android really records from (Android 7+);
   * stopped, the one that will be used. Red when an external one is plugged in but Android ignores it.
   */
  private fun atualizarMicrofone() {
    val s = servico
    if (s == null || Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
      txtMic.text = ""
      alertaMic = false
      atualizarAlerta()
      return
    }
    val externo = s.micExterno
    val emUso = if (s.aoVivo) s.micEmUso else null
    val (texto, cor) = when {
      emUso != null && externo != null && emUso.type == AudioDeviceInfo.TYPE_BUILTIN_MIC ->
        getString(R.string.mic_ignorado, nomeMic(externo), nomeMic(emUso)) to R.color.danger
      emUso != null -> nomeMic(emUso) to (if (emUso.type == AudioDeviceInfo.TYPE_BUILTIN_MIC) R.color.muted else R.color.success)
      externo != null -> nomeMic(externo) to R.color.success
      else -> getString(R.string.mic_interno) to R.color.muted
    }
    txtMic.text = texto
    txtMic.setTextColor(getColor(cor))
    alertaMic = cor == R.color.danger
    atualizarAlerta()
  }

  private fun nomeMic(d: AudioDeviceInfo): String = when (d.type) {
    AudioDeviceInfo.TYPE_BUILTIN_MIC -> getString(R.string.mic_interno)
    AudioDeviceInfo.TYPE_USB_DEVICE, AudioDeviceInfo.TYPE_USB_HEADSET -> getString(R.string.mic_usb, d.productName)
    AudioDeviceInfo.TYPE_WIRED_HEADSET -> getString(R.string.mic_fio)
    AudioDeviceInfo.TYPE_BLUETOOTH_SCO -> getString(R.string.mic_bluetooth)
    else -> getString(R.string.mic_outro, d.productName)
  }

  /** Level bar and its warnings, ten times per second */
  private fun atualizarNivel() {
    val s = servico
    val db = if (s?.aoVivo == true) s.lerNivelDb() else null
    barraNivel.mostrar(if (s?.mudo == true) null else db)   // muted: nothing goes on air, the bar empties
    val agora = SystemClock.elapsedRealtime()
    if (s == null || !s.aoVivo) {
      silencioDesde = 0L
      mostrarNivel(getString(R.string.nivel_parado), R.color.muted)
      return
    }
    if (s.mudo) {
      silencioDesde = 0L
      mostrarNivel(getString(R.string.nivel_mudo), R.color.danger, alerta = true)
      return
    }
    if (db == null) return   // no sound read since the last time: keep the text
    if (db > ALTO_DEMAIS_DB) altoAte = agora + MOSTRA_ALTO_MS
    if (db < SEM_SOM_DB) {
      if (silencioDesde == 0L) silencioDesde = agora
    } else {
      silencioDesde = 0L
    }
    when {
      agora < altoAte -> mostrarNivel(getString(R.string.nivel_estourando), R.color.danger, alerta = true)
      silencioDesde != 0L && agora - silencioDesde > SEM_SOM_MS ->
        mostrarNivel(getString(R.string.nivel_sem_som), R.color.danger, alerta = true)
      else -> mostrarNivel(
        getString(R.string.nivel_db, db.toInt()),
        when {
          db > -3f -> R.color.danger
          db > -12f -> R.color.accent
          else -> R.color.success
        },
      )
    }
  }

  /** [alerta]: the same text again when it is a problem, for the title line while the controls are hidden */
  private fun mostrarNivel(texto: String, cor: Int, alerta: Boolean = false) {
    txtNivel.text = texto
    txtNivel.setTextColor(getColor(cor))
    alertaSom = if (alerta) texto else null
    atualizarAlerta()
  }

  private fun telaCheia() {
    @Suppress("DEPRECATION")
    window.decorView.systemUiVisibility = (View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY
        or View.SYSTEM_UI_FLAG_FULLSCREEN or View.SYSTEM_UI_FLAG_HIDE_NAVIGATION
        or View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN or View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION
        or View.SYSTEM_UI_FLAG_LAYOUT_STABLE)
  }

  // SurfaceHolder.Callback

  override fun surfaceCreated(holder: SurfaceHolder) {
    superficiePronta = true
    servico?.mostrarPreview(preview)
  }

  override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) {
    servico?.ajustarPreview(width, height)
  }

  override fun surfaceDestroyed(holder: SurfaceHolder) {
    superficiePronta = false
    servico?.esconderPreview()
  }
}
