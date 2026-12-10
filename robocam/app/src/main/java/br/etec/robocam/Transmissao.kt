package br.etec.robocam

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.media.AudioRecordingConfiguration
import android.net.wifi.WifiManager
import android.os.Binder
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.util.Log
import android.view.SurfaceView
import com.pedro.common.ConnectChecker
import com.pedro.common.StreamingStatsReport
import com.pedro.encoder.input.sources.OrientationForced
import com.pedro.encoder.input.sources.audio.MicrophoneSource
import com.pedro.encoder.input.sources.video.Camera2Source
import com.pedro.library.generic.GenericStream
import com.pedro.library.util.QueueAwareBitrateAdapter
import java.util.Locale
import kotlin.math.roundToInt

/**
 * Owns the camera, the microphone and the SRT connection.
 *
 * The screen (MainActivity) only shows the preview and the buttons. While on air this service runs in the
 * foreground with a notification, so Android keeps the camera and the microphone working when another app
 * (OBS Blade, for example) is opened on top or the screen turns off.
 */
class Transmissao : Service(), ConnectChecker {

  enum class Estado { PARADO, CONECTANDO, AO_VIVO, RECONECTANDO }

  inner class Ligacao : Binder() {
    val servico: Transmissao get() = this@Transmissao
  }

  private companion object {
    const val TAG = "RoboCam"
    const val AUDIO_BITRATE = 96_000   // one mono channel: the mics are mono, stereo would only waste data
    const val ESPERA_RECONEXAO_MS = 2000L
    const val CANAL = "transmissao"
    const val NOTIFICACAO = 1
    const val ACAO_VOL_MENOS = "br.etec.robocam.VOL_MENOS"
    const val ACAO_VOL_MAIS = "br.etec.robocam.VOL_MAIS"
  }

  var config: Config? = null
    private set
  var estado = Estado.PARADO
    private set
  /** elapsedRealtime() when the stream went on air, for the clock on the screen */
  var inicioAoVivo = 0L
    private set
  /** Line of details under the buttons */
  var info = ""
    private set
  val pronto get() = stream != null
  val aoVivo get() = querTransmitir
  val mudo get() = (stream?.audioSource as? MicrophoneSource)?.isMuted() == true
  /** External microphone plugged in (USB-C, P2 or the receiver of a wireless kit), if any: RoboCam uses it */
  var micExterno: AudioDeviceInfo? = null
    private set
  /** Microphone Android is really recording from while on air (Android 7+); null when unknown */
  var micEmUso: AudioDeviceInfo? = null
    private set

  /** Called on the main thread whenever something on the screen must change */
  var aoMudar: (() -> Unit)? = null

  private var stream: GenericStream? = null
  private var adaptador: QueueAwareBitrateAdapter? = null
  private var querTransmitir = false
  private var travaCpu: PowerManager.WakeLock? = null
  private val travasWifi = mutableListOf<WifiManager.WifiLock>()
  private val principal = Handler(Looper.getMainLooper())
  private val som = TratamentoAudio()
  /** True while the central is being looked for on the network (see [procurarCentral]) */
  private var procurando = false
  /** Wall-clock time the notification's chronometer counts from; kept so updates do not reset it */
  private var inicioNotificacao = 0L
  private val audio by lazy { getSystemService(AudioManager::class.java) }

  /** Plugging or unplugging a microphone, even on air, switches to it at once */
  private val vigiaMicrofones by lazy {
    object : AudioDeviceCallback() {
      override fun onAudioDevicesAdded(adicionados: Array<out AudioDeviceInfo>) = escolherMicrofone()
      override fun onAudioDevicesRemoved(removidos: Array<out AudioDeviceInfo>) = escolherMicrofone()
    }
  }

  private val vigiaGravacao by lazy {
    object : AudioManager.AudioRecordingCallback() {
      override fun onRecordingConfigChanged(configs: MutableList<AudioRecordingConfiguration>) = lerMicEmUso(configs)
    }
  }

