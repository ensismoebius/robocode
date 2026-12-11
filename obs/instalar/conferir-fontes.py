"""Conferência das fontes do OBS no Linux (o mesmo que conferir-fontes.ps1 faz no Windows).

Chamado por comentarista-linux.sh, batalhas-linux.sh e central-linux.sh (função conferir_fontes, em
comum-linux.sh). Só usa a biblioteca padrão do Python: nada a instalar.

Abre o OBS por alguns segundos, pergunta a ele (pelo obs-websocket, só nesta máquina) quais câmeras,
telas e microfones existem e testa cada um: tira uma foto da fonte e vê se não está preta; mede se o
microfone manda som. Fica com o primeiro que funciona e grava a escolha na coleção depois que o OBS
fecha (por cima do que ele salvou: assim fica guardada a permissão da tela no Wayland).

Uso: python3 conferir-fontes.py PEDIDO.json
  PEDIDO = {"perfil": "...", "colecao": "...", "cfg": "~/.config/obs-studio", "senha": "" (vazia: liga
            um websocket temporário e devolve a configuração de antes),
            "fontes": [{"nome": "Câmera", "tipo": "camera" | "tela" | "microfone" | "som-pc" | "pagina",
                        "preferir": "/dev/videoN" (câmera), "valor": "default" (microfone),
                        "so_este": true (microfone: não tentar outros), "opcional": true (só avisa)}]}
Também: python3 conferir-fontes.py --srt IP  -> código 0 se a MediaMTX desse IP responder ao SRT.

Saída: uma linha por fonte; código 0 se todas as obrigatórias funcionaram, 1 se não, 2 se não deu
para conversar com o OBS.
"""
import base64, hashlib, json, math, os, random, re, signal, socket, string, struct, subprocess, sys, tempfile, time, uuid, wave

PORTA = 4455
VIRTUAIS = re.compile(r"OBS Virtual|Virtual ?Cam|v4l2loopback|Dummy|DroidCam|Iriun|\bIR\b|Infrared|Infravermelho", re.I)
ACESO = 20             # brilho (0 a 255) a partir do qual um ponto da foto conta como aceso
IMAGEM_MINIMA = 2.0    # % de pontos acesos para contar como imagem (não basta o cursor do mouse)
SOM_MINIMO = 0.0000316 # -90 dB: um microfone de verdade sempre capta algum chiado; zero = sem som

VERDE, ROXO, VERMELHO, FIM = "\033[32m", "\033[35m", "\033[31m", "\033[0m"


def dizer(texto):
    print(texto, flush=True)


