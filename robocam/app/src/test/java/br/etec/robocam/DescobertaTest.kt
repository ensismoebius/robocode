package br.etec.robocam

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress

class DescobertaTest {

  /** A MediaMTX that only answers the SRT hello, on a free port of this computer */
  private fun centralFalso(): DatagramSocket {
    val s = DatagramSocket(0, InetAddress.getByName("127.0.0.1"))
    Thread {
      val b = ByteArray(2048)
      try {
        while (true) {
          val p = DatagramPacket(b, b.size)
          s.receive(p)
          if (Descoberta.ehRespostaSrt(b, p.length)) {
            val resposta = Descoberta.pacoteOla()
            s.send(DatagramPacket(resposta, resposta.size, p.address, p.port))
          }
        }
      } catch (e: Exception) {
        // closed at the end of the test
      }
    }.start()
    return s
  }

  @Test
  fun theHelloIsAnSrtHandshakeControlPacket() {
    val p = Descoberta.pacoteOla()
    assertEquals(64, p.size)
    assertTrue(Descoberta.ehRespostaSrt(p, p.size))
    assertEquals(4, p[19].toInt())    // version 4
    assertEquals(1, p[39].toInt())    // induction
    assertFalse(Descoberta.ehRespostaSrt(ByteArray(24), 24))
    assertFalse(Descoberta.ehRespostaSrt(p, 20))
  }

  @Test
  fun aSlash22NetworkIsSearchedWholeAndALargerOneOnlyInItsSlash22() {
    val rede = Descoberta.enderecosDaRede(listOf("192.168.68.50/22"))
    assertEquals(1021, rede.size)
    assertEquals("192.168.68.1", rede.first())
    assertEquals("192.168.71.254", rede.last())
    assertFalse("192.168.68.50" in rede)
    assertEquals(1021, Descoberta.enderecosDaRede(listOf("10.1.2.3/8")).size)
    assertEquals(253, Descoberta.enderecosDaRede(listOf("192.168.1.9/24")).size)
  }

  @Test
  fun theNetworkIsTheSlash24OfEachAddressWithoutTheOwnOne() {
    val rede = Descoberta.enderecosDaRede(listOf("192.168.68.37"))
    assertEquals(253, rede.size)
    assertEquals("192.168.68.1", rede.first())
    assertEquals("192.168.68.254", rede.last())
    assertFalse("192.168.68.37" in rede)
    assertTrue(Descoberta.enderecosDaRede(listOf("not an ip")).isEmpty())
  }

  @Test
  fun theAddressWhoseMediaMtxAnswersIsTheCentral() {
    centralFalso().use { central ->
      // 127.0.0.2 does not answer; 127.0.0.1 does
      assertEquals("127.0.0.1", Descoberta.responde(listOf("127.0.0.2", "127.0.0.1"), central.localPort, 1500))
      assertEquals("127.0.0.1", Descoberta.acharCentral("127.0.0.1", central.localPort))
    }
  }

  @Test
  fun nobodyAnsweringIsNoCentral() {
    val livre = DatagramSocket(0).use { it.localPort }
    assertNull(Descoberta.responde(listOf("127.0.0.1"), livre, 500))
    assertNull(Descoberta.responde(emptyList(), livre, 500))
  }
}