  override fun onCreate() {
    super.onCreate()
    som.ganho = Config.lerVolume(this) / 100f
    som.filtro = Config.lerFiltro(this)
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) audio.registerAudioDeviceCallback(vigiaMicrofones, principal)
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) audio.registerAudioRecordingCallback(vigiaGravacao, principal)
  }

  override fun onBind(intent: Intent): IBinder = Ligacao()

  // Only started while on air; if Android kills the process the operator presses TRANSMITIR again.
  // The − and + buttons on the notification also arrive here, so the volume changes with any app in front.
  override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
    when (intent?.action) {
      ACAO_VOL_MENOS -> mudarVolume(-1)
      ACAO_VOL_MAIS -> mudarVolume(+1)
    }
    if (!querTransmitir) stopSelf(startId)   // a late tap after PARAR must not keep the service running
    return START_NOT_STICKY
  }

  override fun onDestroy() {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) audio.unregisterAudioDeviceCallback(vigiaMicrofones)
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) audio.unregisterAudioRecordingCallback(vigiaGravacao)
    querTransmitir = false
    liberarTravas()
    stream?.release()
    stream = null
    super.onDestroy()
  }

  /** Opens the camera with new settings. Refused while on air: the operator must stop first */
  fun preparar(c: Config): Boolean {
    if (querTransmitir) return false
    stream?.release()
    stream = null
    val s = GenericStream(this, this)
    // Always landscape, as the screen is: left to itself RootEncoder follows the shape of the window, and with the
    // screen split in two (RoboCam beside OBS Blade) it drew the camera as portrait, squeezed into the 16:9 video
    s.getGlInterface().forceOrientation(OrientationForced.LANDSCAPE)
    if (c.cameraFrontal) (s.videoSource as? Camera2Source)?.switchCamera()
    val ok = try {
      s.prepareVideo(c.largura, c.altura, c.bitrateKbps * 1000, fps = c.fps, iFrameInterval = 1) &&
          // false = mono; no echo canceller (nothing plays from the phone); Android noise reduction if chosen
          s.prepareAudio(48000, false, AUDIO_BITRATE, false, c.reducaoRuido)
    } catch (e: IllegalArgumentException) {
      false
    }
    config = c
    if (!ok) {
      s.release()
      info = getString(R.string.erro_preparar, c.largura, c.altura)
      avisar()
      return false
    }
    s.getStreamClient().setReTries(Int.MAX_VALUE)
    (s.audioSource as? MicrophoneSource)?.setAudioEffect(som)
    stream = s
    escolherMicrofone()
    adaptador = if (c.adaptativo) {
      val max = c.bitrateKbps * 1000 + AUDIO_BITRATE
      QueueAwareBitrateAdapter(max, 500_000 + AUDIO_BITRATE) { s.setVideoBitrateOnFly(it - AUDIO_BITRATE) }
    } else null
    info = infoParado(c)
    avisar()
    return true
  }

  fun mostrarPreview(superficie: SurfaceView) {
    stream?.let { if (!it.isOnPreview) it.startPreview(superficie) }
  }

  fun ajustarPreview(largura: Int, altura: Int) {
    stream?.getGlInterface()?.setPreviewResolution(largura, altura)
  }

  /** The camera keeps running without a preview while on air (RootEncoder only stops it when idle) */
  fun esconderPreview() {
    stream?.let { if (it.isOnPreview) it.stopPreview() }
  }

  /** Must be called with the RoboCam screen in front: Android only lets a camera service start from there */
  fun transmitir() {
    val s = stream ?: return
    val c = config ?: return
    // Started (not only bound): the service survives when the screen goes away
    startService(Intent(this, Transmissao::class.java))
    entrarEmPrimeiroPlano(c)
    travar()
    querTransmitir = true
    adaptador?.reset()
    info = getString(R.string.info_procurando)
    mudar(Estado.CONECTANDO)
    // The central may have another address today: it is looked for first, as OBS Blade does
    procurarCentral { _ -> s.startStream(config!!.url()) }
  }

  /**
   * Looks for the central on the network, away from the main thread, and keeps its address in the settings when it
   * changed. [depois] runs on the main thread with the new address (null when it did not change or was not found),
   * only if the operator still wants to be on air.
   */
  private fun procurarCentral(depois: (String?) -> Unit) {
    val c = config ?: return
    if (procurando) return
    procurando = true
    Thread({
      val achado = Descoberta.acharCentral(c.servidor, c.porta)
      principal.post {
        procurando = false
        if (!querTransmitir) return@post
        val atual = config ?: return@post
        val novo = if (achado != null && achado != atual.servidor) achado else null
        if (novo != null) {
          config = atual.copy(servidor = novo).also { it.salvar(this) }
          info = getString(R.string.info_achado, novo)
          avisar()
        }
        depois(novo)
      }
    }, "procura-central").start()
  }

  fun parar() {
    querTransmitir = false
    stream?.stopStream()
    liberarTravas()
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
      stopForeground(STOP_FOREGROUND_REMOVE)
    } else {
      @Suppress("DEPRECATION")
      stopForeground(true)
    }
    stopSelf()   // stays alive while the screen is still bound to it
    config?.let { info = infoParado(it) }
    mudar(Estado.PARADO)
  }

  fun alternarMudo() {
    val mic = stream?.audioSource as? MicrophoneSource ?: return
    if (mic.isMuted()) mic.unMute() else mic.mute()
    avisar()
    atualizarNotificacao()
  }

  fun trocarCamera() {
    (stream?.videoSource as? Camera2Source)?.switchCamera()
  }

  /** Loudest sound sent since the last call, in dBFS; null while the microphone is not running */
  fun lerNivelDb(): Float? = som.lerPicoDb()

  /** Microphone volume in percent; takes effect at once, even on air, and is remembered */
  val volumePct get() = (som.ganho * 100).roundToInt()

  fun definirVolume(pct: Int) {
    som.ganho = pct / 100f
    Config.salvarVolume(this, pct)
    avisar()
    atualizarNotificacao()
  }

  /** One step (about 3 dB) up (+1) or down (-1) in [TratamentoAudio.VOLUMES]: screen, volume keys and notification */
  fun mudarVolume(direcao: Int) {
    val passos = TratamentoAudio.VOLUMES
    val atual = passos.indexOfFirst { it >= volumePct }.let { if (it < 0) passos.lastIndex else it }
    definirVolume(passos[(atual + direcao).coerceIn(0, passos.lastIndex)])
  }

  /** Noise filter; takes effect at once, even on air, and is remembered */
  val filtro get() = som.filtro

  fun definirFiltro(f: TratamentoAudio.Filtro) {
    som.filtro = f
    Config.salvarFiltro(this, f)
    avisar()
    atualizarNotificacao()
  }

  /**
   * Prefers an external microphone: USB-C (also wireless kit receivers), then P2 with a wire.
   * Bluetooth is not used: Android only gives it phone-call quality.
   * With none plugged in, Android records from the phone's own microphone.
   */
  private fun escolherMicrofone() {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
    val ordem = listOf(
      AudioDeviceInfo.TYPE_USB_HEADSET, AudioDeviceInfo.TYPE_USB_DEVICE,
      AudioDeviceInfo.TYPE_WIRED_HEADSET, AudioDeviceInfo.TYPE_LINE_ANALOG, AudioDeviceInfo.TYPE_LINE_DIGITAL,
    )
    micExterno = audio.getDevices(AudioManager.GET_DEVICES_INPUTS)
      .filter { it.type in ordem }
      .minByOrNull { ordem.indexOf(it.type) }
    (stream?.audioSource as? MicrophoneSource)?.setPreferredDevice(micExterno)
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) lerMicEmUso(audio.activeRecordingConfigurations)
    avisar()
  }

  private fun lerMicEmUso(configs: List<AudioRecordingConfiguration>) {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return
    // On air, RoboCam is the only app recording on this phone, so the first device is ours
    micEmUso = configs.firstNotNullOfOrNull { it.audioDevice }
    avisar()
  }

  private fun infoParado(c: Config) = getString(R.string.info_parado, c.largura, c.altura, c.fps, c.bitrateKbps, c.servidor)

  private fun mudar(novo: Estado) {
    estado = novo
    avisar()
  }

  private fun avisar() {
    aoMudar?.invoke()
  }

  // Foreground: notification + camera/microphone allowed in the background

  private fun entrarEmPrimeiroPlano(c: Config) {
    val gerenciador = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
      gerenciador.createNotificationChannel(
        NotificationChannel(CANAL, getString(R.string.canal_transmissao), NotificationManager.IMPORTANCE_LOW)
      )
    }
    inicioNotificacao = System.currentTimeMillis()
    val notificacao = montarNotificacao(c)
    try {
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
        startForeground(
          NOTIFICACAO, notificacao,
          ServiceInfo.FOREGROUND_SERVICE_TYPE_CAMERA or ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE,
        )
      } else {
        startForeground(NOTIFICACAO, notificacao)
      }
    } catch (e: RuntimeException) {
      // Still streams; it only stops if RoboCam leaves the screen
      Log.w(TAG, "startForeground falhou", e)
    }
  }

  /** "ao vivo" notification with the volume, the filter and − / + buttons that work with any app in front */
  private fun montarNotificacao(c: Config): Notification {
    val imutavel = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
    val abrir = PendingIntent.getActivity(
      this, 0,
      Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
      imutavel,
    )
    fun acao(qual: String, codigo: Int) =
      PendingIntent.getService(this, codigo, Intent(this, Transmissao::class.java).setAction(qual), imutavel)
    val construtor = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
      Notification.Builder(this, CANAL)
    } else {
      @Suppress("DEPRECATION")
      Notification.Builder(this)
    }
    val volume = if (mudo) getString(R.string.notificacao_mudo) else getString(R.string.volume, volumePct)
    construtor
      .setSmallIcon(R.drawable.ic_notificacao)
      .setContentTitle(getString(R.string.notificacao_titulo, c.nome.uppercase(Locale.ROOT)))
      .setContentText(getString(R.string.notificacao_texto, volume, getString(filtro.rotulo), c.servidor))
      .setContentIntent(abrir)
      .setOngoing(true)
      .setOnlyAlertOnce(true)
      .setWhen(inicioNotificacao)
      .setShowWhen(true)
      .setUsesChronometer(true)
    @Suppress("DEPRECATION")   // the replacement needs Android 6; this one works from Android 5
    construtor
      .addAction(R.drawable.ic_notificacao, getString(R.string.notificacao_vol_menos), acao(ACAO_VOL_MENOS, 1))
      .addAction(R.drawable.ic_notificacao, getString(R.string.notificacao_vol_mais), acao(ACAO_VOL_MAIS, 2))
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
      construtor.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
    }
    return construtor.build()
  }

  /** Shows the new volume, filter or mute on the notification; only while on air (otherwise there is none) */
  private fun atualizarNotificacao() {
    val c = config ?: return
    if (!querTransmitir) return
    try {
      (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).notify(NOTIFICACAO, montarNotificacao(c))
    } catch (e: RuntimeException) {
      Log.w(TAG, "notificação não atualizada", e)
    }
  }

  /** Keeps the CPU awake and the Wi-Fi out of power saving while the screen is off or another app is on top */
  private fun travar() {
    if (travaCpu == null) {
      travaCpu = getSystemService(PowerManager::class.java)
        .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "RoboCam:transmissao")
        .apply { setReferenceCounted(false); acquire() }
    }
    if (travasWifi.isEmpty()) {
      val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
      @Suppress("DEPRECATION")
      val modos = mutableListOf(WifiManager.WIFI_MODE_FULL_HIGH_PERF)
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) modos += WifiManager.WIFI_MODE_FULL_LOW_LATENCY
      for (modo in modos) {
        travasWifi += wifi.createWifiLock(modo, "RoboCam:wifi$modo").apply { setReferenceCounted(false); acquire() }
      }
    }
  }

  private fun liberarTravas() {
    travaCpu?.let { if (it.isHeld) it.release() }
    travaCpu = null
    travasWifi.forEach { if (it.isHeld) it.release() }
    travasWifi.clear()
  }

  // ConnectChecker: called from the streaming threads

  override fun onConnectionStarted(url: String) {}

  override fun onConnectionSuccess() {
    principal.post {
      inicioAoVivo = SystemClock.elapsedRealtime()
      mudar(Estado.AO_VIVO)
    }
  }

  override fun onConnectionFailed(reason: String) {
    principal.post {
      val s = stream ?: return@post
      if (!querTransmitir) return@post
      // Never gives up while the operator wants to be on air: the Wi-Fi may come back at any time
      info = getString(R.string.info_falha, reason)
      mudar(Estado.RECONECTANDO)
      if (procurando) return@post
      // The central may have come back with another address: looked for before each new try
      procurarCentral { novo ->
        if (novo != null) {
          s.stopStream()
          s.startStream(config!!.url())
        } else if (!s.getStreamClient().reTry(ESPERA_RECONEXAO_MS, reason)) {
          s.getStreamClient().setReTries(Int.MAX_VALUE)
          s.getStreamClient().reTry(ESPERA_RECONEXAO_MS, reason)
        }
      }
    }
  }

  override fun onDisconnect() {}

  override fun onAuthError() {
    principal.post {
      info = getString(R.string.info_falha, "auth")
      avisar()
    }
  }

  override fun onAuthSuccess() {}

  override fun onStreamingStats(report: StreamingStatsReport) {
    principal.post {
      adaptador?.onStreamingStats(report)
      if (estado == Estado.AO_VIVO) {
        info = getString(R.string.info_ao_vivo, report.smoothedBitrate / 1_000_000f, report.queueBytesOut / 1024)
        avisar()
      }
    }
  }
}

/** Text of the filter, on the button and on the notification */
val TratamentoAudio.Filtro.rotulo: Int
  get() = when (this) {
    TratamentoAudio.Filtro.DESLIGADO -> R.string.filtro_desligado
    TratamentoAudio.Filtro.LEVE -> R.string.filtro_leve
    TratamentoAudio.Filtro.FORTE -> R.string.filtro_forte
  }