# --------------------------------------------------------------------------------------------------
# WebSocket mínimo (RFC 6455) e obs-websocket 5
# --------------------------------------------------------------------------------------------------
class Obs:
    def __init__(self, senha, segundos=60):
        fim = time.time() + segundos
        print("    esperando o OBS abrir e responder", end="", flush=True)
        while True:
            try:
                self.s = socket.create_connection(("127.0.0.1", PORTA), timeout=3)
                break
            except OSError:
                if time.time() > fim:
                    print(" sem resposta", flush=True)
                    raise
                print(".", end="", flush=True)
                time.sleep(0.8)
        print(" ok", flush=True)
        chave = base64.b64encode(os.urandom(16)).decode()
        self.s.sendall((f"GET / HTTP/1.1\r\nHost: 127.0.0.1:{PORTA}\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
                        f"Sec-WebSocket-Key: {chave}\r\nSec-WebSocket-Version: 13\r\n"
                        f"Sec-WebSocket-Protocol: obswebsocket.json\r\n\r\n").encode())
        cab = b""
        while b"\r\n\r\n" not in cab:
            pedaco = self.s.recv(4096)
            if not pedaco:
                raise OSError("o OBS fechou a conexão")
            cab += pedaco
        cab, self.sobra = cab.split(b"\r\n\r\n", 1)
        if b" 101 " not in cab.split(b"\r\n")[0]:
            raise OSError("o OBS recusou o websocket")
        self.medidores = {}
        ola = self.receber(5)
        d = {"rpcVersion": 1, "eventSubscriptions": 0}
        auth = (ola or {}).get("d", {}).get("authentication")
        if auth:
            segredo = base64.b64encode(hashlib.sha256((senha + auth["salt"]).encode()).digest()).decode()
            d["authentication"] = base64.b64encode(hashlib.sha256((segredo + auth["challenge"]).encode()).digest()).decode()
        self.enviar({"op": 1, "d": d})
        r = self.receber(5)
        if not r or r.get("op") != 2:
            raise OSError("senha do websocket recusada")

    def _ler(self, n, limite):
        while len(self.sobra) < n:
            self.s.settimeout(max(0.01, limite - time.time()))
            pedaco = self.s.recv(65536)
            if not pedaco:
                raise OSError("o OBS fechou a conexão")
            self.sobra += pedaco
        dados, self.sobra = self.sobra[:n], self.sobra[n:]
        return dados

    def _quadro(self, codigo, carga):
        cab = bytes([0x80 | codigo])
        n = len(carga)
        if n < 126:
            cab += bytes([0x80 | n])
        elif n < 65536:
            cab += bytes([0x80 | 126]) + struct.pack(">H", n)
        else:
            cab += bytes([0x80 | 127]) + struct.pack(">Q", n)
        mascara = os.urandom(4)
        self.s.sendall(cab + mascara + bytes(b ^ mascara[i % 4] for i, b in enumerate(carga)))

    def enviar(self, obj):
        self._quadro(0x1, json.dumps(obj).encode())

    def receber(self, segundos):
        """Próxima mensagem do OBS (anota os medidores de som pelo caminho), ou None."""
        limite = time.time() + segundos
        mensagem = b""
        try:
            while True:
                b1, b2 = self._ler(2, limite)
                n = b2 & 0x7F
                if n == 126:
                    n = struct.unpack(">H", self._ler(2, limite))[0]
                elif n == 127:
                    n = struct.unpack(">Q", self._ler(8, limite))[0]
                carga = self._ler(n, limite + 10)   # uma mensagem já começada chega inteira
                codigo = b1 & 0x0F
                if codigo == 0x9:
                    self._quadro(0xA, carga)
                    continue
                if codigo == 0x8:
                    return None
                if codigo in (0x1, 0x2, 0x0):
                    mensagem += carga
                    if not b1 & 0x80:
                        continue
                    m = json.loads(mensagem)
                    mensagem = b""
                    if m.get("op") == 5 and m["d"].get("eventType") == "InputVolumeMeters":
                        self._anotar(m["d"]["eventData"])
                        continue
                    return m
        except (socket.timeout, TimeoutError):
            return None

    def _anotar(self, dados):
        for e in dados.get("inputs", []):
            maximo = max([float(v) for canal in e.get("inputLevelsMul", []) for v in canal] or [0.0])
            if maximo > self.medidores.get(e["inputName"], -1):
                self.medidores[e["inputName"]] = maximo

    def escutar(self, segundos):
        fim = time.time() + segundos
        while time.time() < fim:
            self.receber(fim - time.time())

    def pedir(self, tipo, dados=None, segundos=10):
        rid = str(uuid.uuid4())
        d = {"requestType": tipo, "requestId": rid}
        if dados:
            d["requestData"] = dados
        self.enviar({"op": 6, "d": d})
        fim = time.time() + segundos
        while time.time() < fim:
            m = self.receber(fim - time.time())
            if m is None:
                return None
            if m.get("op") == 7 and m["d"].get("requestId") == rid:
                return m["d"]
        return None

    def ouvir_medidores(self, ligar):
        self.enviar({"op": 3, "d": {"eventSubscriptions": 65536 if ligar else 0}})
        self.escutar(0.3)

    def itens(self, fonte, propriedade):
        r = self.pedir("GetInputPropertiesListPropertyItems", {"inputName": fonte, "propertyName": propriedade})
        if not r or not r["requestStatus"]["result"]:
            return []
        return [i for i in r["responseData"]["propertyItems"] if i.get("itemEnabled", True) and str(i.get("itemValue", "")) != ""]

    def ajustar(self, fonte, ajustes):
        r = self.pedir("SetInputSettings", {"inputName": fonte, "inputSettings": ajustes, "overlay": True})
        return bool(r and r["requestStatus"]["result"])

    def ajustes(self, fonte):
        r = self.pedir("GetInputSettings", {"inputName": fonte})
        return r["responseData"]["inputSettings"] if r and r["requestStatus"]["result"] else {}

    def brilho(self, fonte):
        """% de pontos acesos numa foto pequena da fonte; -1 sem imagem; 0.5 = quase preta."""
        r = self.pedir("GetSourceScreenshot", {"sourceName": fonte, "imageFormat": "bmp", "imageWidth": 64, "imageHeight": 36})
        if not r or not r["requestStatus"]["result"]:
            return -1
        dados = base64.b64decode(r["responseData"]["imageData"].split(",", 1)[1])
        inicio = struct.unpack_from("<I", dados, 10)[0]
        largura, altura = struct.unpack_from("<ii", dados, 18)
        bpp = struct.unpack_from("<H", dados, 28)[0] // 8
        linha = (largura * bpp + 3) & ~3
        acesos = total = maximo = 0
        for y in range(0, abs(altura), 2):
            base = inicio + y * linha
            for x in range(0, largura, 2):
                p = base + x * bpp
                azul, verde, vermelho = dados[p], dados[p + 1], dados[p + 2]
                lum = (azul + verde + vermelho) / 3
                acesos += lum >= ACESO
                maximo = max(maximo, lum)
                total += 1
        pct = 100.0 * acesos / max(1, total)
        return 0.5 if pct == 0 and maximo > 3 else pct

    def esperar_imagem(self, fonte, segundos, contar=False):
        """contar: mostra na mesma linha quantos segundos ainda faltam (esperas longas não parecem travadas)."""
        melhor = -1
        fim = time.time() + segundos
        while True:
            b = self.brilho(fonte)
            melhor = max(melhor, b)
            if b >= IMAGEM_MINIMA or time.time() > fim:
                if contar:
                    print("\r" + " " * 60 + "\r", end="", flush=True)
                return melhor
            if contar:
                print(f"\r      esperando a tela ser compartilhada... faltam {max(0, int(fim - time.time())):3d} s ",
                      end="", flush=True)
            time.sleep(0.7)

    def nivel_de_som(self, fonte, segundos):
        self.medidores = {}
        self.escutar(segundos)
        return self.medidores.get(fonte, 0.0)

    def fechar(self):
        try:
            self._quadro(0x8, struct.pack(">H", 1000))
            self.s.close()
        except OSError:
            pass


