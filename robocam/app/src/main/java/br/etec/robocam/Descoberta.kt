package br.etec.robocam

import java.net.Inet4Address
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.NetworkInterface
import java.nio.ByteBuffer
import java.nio.channels.DatagramChannel
import java.nio.channels.SelectionKey
import java.nio.channels.Selector
import kotlin.random.Random

/**
 * Finds the broadcast computer (the central) on the network, the way OBS Blade finds OBS.
 *
 * Only the MediaMTX of the central answers the first packet of the SRT handshake on the port the cameras
 * use (8890): it is the same "hello" the install scripts send, nothing is transmitted. The address the phone
 * already knows is asked first; when it does not answer, every address of the phone's network (the network of
 * its Wi-Fi address) is asked at once, from a single socket, and the first one that answers is the central.
 */
object Descoberta {

  private const val ESPERA_DIRETA_MS = 1200
  private const val ESPERA_VARREDURA_MS = 2000
  private const val POR_SOCKET = 50
  private const val MAIOR_REDE = 22

  /** The address of the central: [preferido] if it answers, else the first that answers on the network; null when none does */
  fun acharCentral(preferido: String, porta: Int): String? {
    if (responde(listOf(preferido), porta, ESPERA_DIRETA_MS) != null) return preferido
    val rede = enderecosDaRede(meusEnderecos()).filter { it != preferido }
    return responde(rede, porta, ESPERA_VARREDURA_MS)
  }

  /**
   * The first of the addresses whose MediaMTX answers the SRT hello within the time, or null.
   *
   * Each packet to an address with nobody there waits for the ARP answer (3 s) holding the socket's buffer: past
   * some 200 on a single socket, sending blocks. So the addresses go in groups, one socket each, all read at once.
   */
  fun responde(enderecos: List<String>, porta: Int, esperaMs: Int): String? {
    if (enderecos.isEmpty()) return null
    val canais = mutableListOf<DatagramChannel>()
    val seletor = Selector.open()
    try {
      val ola = pacoteOla()
      for (grupo in enderecos.chunked(POR_SOCKET)) {
        val canal = DatagramChannel.open()
        canais += canal
        canal.configureBlocking(false)
        canal.register(seletor, SelectionKey.OP_READ)
        for (ip in grupo) {
          try {
            canal.send(ByteBuffer.wrap(ola), InetSocketAddress(InetAddress.getByName(ip), porta))
          } catch (e: Exception) {
            // an address the phone can not reach (no route): the others are still asked
          }
        }
      }
      val fim = System.currentTimeMillis() + esperaMs
      val buffer = ByteBuffer.allocate(2048)
      while (true) {
        val falta = fim - System.currentTimeMillis()
        if (falta <= 0) return null
        if (seletor.select(falta) == 0) continue
        for (chave in seletor.selectedKeys()) {
          buffer.clear()
          val de = try {
            (chave.channel() as DatagramChannel).receive(buffer) as? InetSocketAddress
          } catch (e: Exception) {
            null
          } ?: continue
          if (ehRespostaSrt(buffer.array(), buffer.position())) return de.address.hostAddress
        }
        seletor.selectedKeys().clear()
      }
    } finally {
      seletor.close()
      canais.forEach { it.close() }
    }
  }

  /** First packet of the SRT handshake (induction): a control packet, so nothing is transmitted */
  fun pacoteOla(): ByteArray {
    val p = ByteArray(64)
    fun por32(pos: Int, v: Long) {
      for (i in 0 until 4) p[pos + i] = ((v shr (24 - 8 * i)) and 0xFF).toByte()
    }
    p[0] = 0x80.toByte()                     // control packet, type 0 = handshake
    por32(16, 4)                             // version 4 (induction phase)
    por32(20, 2)                             // no encryption; extension field 2
    por32(24, Random.nextLong(0x7FFFFFFF))   // initial sequence number
    por32(28, 1500)                          // MTU
    por32(32, 8192)                          // flow window
    por32(36, 1)                             // handshake type 1 = induction
    por32(40, Random.nextLong(0x7FFFFFFF))   // socket id
    p[48] = 127; p[51] = 1                   // peer address
    return p
  }

  /** An SRT answer is a control packet with at least its header */
  fun ehRespostaSrt(dados: ByteArray, tamanho: Int) = tamanho >= 24 && dados[0] == 0x80.toByte()

  /**
   * The other addresses of the network of each address ("IP/prefix", /24 when without one). The event's router uses
   * a /22; a network larger than that is only searched in the /22 of the phone (at most 1022 addresses).
   */
  fun enderecosDaRede(meus: List<String>): List<String> {
    val todos = LinkedHashSet<String>()
    for (meu in meus) {
      val ip = meu.substringBefore('/')
      val partes = ip.split('.').mapNotNull { it.toIntOrNull() }
      if (partes.size != 4 || partes.any { it !in 0..255 }) continue
      val bits = maxOf(meu.substringAfter('/', "24").toIntOrNull() ?: 24, MAIOR_REDE)
      val numero = partes.fold(0L) { acc, parte -> (acc shl 8) or parte.toLong() }
      val mascara = (0xFFFFFFFFL shl (32 - bits)) and 0xFFFFFFFFL
      val rede = numero and mascara
      for (n in (rede + 1) until (rede + (1L shl (32 - bits)) - 1)) {
        if (n != numero) todos += listOf(24, 16, 8, 0).joinToString(".") { ((n shr it) and 0xFF).toString() }
      }
    }
    return todos.toList()
  }

  /** The private IPv4 addresses of the phone as "IP/prefix" (Wi-Fi, or USB/Ethernet), the mobile network left out */
  private fun meusEnderecos(): List<String> = try {
    NetworkInterface.getNetworkInterfaces().toList()
      .filter { it.isUp && !it.isLoopback && !it.name.startsWith("rmnet") && !it.name.startsWith("ccmni") }
      .flatMap { it.interfaceAddresses }
      .filter { (it.address as? Inet4Address)?.isSiteLocalAddress == true }
      .map { "${it.address.hostAddress}/${it.networkPrefixLength}" }
  } catch (e: Exception) {
    emptyList()
  }
}
