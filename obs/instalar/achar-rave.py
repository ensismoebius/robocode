#!/usr/bin/env python3
"""Acha o Raspberry Pi da Rave na rede, como o achar-central.py acha o central.

O rave.py do Pi responde "robocode-rave <nome>" a um "robocode-rave?" na porta UDP 1935 (nada é
transmitido). O endereço já conhecido é testado primeiro; se ele não responde, todos os endereços da
rede deste computador são testados de uma vez (até /22).

Uso:
  achar-rave.py [IP_PREFERIDO]
      escreve o IP do Pi e sai com 0; sai com 1 se ninguém responder.
  achar-rave.py --abrir COLECAO_JSON -- COMANDO...
      o atalho do OBS central: procura o Pi (no máximo uns 3 s), põe o IP dele no script
      rave-raspberry.lua da coleção do OBS, se mudou, e abre o COMANDO (o OBS). Se o Pi não
      responder, ou se o OBS já estiver aberto, não mexe em nada e abre o OBS do mesmo jeito.

Só a biblioteca padrão do Python: nada é instalado.
"""
import importlib.util
import json
import os
import select
import socket
import subprocess
import sys
import time

PORTA = 1935
PADRAO = "192.168.0.8"
OLA = b"robocode-rave?"
POR_SOCKET = 50   # como no achar-central.py: endereços sem ninguém travam um socket com muitos envios

_spec = importlib.util.spec_from_file_location(
    "achar_central", os.path.join(os.path.dirname(os.path.abspath(__file__)), "achar-central.py"))
achar_central = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(achar_central)


def responde(enderecos, espera=2.0):
    """O primeiro endereço cujo rave.py responde ao olá dentro do tempo, ou None."""
    socks = []
    try:
        for i in range(0, len(enderecos), POR_SOCKET):
            s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
            socks.append(s)
            for ip in enderecos[i:i + POR_SOCKET]:
                try:
                    s.sendto(OLA, (ip, PORTA))
                except OSError:
                    pass
        fim = time.monotonic() + espera
        while socks:
            falta = fim - time.monotonic()
            if falta <= 0:
                return None
            prontos, _, _ = select.select(socks, [], [], falta)
            for s in prontos:
                try:
                    dados, (ip, _) = s.recvfrom(256)
                except OSError:
                    continue
                if dados.startswith(b"robocode-rave "):
                    return ip
        return None
    finally:
        for s in socks:
            s.close()


def achar_rave(preferido=PADRAO):
    if preferido and responde([preferido], 1.0):
        return preferido
    rede = achar_central.enderecos_da_rede(achar_central.meus_enderecos())
    return responde([ip for ip in rede if ip != preferido], 2.0)


def obs_aberto():
    try:
        return subprocess.run(["pgrep", "-x", "obs"], capture_output=True, timeout=5).returncode == 0
    except (OSError, subprocess.SubprocessError):
        return False


def entrada_do_script(colecao):
    for s in colecao.get("modules", {}).get("scripts-tool", []):
        if "rave-raspberry" in s.get("path", ""):
            return s
    return None


def abrir(arquivo, comando):
    try:
        if not obs_aberto():
            with open(arquivo, encoding="utf-8") as a:
                colecao = json.load(a)
            entrada = entrada_do_script(colecao)
            if entrada is not None and entrada.get("settings", {}).get("ligado", True):
                conhecido = entrada.setdefault("settings", {}).get("ip", PADRAO)
                ip = achar_rave(conhecido)
                if ip and ip != conhecido:
                    entrada["settings"]["ip"] = ip
                    temp = arquivo + ".tmp"
                    with open(temp, "w", encoding="utf-8") as a:
                        json.dump(colecao, a, ensure_ascii=False, indent=4)
                    os.replace(temp, arquivo)
                    print(f"Raspberry Pi da Rave mudou de endereço: agora é {ip}.", flush=True)
    except (OSError, ValueError) as e:
        print(f"Não deu para procurar o Raspberry Pi da Rave ({e}); abrindo o OBS assim mesmo.", flush=True)
    # Separado deste processo: o OBS fica aberto sozinho
    subprocess.Popen(comando, start_new_session=True, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    return 0


def main():
    args = sys.argv[1:]
    if args[:1] == ["--abrir"]:
        if len(args) < 4 or args[2] != "--":
            print(__doc__)
            return 2
        return abrir(args[1], args[3:])
    ip = achar_rave(args[0] if args else PADRAO)
    if ip:
        print(ip)
        return 0
    return 1


if __name__ == "__main__":
    sys.exit(main())