# --------------------------------------------------------------------------------------------------
# Um teste para cada tipo de fonte
# --------------------------------------------------------------------------------------------------
def caminho_estavel(dispositivo):
    """/dev/videoN muda quando o computador liga de novo; /dev/v4l/by-id/... não."""
    pasta = "/dev/v4l/by-id"
    if os.path.isdir(pasta):
        for nome in sorted(os.listdir(pasta)):
            caminho = os.path.join(pasta, nome)
            if os.path.realpath(caminho) == os.path.realpath(dispositivo):
                return caminho
    return dispositivo


def camera(obs, f):
    itens = [i for i in obs.itens(f["nome"], "device_id") if "OBS Virtual" not in i["itemName"]]
    if not itens:
        return {"ok": False, "motivo": "o OBS não encontrou nenhuma câmera neste computador (está ligada?)"}
    pref = os.path.realpath(f.get("preferir") or "/nada")
    itens.sort(key=lambda i: (os.path.realpath(str(i["itemValue"])) != pref, bool(VIRTUAIS.search(i["itemName"]))))
    melhor = -1
    for i in itens:
        dizer(f"      testando a câmera '{i['itemName']}' ({i['itemValue']})...")
        obs.ajustar(f["nome"], {"device_id": str(i["itemValue"])})
        b = obs.esperar_imagem(f["nome"], 12)
        if b >= IMAGEM_MINIMA:
            # Guarda pelo caminho que não muda, mas só se o OBS também abrir a câmera por ele
            estavel = caminho_estavel(str(i["itemValue"]))
            if estavel != str(i["itemValue"]):
                obs.ajustar(f["nome"], {"device_id": estavel})
                if obs.esperar_imagem(f["nome"], 12) < IMAGEM_MINIMA:
                    estavel = str(i["itemValue"])
                    obs.ajustar(f["nome"], {"device_id": estavel})
            return {"ok": True, "escolha": i["itemName"], "ajustes": {"device_id": estavel}}
        melhor = max(melhor, b)
    obs.ajustar(f["nome"], {"device_id": str(itens[0]["itemValue"])})
    motivo = ("a imagem está quase preta: a câmera tem tampa ou botão de privacidade? Abra e rode de novo"
              if 0 < melhor < IMAGEM_MINIMA else "nenhuma câmera mandou imagem: feche outros programas que usem a câmera e rode de novo")
    return {"ok": False, "motivo": motivo, "ajustes": {"device_id": caminho_estavel(str(itens[0]["itemValue"]))}}


