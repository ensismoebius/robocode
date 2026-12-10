#!/usr/bin/env python3
"""Acha o computador central na rede, como o OBS Blade acha o OBS.

Só a MediaMTX do central responde ao primeiro pacote do aperto de mão SRT na porta das câmeras (8890):
é o mesmo "olá" do conferir-fontes.py, nada é transmitido. O endereço já conhecido é testado primeiro;
se ele não responde, todos os endereços da rede deste computador (o /24 de cada endereço privado) são
testados de uma vez (a rede inteira de cada placa, até /22: o roteador do evento usa /22) e o primeiro
que responde é o central.

Uso:
  achar-central.py [IP_PREFERIDO]
      escreve o IP do central e sai com 0; sai com 1 se ninguém responder.
  achar-central.py --abrir ARQUIVO_SERVICE_JSON -- COMANDO...
      o atalho do OBS: procura o central até ele aparecer, põe o IP dele no envio do perfil do OBS
      (service.json) e abre o COMANDO (o OBS) separado deste terminal.

Só a biblioteca padrão do Python: nada é instalado.
"""
import json
import os
import random
import re
import select
import socket
import struct
import subprocess
import sys
import time

PORTA = 8890
PADRAO = "192.168.68.10"


def pacote_ola():
    """Primeiro pacote do aperto de mão SRT (indução): é de controle, nada é transmitido."""
    cab = struct.pack(">IIII", 0x80000000, 0, 0, 0)
    cif = struct.pack(">IHHIIIIII", 4, 0, 2, random.getrandbits(31), 1500, 8192, 1, random.getrandbits(31), 0)
    return cab + cif + bytes([127, 0, 0, 1]) + bytes(12)


# Cada pacote para um endereço sem ninguém espera a resposta ARP (3 s) ocupando o buffer do socket:
# com mais de uns 200 num só socket, o envio trava. Por isso os endereços vão em grupos, um socket cada.
POR_SOCKET = 50


def responde(enderecos, porta=PORTA, espera=2.0):
    """O primeiro endereço cuja MediaMTX responde ao olá dentro do tempo, ou None."""
    if not enderecos:
        return None
    socks = []
    try:
        ola = pacote_ola()
        for i in range(0, len(enderecos), POR_SOCKET):
            s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
            socks.append(s)
            for ip in enderecos[i:i + POR_SOCKET]:
                try:
                    s.sendto(ola, (ip, porta))
                except OSError:
                    pass  # endereço sem rota: os outros ainda são testados
        fim = time.monotonic() + espera
        while True:
            falta = fim - time.monotonic()
            if falta <= 0:
                return None
            prontos, _, _ = select.select(socks, [], [], falta)
            for s in prontos:
                try:
                    dados, (ip, _) = s.recvfrom(2048)
                except OSError:
                    continue
                if len(dados) >= 24 and dados[0] == 0x80:
                    return ip
    finally:
        for s in socks:
            s.close()


def meus_enderecos():
    """Os endereços IPv4 privados deste computador na rede do roteador (cabo ou Wi-Fi), como "IP/prefixo".

    Só as placas da rota padrão: as redes internas (Docker, máquinas virtuais) ficam de fora."""
    ips = []
    try:
        rotas = subprocess.run(["ip", "-4", "route", "show", "default"], capture_output=True, text=True, timeout=5).stdout
        for placa in dict.fromkeys(re.findall(r" dev (\S+)", rotas)):
            saida = subprocess.run(["ip", "-4", "-o", "addr", "show", "dev", placa, "scope", "global"], capture_output=True, text=True, timeout=5).stdout
            ips += [f"{ip}/{n}" for ip, n in re.findall(r"inet (\d+\.\d+\.\d+\.\d+)/(\d+)", saida)]
    except (OSError, subprocess.SubprocessError):
        pass
    if not ips:
        # Sem o comando ip: o endereço que o sistema usaria para sair (nada é enviado)
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        try:
            s.connect((PADRAO, PORTA))
            ips = [s.getsockname()[0] + "/24"]
        except OSError:
            pass
        finally:
            s.close()
    privados = ("10.", "192.168.") + tuple(f"172.{n}." for n in range(16, 32))
    return [ip for ip in ips if ip.startswith(privados)]


MAIOR_REDE = 22  # no máximo 1022 endereços: uma rede maior que /22 é varrida só nos /22 de cada placa


def enderecos_da_rede(meus):
    """Os outros endereços da rede de cada endereço deste computador ("IP/prefixo"; sem prefixo, /24)."""
    todos = []
    for meu in meus:
        ip, _, prefixo = meu.partition("/")
        bits = max(int(prefixo or 24), MAIOR_REDE)
        numero = struct.unpack(">I", socket.inet_aton(ip))[0]
        mascara = (0xFFFFFFFF << (32 - bits)) & 0xFFFFFFFF
        rede = numero & mascara
        for n in range(rede + 1, rede + (1 << (32 - bits)) - 1):
            outro = socket.inet_ntoa(struct.pack(">I", n))
            if n != numero and outro not in todos:
                todos.append(outro)
    return todos


def achar_central(preferido=PADRAO, porta=PORTA):
    """O IP do central: o preferido, se responder; senão o primeiro da rede que responder; None se nenhum."""
    if preferido and responde([preferido], porta, 1.2):
        return preferido
    return responde([ip for ip in enderecos_da_rede(meus_enderecos()) if ip != preferido], porta, 2.0)


def ip_do_envio(servico):
    """O IP do central gravado no envio do perfil do OBS (srt://IP:porta?...)."""
    m = re.match(r"srt://([^:/?]+)", servico.get("settings", {}).get("server", ""))
    return m.group(1) if m else PADRAO


def abrir(arquivo, comando):
    with open(arquivo, encoding="utf-8") as a:
        servico = json.load(a)
    conhecido = ip_do_envio(servico)
    print("Procurando o computador central na rede...", flush=True)
    avisou = False
    while True:
        ip = achar_central(conhecido)
        if ip:
            break
        if not avisou:
            print("Ainda não achei o central. Ligue o computador central e abra a MediaMTX nele:")
            print("o OBS abre sozinho assim que o central aparecer. (Feche esta janela para desistir.)", flush=True)
            avisou = True
        time.sleep(2)
    if ip != conhecido:
        servico["settings"]["server"] = re.sub(r"^srt://[^:/?]+", f"srt://{ip}", servico["settings"]["server"])
        with open(arquivo, "w", encoding="utf-8") as a:
            json.dump(servico, a)
        print(f"O central mudou de endereço: agora é {ip}.")
    print(f"Central em {ip}. Abrindo o OBS...", flush=True)
    # Separado deste terminal: fechá-lo não fecha o OBS
    subprocess.Popen(comando, start_new_session=True, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    time.sleep(1)
    return 0


def main():
    args = sys.argv[1:]
    if args[:1] == ["--abrir"]:
        if len(args) < 4 or args[2] != "--":
            print(__doc__)
            return 2
        return abrir(args[1], args[3:])
    ip = achar_central(args[0] if args else PADRAO)
    if ip:
        print(ip)
        return 0
    return 1


if __name__ == "__main__":
    sys.exit(main())