def tela(obs, f, tipo):
    if tipo == "xshm_input":
        cursor = obs.ajustes(f["nome"]).get("show_cursor", True)
        obs.ajustar(f["nome"], {"show_cursor": False})   # o OBS desenha o cursor mesmo sobre uma captura preta
        telas = obs.itens(f["nome"], "screen") or [{"itemName": "principal", "itemValue": 0}]
        for t in telas:
            dizer(f"      testando a tela '{t['itemName']}'...")
            obs.ajustar(f["nome"], {"screen": int(t["itemValue"])})
            if obs.esperar_imagem(f["nome"], 5) >= IMAGEM_MINIMA:
                obs.ajustar(f["nome"], {"show_cursor": cursor})
                return {"ok": True, "escolha": t["itemName"], "ajustes": {"screen": int(t["itemValue"])}}
        return {"ok": False, "motivo": "a captura da tela (X11) ficou preta"}
    # Wayland: o sistema pergunta qual tela compartilhar. Agora, e não no dia do evento.
    dizer(f"      {ROXO}Na janela do sistema que abriu, escolha a TELA INTEIRA, marque 'lembrar' (se houver){FIM}")
    dizer(f"      {ROXO}e clique em Compartilhar. Espero até 2 minutos.{FIM}")
    dizer(f"      {ROXO}Não achou a janela? Ela pode ter aberto atrás do terminal ou do OBS: procure na barra de tarefas.{FIM}")
    if obs.esperar_imagem(f["nome"], 120, contar=True) >= IMAGEM_MINIMA:
        return {"ok": True, "escolha": "tela escolhida na janela do sistema (fica lembrada)"}
    return {"ok": False, "motivo": "nenhuma tela foi compartilhada (a janela do sistema foi fechada ou não apareceu?)"}


def microfone(obs, f):
    ordem = [{"itemName": "padrão do sistema" if f.get("valor", "default") == "default" else f["valor"],
              "itemValue": f.get("valor", "default")}]
    if not f.get("so_este"):
        ordem += [i for i in obs.itens(f["nome"], "device_id") if str(i["itemValue"]) != ordem[0]["itemValue"]
                  and ".monitor" not in str(i["itemValue"])]
    obs.ouvir_medidores(True)
    try:
        for i in ordem:
            dizer(f"      ouvindo '{i['itemName']}'...")
            obs.ajustar(f["nome"], {"device_id": str(i["itemValue"])})
            obs.escutar(0.8)
            n = obs.nivel_de_som(f["nome"], 2.5)
            if n > SOM_MINIMO:
                return {"ok": True, "escolha": i["itemName"], "db": round(20 * math.log10(n)),
                        "ajustes": {"device_id": str(i["itemValue"])}}
    finally:
        obs.ouvir_medidores(False)
    obs.ajustar(f["nome"], {"device_id": str(ordem[0]["itemValue"])})
    return {"ok": False, "ajustes": {"device_id": str(ordem[0]["itemValue"])},
            "motivo": "nenhum microfone mandou som: está ligado e sem o botão de mudo?"}


def tocar_tom():
    arq = tempfile.NamedTemporaryFile(suffix=".wav", delete=False)
    with wave.open(arq, "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(48000)
        w.writeframes(b"".join(struct.pack("<h", int(3000 * math.sin(2 * math.pi * 660 * i / 48000))) for i in range(72000)))
    for prog in (["paplay", arq.name], ["pw-play", arq.name], ["aplay", "-q", arq.name]):
        try:
            return subprocess.Popen(prog, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL), arq.name
        except FileNotFoundError:
            continue
    return None, arq.name


def som_do_pc(obs, f):
    obs.ouvir_medidores(True)
    try:
        tocador, arq = tocar_tom()
        n = obs.nivel_de_som(f["nome"], 2.5)
        if tocador:
            tocador.wait(timeout=5)
        os.unlink(arq)
    finally:
        obs.ouvir_medidores(False)
    if n > SOM_MINIMO:
        return {"ok": True, "escolha": "saída de som padrão", "db": round(20 * math.log10(n))}
    return {"ok": False, "motivo": "o tom de teste não chegou ao OBS: o som está no mudo ou saindo por outro aparelho?"}


def pagina(obs, f):
    if obs.esperar_imagem(f["nome"], 10) >= IMAGEM_MINIMA:
        return {"ok": True, "escolha": "página carregada"}
    return {"ok": False, "motivo": "a página não apareceu (a pasta 'obs' foi copiada inteira?)"}


# --------------------------------------------------------------------------------------------------
# A conferência inteira
# --------------------------------------------------------------------------------------------------
def fontes_da_colecao(arq):
    with open(arq, encoding="utf-8") as a:
        d = json.load(a)
    todas = list(d.get("sources", []))
    todas += [v for k, v in d.items() if re.match(r"(Desktop|Aux)AudioDevice\d", k) and isinstance(v, dict)]
    return d, todas


def definir_ini(arq, secao, chave, valor):
    """Muda (ou cria; valor None = apaga) uma chave de um .ini do OBS. Devolve o valor de antes."""
    linhas = open(arq, encoding="utf-8").read().splitlines() if os.path.exists(arq) else []
    antes, dentro, feito, saida = None, False, False, []
    for l in linhas:
        if l.strip().startswith("["):
            if dentro and not feito and valor is not None:
                saida.append(f"{chave}={valor}"); feito = True
            dentro = l.strip() == f"[{secao}]"
        elif dentro and l.split("=", 1)[0].strip() == chave:
            antes = l.split("=", 1)[1].strip()
            if valor is not None and not feito:
                saida.append(f"{chave}={valor}"); feito = True
            continue
        saida.append(l)
    if valor is not None and not feito:
        if not dentro:
            saida += ["", f"[{secao}]"]
        saida.append(f"{chave}={valor}")
    with open(arq, "w", encoding="utf-8") as a:
        a.write("\n".join(saida) + "\n")
    return antes


def obs_aberto():
    return subprocess.run(["pgrep", "-x", "obs"], stdout=subprocess.DEVNULL).returncode == 0


def fechar_obs(processo, segundos=20):
    """Pede ao OBS para fechar (SIGTERM): ele salva a coleção. Só força se ele não fechar."""
    if processo.poll() is None:
        dizer("    fechando o OBS...")
        processo.send_signal(signal.SIGTERM)
        try:
            processo.wait(timeout=segundos)
        except subprocess.TimeoutExpired:
            dizer(f"    o OBS não fechou em {segundos} s: fechando à força...")
            processo.kill()
            processo.wait()
            return "forcado"
    return "fechou"


def srt_responde(ip, porta=8890, espera=2.5):
    """Manda o primeiro pacote do aperto de mão SRT (só um "olá": nada é transmitido) e espera a resposta."""
    cab = struct.pack(">IIII", 0x80000000, 0, 0, 0)        # pacote de controle, tipo 0 = aperto de mão
    cif = struct.pack(">IHHIIIIII", 4, 0, 2, random.getrandbits(31), 1500, 8192, 1, random.getrandbits(31), 0)
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.settimeout(espera)
    try:
        s.sendto(cab + cif + bytes([127, 0, 0, 1]) + bytes(12), (ip, porta))
        dados, _ = s.recvfrom(2048)
        return len(dados) >= 24 and dados[0] == 0x80
    except OSError:
        return False
    finally:
        s.close()


def main():
    if sys.argv[1] == "--srt":
        return 0 if srt_responde(sys.argv[2]) else 1
    with open(sys.argv[1], encoding="utf-8") as a:
        pedido = json.load(a)
    cfg = os.path.expanduser(pedido["cfg"])
    arq_col = os.path.join(cfg, "basic", "scenes", pedido["colecao"] + ".json")
    arq_ws = os.path.join(cfg, "plugin_config", "obs-websocket", "config.json")
    fontes = pedido["fontes"]

    # X11 não tem a janela do sistema para escolher a tela: usa a captura XSHM, que não pergunta nada
    x11 = os.environ.get("XDG_SESSION_TYPE") == "x11" or (not os.environ.get("WAYLAND_DISPLAY") and os.environ.get("DISPLAY"))
    d, todas = fontes_da_colecao(arq_col)
    tipos = {}
    for f in fontes:
        for s in todas:
            if s.get("name") == f["nome"]:
                if f["tipo"] == "tela" and x11 and s["id"] == "pipewire-screen-capture-source":
                    s["id"] = s["versioned_id"] = "xshm_input"
                    s["settings"] = {"show_cursor": bool(s["settings"].get("ShowCursor", True)), "screen": 0}
                tipos[f["nome"]] = s["id"]
    with open(arq_col, "w", encoding="utf-8") as a:
        json.dump(d, a, ensure_ascii=False, indent=4)

    senha = pedido.get("senha") or ""
    ws_antes = None
    temporario = not senha
    if temporario:
        if os.path.exists(arq_ws):
            ws_antes = open(arq_ws, encoding="utf-8").read()
        senha = "".join(random.choice(string.ascii_letters + string.digits) for _ in range(20))
        os.makedirs(os.path.dirname(arq_ws), exist_ok=True)
        with open(arq_ws, "w", encoding="utf-8") as a:
            json.dump({"alerts_enabled": False, "auth_required": True, "first_load": False, "server_enabled": True,
                       "server_password": senha, "server_port": PORTA}, a)

    resultados = {}
    processo = None
    global_ini = os.path.join(cfg, "global.ini")
    aceleracao_antes = "nada"
    try:
        a_testar = fontes
        for rodada in (1, 2):
            dizer("    abrindo o OBS por alguns segundos para testar as fontes" + (" (2ª tentativa)" if rodada == 2 else "") + "...")
            processo = subprocess.Popen(["obs", "--profile", pedido["perfil"], "--collection", pedido["colecao"],
                                         "--disable-updater", "--disable-shutdown-check"],
                                        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
            try:
                obs = Obs(senha)
            except OSError as e:
                dizer(f"    {ROXO}!!{FIM}  Não consegui conversar com o OBS para conferir as fontes ({e}). Confira à mão.")
                return 2
            time.sleep(2)
            for f in a_testar:
                dizer(f"    conferindo '{f['nome']}'...")
                t = f["tipo"]
                resultados[f["nome"]] = (camera(obs, f) if t == "camera" else tela(obs, f, tipos.get(f["nome"])) if t == "tela"
                                         else microfone(obs, f) if t == "microfone" else som_do_pc(obs, f) if t == "som-pc"
                                         else pagina(obs, f))
            obs.fechar()
            fechar_obs(processo)
            processo = None
            paginas_ruins = [f for f in fontes if f["tipo"] == "pagina" and not resultados[f["nome"]]["ok"]]
            if rodada == 1 and paginas_ruins:
                # Driver de vídeo que não se dá com o navegador do OBS: sem aceleração, as páginas aparecem
                dizer("    a página ficou preta: tentando de novo com a aceleração do navegador do OBS desligada...")
                aceleracao_antes = definir_ini(global_ini, "General", "BrowserHWAccel", "false")
                a_testar = paginas_ruins
                continue
            if rodada == 2 and paginas_ruins:
                definir_ini(global_ini, "General", "BrowserHWAccel", aceleracao_antes)
            elif rodada == 2:
                resultados["_aceleracao"] = {"ok": True}
            break
    finally:
        if processo:
            fechar_obs(processo)
        if temporario:
            if ws_antes is not None:
                with open(arq_ws, "w", encoding="utf-8") as a:
                    a.write(ws_antes)
            elif os.path.exists(arq_ws):
                os.unlink(arq_ws)

    # Grava as escolhas por cima do que o OBS salvou ao fechar
    d, todas = fontes_da_colecao(arq_col)
    for s in todas:
        r = resultados.get(s.get("name"))
        if r and r.get("ajustes"):
            s.setdefault("settings", {}).update(r["ajustes"])
    with open(arq_col, "w", encoding="utf-8") as a:
        json.dump(d, a, ensure_ascii=False, indent=4)

    tudo = True
    if "_aceleracao" in resultados:
        dizer(f"    {VERDE}OK{FIM}  aceleração do navegador do OBS desligada (assim as telas aparecem neste computador)")
    for f in fontes:
        r = resultados.get(f["nome"], {"ok": False, "motivo": "não conferida"})
        extra = f" (som em {r['db']} dB)" if "db" in r else ""
        if r["ok"]:
            dizer(f"    {VERDE}OK{FIM}  {f['nome']}: funcionando - {r['escolha']}{extra}")
        elif f.get("opcional"):
            dizer(f"    {ROXO}!!{FIM}  {f['nome']}: {r['motivo']}")
        else:
            dizer(f"    {VERMELHO}XX  {f['nome']}: NÃO FUNCIONOU - {r['motivo']}{FIM}")
            tudo = False
    return 0 if tudo else 1


if __name__ == "__main__":
    sys.exit(main())
