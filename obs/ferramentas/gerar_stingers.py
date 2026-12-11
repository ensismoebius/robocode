#!/usr/bin/env python3
"""Gera as transições stinger do OBS (WebM VP9 com transparência e som) no visual do Robocode Championship Manager.

Uso: ~/.venv/bin/python gerar_stingers.py [--titulo "ETEC Jaraguá"] [--subtitulo "CAMPEONATO DE ROBOCODE 2026"] [--previa PASTA]
"""
import argparse
import subprocess
import tempfile
import wave
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

W, H, FPS, SR = 1920, 1080, 60, 48000
BASE = Path(__file__).resolve().parent.parent
FONTE_PIXEL = BASE / "fontes" / "PressStart2P-Regular.ttf"
SAIDA = BASE / "transicoes"

# Paleta do theme.css do programa
BG = np.array([11, 14, 20]) / 255
SURFACE = np.array([20, 26, 38]) / 255
SURFACE2 = np.array([29, 37, 54]) / 255
BORDER = np.array([44, 58, 85]) / 255
ACCENT = np.array([255, 212, 0]) / 255
INFO = np.array([46, 196, 255]) / 255
DANGER = np.array([255, 61, 110]) / 255
SUCCESS = np.array([90, 240, 143]) / 255
TEXT = np.array([238, 242, 250]) / 255


def tela(h=H, w=W):
    return np.zeros((h, w, 4), np.float32)


def sobre(dst, src, ox=0, oy=0, opacidade=1.0):
    h, w = src.shape[:2]
    x0, y0 = max(ox, 0), max(oy, 0)
    x1, y1 = min(ox + w, dst.shape[1]), min(oy + h, dst.shape[0])
    if x0 >= x1 or y0 >= y1:
        return
    s = src[y0 - oy:y1 - oy, x0 - ox:x1 - ox]
    d = dst[y0:y1, x0:x1]
    sa = s[..., 3:4] * opacidade
    da = d[..., 3:4]
    oa = sa + da * (1 - sa)
    d[..., :3] = (s[..., :3] * sa + d[..., :3] * da * (1 - sa)) / np.maximum(oa, 1e-6)
    d[..., 3:4] = oa


def mascara(pontos, w, h, ss=3):
    m = Image.new("L", (w * ss, h * ss), 0)
    ImageDraw.Draw(m).polygon([(x * ss, y * ss) for x, y in pontos], fill=255)
    return np.asarray(m.resize((w, h), Image.LANCZOS), np.float32) / 255


def camada_cor(cor, alfa):
    out = np.empty((*alfa.shape, 4), np.float32)
    out[..., :3] = cor
    out[..., 3] = alfa
    return out


def brilho(alfa, raio, forca):
    img = Image.fromarray((alfa * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(raio))
    return np.clip(np.asarray(img, np.float32) / 255 * forca, 0, 1)


def varredura(q):
    """As scanlines do .screen/.scanlines do programa."""
    q[0::4, :, :3] *= 0.78
    q[1::4, :, :3] *= 0.9


def para_bytes(q):
    return np.clip(q * 255 + 0.5, 0, 255).astype(np.uint8).tobytes()


def ease_in(t, p=3):
    return np.clip(t, 0, 1) ** p


def ease_out(t, p=3):
    return 1 - (1 - np.clip(t, 0, 1)) ** p


def ease_out_back(t):
    t = np.clip(t, 0, 1)
    c1 = 1.70158
    return 1 + (c1 + 1) * (t - 1) ** 3 + c1 * (t - 1) ** 2


# ---------------------------------------------------------------- som

def passa_baixa(x, corte_hz):
    a = 1 - np.exp(-2 * np.pi * np.asarray(corte_hz) / SR) * np.ones_like(x)
    y = np.empty_like(x)
    acc = 0.0
    for i in range(len(x)):
        acc += a[i] * (x[i] - acc)
        y[i] = acc
    return y


def pulso(freq, n, duty=0.25):
    fase = np.cumsum(np.full(n, freq) / SR) if np.isscalar(freq) else np.cumsum(freq / SR)
    onda = np.where((fase % 1) < duty, 1.0, -1.0)
    return onda - onda.mean()


def envelope(n, ataque=0.003, soltura=0.02):
    e = np.ones(n)
    a, s = int(ataque * SR), int(soltura * SR)
    if a:
        e[:a] = np.linspace(0, 1, a)
    if s:
        e[-s:] *= np.linspace(1, 0, s)
    return e


def nota(saida, inicio, dur, freq, amp, duty=0.25, vibrato=0.0):
    i0, n = int(inicio * SR), int(dur * SR)
    n = min(n, saida.shape[0] - i0)
    t = np.arange(n) / SR
    f = freq * (1 + vibrato * np.sin(2 * np.pi * 6 * t))
    onda = pulso(f, n, duty) * envelope(n) * amp * (0.6 + 0.4 * np.exp(-t / 0.08))
    saida[i0:i0 + n] += onda[:, None]


def nota_suave(saida, inicio, dur, freq, amp):
    """Nota de onda triangular (o canal macio dos consoles 8-bit), com ataque e soltura sem estalo."""
    i0, n = int(inicio * SR), int(dur * SR)
    n = min(n, saida.shape[0] - i0)
    fase = np.cumsum(np.full(n, freq) / SR)
    onda = 4 * np.abs((fase % 1) - 0.5) - 1
    saida[i0:i0 + n] += (onda * envelope(n, ataque=0.006, soltura=0.03) * amp)[:, None]


def sopro(saida, inicio, dur, f0, f1, amp, rng):
    """Whoosh: ruído com filtro que abre (f0 < f1) ou fecha (f0 > f1)."""
    i0, n = int(inicio * SR), int(dur * SR)
    t = np.linspace(0, 1, n)
    corte = f0 * (f1 / f0) ** t
    forma = np.sin(np.pi * t) ** 1.5 if f0 > f1 else t ** 2 * envelope(n, 0, 0.015)
    for canal in range(2):
        r = passa_baixa(rng.standard_normal(n), corte)
        saida[i0:i0 + n, canal] += r / (np.abs(r).max() + 1e-9) * forma * amp


def salvar_wav(caminho, saida, pico=0.7):
    saida = saida / (np.abs(saida).max() + 1e-9) * pico
    dados = (np.clip(saida, -1, 1) * 32767).astype("<i2")
    with wave.open(str(caminho), "wb") as wf:
        wf.setnchannels(2)
        wf.setsampwidth(2)
        wf.setframerate(SR)
        wf.writeframes(dados.tobytes())


# ---------------------------------------------------------------- codificação

def codificar(nome, quadros, total, audio, previa, indices_previa, pico=0.7):
    SAIDA.mkdir(parents=True, exist_ok=True)
    destino = SAIDA / f"{nome}.webm"
    with tempfile.TemporaryDirectory() as tmp:
        wav = Path(tmp) / "som.wav"
        salvar_wav(wav, audio, pico)
        cmd = [
            "ffmpeg", "-y", "-loglevel", "error",
            "-f", "rawvideo", "-pix_fmt", "rgba", "-s", f"{W}x{H}", "-r", str(FPS), "-i", "-",
            "-i", str(wav),
            "-c:v", "libvpx-vp9", "-pix_fmt", "yuva420p", "-auto-alt-ref", "0",
            "-b:v", "0", "-crf", "30", "-row-mt", "1", "-deadline", "good", "-cpu-used", "4",
            "-metadata:s:v:0", "alpha_mode=1",
            "-c:a", "libopus", "-b:a", "160k",
            str(destino),
        ]
        proc = subprocess.Popen(cmd, stdin=subprocess.PIPE)
        guardados = {}
        for f, q in enumerate(quadros):
            proc.stdin.write(para_bytes(q))
            if previa and f in indices_previa:
                guardados[f] = (np.clip(q, 0, 1) * 255).astype(np.uint8)
        proc.stdin.close()
        if proc.wait() != 0:
            raise SystemExit(f"ffmpeg falhou ao gerar {destino}")
    if previa:
        salvar_previa(previa / f"{nome}.png", guardados)
    print(f"{destino}  ({total} quadros, {total / FPS:.2f} s)")


def salvar_previa(caminho, guardados):
    tw, th, cols = 480, 270, 4
    lins = (len(guardados) + cols - 1) // cols
    folha = Image.new("RGB", (cols * tw, lins * (th + 24)), (40, 40, 40))
    xadrez = Image.new("RGB", (tw, th))
    dx = ImageDraw.Draw(xadrez)
    for y in range(0, th, 30):
        for x in range(0, tw, 30):
            dx.rectangle([x, y, x + 29, y + 29], fill=(90, 160, 90) if (x // 30 + y // 30) % 2 else (60, 110, 60))
    d = ImageDraw.Draw(folha)
    for k, (f, arr) in enumerate(sorted(guardados.items())):
        img = Image.fromarray(arr, "RGBA").resize((tw, th), Image.LANCZOS)
        fundo = xadrez.copy()
        fundo.paste(img, (0, 0), img)
        x, y = (k % cols) * tw, (k // cols) * (th + 24)
        folha.paste(fundo, (x, y + 24))
        d.text((x + 6, y + 4), f"quadro {f}  ({f / FPS:.2f} s)", fill=(255, 255, 255))
    caminho.parent.mkdir(parents=True, exist_ok=True)
    folha.save(caminho)
    print(f"  prévia: {caminho}")


# ---------------------------------------------------------------- stinger VS

INCL = 110                    # inclinação da emenda entre os painéis
MARGEM = 48                   # sobra fora da tela, para o tremor não mostrar a cena de baixo
VS_IMPACTO = 18               # 0,30 s: os painéis se chocam
VS_GLITCH = (44, 46)
VS_CRT = (46, 52)             # a caixa "desliga" como um monitor de tubo
VS_RECUO = (50, 78)
VS_TOTAL = 84                 # 1,40 s
VS_PONTO_DE_TRANSICAO_MS = 550


def painel_vs(cor, esquerda):
    w2, h2 = W + 2 * MARGEM, H + 2 * MARGEM
    topo, base = W / 2 + INCL + MARGEM, W / 2 - INCL + MARGEM
    if esquerda:
        pts = [(0, 0), (topo, 0), (base, h2), (0, h2)]
        t = np.clip(np.arange(w2) / topo, 0, 1)
    else:
        pts = [(topo, 0), (w2, 0), (w2, h2), (base, h2)]
        t = np.clip((w2 - np.arange(w2)) / (w2 - base), 0, 1)
    k = (0.34 * t ** 1.6)[None, :, None]
    rgb = np.broadcast_to(BG * (1 - k) + cor * k, (h2, w2, 3)).copy()
    ys, xs = np.arange(h2)[:, None], np.arange(w2)[None, :]
    grade = ((xs % 64) < 2) | ((ys % 64) < 2)
    rgb[grade] = rgb[grade] * 0.88 + cor * 0.12
    out = np.concatenate([rgb, mascara(pts, w2, h2)[..., None]], axis=2).astype(np.float32)
    borda = mascara([(topo - 5, 0), (topo + 5, 0), (base + 5, h2), (base - 5, h2)], w2, h2)
    sobre(out, camada_cor(cor, brilho(borda, 18, 1.6)))
    sobre(out, camada_cor(cor * 0.55 + 0.45, borda))
    return out


def faixa_vs():
    w2, h2 = W + 2 * MARGEM, H + 2 * MARGEM
    topo, base = W / 2 + INCL + MARGEM, W / 2 - INCL + MARGEM
    m = mascara([(topo - 10, 0), (topo + 10, 0), (base + 10, h2), (base - 10, h2)], w2, h2)
    out = tela(h2, w2)
    sobre(out, camada_cor(ACCENT, brilho(m, 26, 1.8)))
    sobre(out, camada_cor(ACCENT * 0.45 + 0.55, m))
    return out


def texto_alfa(texto, fonte, tam, pos):
    img = Image.new("L", tam, 0)
    ImageDraw.Draw(img).text(pos, texto, font=fonte, fill=255)
    return np.asarray(img, np.float32) / 255


def caixa_titulo(titulo, subtitulo):
    f1, f2 = ImageFont.truetype(str(FONTE_PIXEL), 72), ImageFont.truetype(str(FONTE_PIXEL), 24)
    b1, b2 = f1.getbbox(titulo), f2.getbbox(subtitulo)
    w1, h1, w2, h2 = b1[2] - b1[0], b1[3] - b1[1], b2[2] - b2[0], b2[3] - b2[1]
    padx, pady, gap, mg = 64, 46, 34, 70
    bw, bh = max(w1, w2) + 2 * padx, h1 + gap + h2 + 2 * pady
    cw, ch = bw + 2 * mg, bh + 2 * mg
    ret = Image.new("L", (cw, ch), 0)
    ImageDraw.Draw(ret).rectangle([mg, mg, mg + bw - 1, mg + bh - 1], fill=255)
    fundo = np.asarray(ret, np.float32) / 255
    ret = Image.new("L", (cw, ch), 0)
    ImageDraw.Draw(ret).rectangle([mg, mg, mg + bw - 1, mg + bh - 1], outline=255, width=4)
    borda = np.asarray(ret, np.float32) / 255
    t1 = texto_alfa(titulo, f1, (cw, ch), (cw / 2 - w1 / 2 - b1[0], mg + pady - b1[1]))
    t2 = texto_alfa(subtitulo, f2, (cw, ch), (cw / 2 - w2 / 2 - b2[0], mg + pady + h1 + gap - b2[1]))
    out = tela(ch, cw)
    sobre(out, camada_cor(ACCENT, brilho(borda, 20, 1.4) * 0.55))
    sobre(out, camada_cor(BG, fundo * 0.94))
    sobre(out, camada_cor(ACCENT, borda))
    sobre(out, camada_cor(ACCENT, brilho(t1, 10, 1.3) * 0.6))
    sobre(out, camada_cor(ACCENT, t1))
    sobre(out, camada_cor(INFO, brilho(t2, 6, 1.2) * 0.4))
    sobre(out, camada_cor(INFO, t2))
    return Image.fromarray((np.clip(out, 0, 1) * 255).astype(np.uint8), "RGBA")


def escalar(img, sx, sy):
    w, h = max(1, int(img.width * sx)), max(1, int(img.height * sy))
    return np.asarray(img.resize((w, h), Image.LANCZOS), np.float32) / 255


def quadros_vs(titulo, subtitulo):
    rng = np.random.default_rng(42)
    p1, p2, faixa = painel_vs(INFO, True), painel_vs(DANGER, False), faixa_vs()
    caixa = caixa_titulo(titulo, subtitulo)
    distancia = W / 2 + INCL + MARGEM + 60
    tremor = {f: (rng.choice([-1, 1]) * 22 * np.exp(-(f - VS_IMPACTO) / 3.5),
                  rng.choice([-1, 1]) * 14 * np.exp(-(f - VS_IMPACTO) / 3.5))
              for f in range(VS_IMPACTO, VS_IMPACTO + 12)}
    for f in range(VS_TOTAL):
        q = tela()
        if f < VS_IMPACTO:
            fecho = ease_in(f / VS_IMPACTO, 2.2)
        elif f < VS_RECUO[0]:
            fecho = 1.0
        else:
            fecho = 1 - ease_in((f - VS_RECUO[0]) / (VS_RECUO[1] - VS_RECUO[0]), 2.4)
        tx, ty = (int(round(v)) for v in tremor.get(f, (0, 0)))
        if fecho > 0:
            d = int(round((1 - fecho) * distancia))
            sobre(q, p1, -MARGEM - d + tx, -MARGEM + ty)
            sobre(q, p2, -MARGEM + d + tx, -MARGEM + ty)
        if VS_IMPACTO <= f < VS_RECUO[0]:
            sobre(q, faixa, -MARGEM + tx, -MARGEM + ty)

        if VS_IMPACTO <= f < VS_CRT[1]:
            s = 0.55 + 0.45 * ease_out_back((f - VS_IMPACTO) / 8)
            sx = sy = s
            clarear = 0.0
            if f >= VS_CRT[0]:
                k = (f - VS_CRT[0]) / (VS_CRT[1] - VS_CRT[0])
                sy = max(0.012, 1 - ease_out(k * 1.6))
                sx = 1 - ease_in(max(0, k - 0.55) / 0.45, 2)
                clarear = min(1, k * 1.8)
            arr = escalar(caixa, sx, sy)
            if VS_GLITCH[0] <= f < VS_GLITCH[1]:
                for _ in range(7):
                    y0 = rng.integers(0, arr.shape[0] - 8)
                    hh = rng.integers(6, 40)
                    arr[y0:y0 + hh] = np.roll(arr[y0:y0 + hh], rng.integers(-70, 70), axis=1)
                arr[..., 0] = np.roll(arr[..., 0], 9, axis=1)
                arr[..., 2] = np.roll(arr[..., 2], -9, axis=1)
            if clarear:
                arr[..., :3] = arr[..., :3] * (1 - clarear) + clarear
            opac = min(1.0, (f - VS_IMPACTO + 1) / 3)
            sobre(q, arr, W // 2 - arr.shape[1] // 2 + tx, H // 2 - arr.shape[0] // 2 + ty, opac)

        flash = {0: 0.85, 1: 0.6, 2: 0.4, 3: 0.25, 4: 0.12, 5: 0.05}.get(f - VS_IMPACTO)
        if flash:
            q[..., :3] = q[..., :3] * (1 - flash) + flash
        varredura(q)
        yield q


def audio_vs():
    rng = np.random.default_rng(7)
    saida = np.zeros((int(VS_TOTAL / FPS * SR), 2))
    t_imp = VS_IMPACTO / FPS
    sopro(saida, 0.0, t_imp + 0.01, 250, 7000, 0.55, rng)
    n = int(0.6 * SR)
    t = np.arange(n) / SR
    freq = 45 + 120 * np.exp(-t / 0.07)
    boom = np.sin(2 * np.pi * np.cumsum(freq) / SR) * np.exp(-t / 0.22) * 1.0
    ruido = rng.standard_normal(n)
    estalo = (ruido - passa_baixa(ruido, 1500)) * np.exp(-t / 0.03) * 0.5
    i0 = int(t_imp * SR)
    saida[i0:i0 + n] += (boom + estalo)[:, None]
    for k, f in enumerate([523.25, 659.25, 783.99]):
        nota(saida, t_imp + 0.04 + k * 0.06, 0.07, f, 0.22)
    nota(saida, t_imp + 0.22, 0.24, 1046.5, 0.22, vibrato=0.012)
    sopro(saida, VS_RECUO[0] / FPS, (VS_RECUO[1] - VS_RECUO[0]) / FPS, 6000, 300, 0.45, rng)
    return saida


# ---------------------------------------------------------------- stinger pixel

CEL, COLS, LINS = 60, 32, 18
PX_TOTAL = 60                 # 1,00 s
PX_PONTO_DE_TRANSICAO_MS = 450


def quadros_pixel():
    rng = np.random.default_rng(3)
    c, l = np.meshgrid(np.arange(COLS), np.arange(LINS))
    d = c / (COLS - 1) * 0.8 + l / (LINS - 1) * 0.2
    t_on = 0.02 + d * 0.26 + rng.uniform(0, 0.03, d.shape)
    t_off = 0.52 + d * 0.26 + rng.uniform(0, 0.03, d.shape)
    paleta = [ACCENT, INFO, DANGER, SUCCESS, TEXT]
    pop = rng.choice(len(paleta), d.shape, p=[0.3, 0.3, 0.2, 0.1, 0.1])
    base = rng.choice(3, d.shape, p=[0.5, 0.35, 0.15])
    bases = [BG, SURFACE, SURFACE2]

    def rgb255(v):
        return tuple(int(round(x * 255)) for x in v)

    for f in range(PX_TOTAL):
        t = f / FPS
        img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        dr = ImageDraw.Draw(img)
        for i in range(LINS):
            for j in range(COLS):
                a, b = t_on[i, j], t_off[i, j]
                cor_pop, cor_base = paleta[pop[i, j]], bases[base[i, j]]
                if t < a:
                    continue
                elif t < a + 0.06:
                    k = (t - a) / 0.06
                    escala, cor, borda = 0.35 + 0.65 * ease_out(k), cor_pop * (1 - k ** 2) + cor_base * k ** 2, False
                elif t < b:
                    escala, cor, borda = 1.0, cor_base, True
                elif t < b + 0.03:
                    escala, cor, borda = 1.0, cor_pop, False
                elif t < b + 0.09:
                    escala, cor, borda = 1 - ease_in((t - b - 0.03) / 0.06, 2), cor_base, True
                else:
                    continue
                lado = CEL * escala
                if lado < 2:
                    continue
                x0 = j * CEL + (CEL - lado) / 2
                y0 = i * CEL + (CEL - lado) / 2
                if escala >= 1:
                    caixa = [j * CEL, i * CEL, j * CEL + CEL - 1, i * CEL + CEL - 1]
                else:
                    caixa = [x0, y0, x0 + lado - 1, y0 + lado - 1]
                dr.rectangle(caixa, fill=rgb255(cor) + (255,),
                             outline=rgb255(BORDER) + (255,) if borda else None, width=1)
        q = np.asarray(img, np.float32) / 255
        varredura(q)
        yield q


# Mais baixo que o stinger VS: ele toca a cada troca de cena e não pode cansar
PX_PICO = 0.23


def audio_pixel():
    """Escala que sobe quando os pixels cobrem a tela e desce quando somem. Onda triangular, uma oitava abaixo
    e mais baixa que a versão antiga (pulso fino de 523 a 1318 Hz), que irritava."""
    saida = np.zeros((int(PX_TOTAL / FPS * SR), 2))
    escala = [261.63, 293.66, 329.63, 392.0, 440.0, 523.25, 587.33, 659.25]
    for k, f in enumerate(escala):
        nota_suave(saida, 0.02 + k * 0.035, 0.05, f, 0.16)
    for k, f in enumerate(reversed(escala)):
        nota_suave(saida, 0.52 + k * 0.035, 0.05, f, 0.12)
    return saida


# ----------------------------------------------------------------

def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--titulo", default="ETEC Jaraguá")
    ap.add_argument("--subtitulo", default="CAMPEONATO DE ROBOCODE 2026")
    ap.add_argument("--previa", type=Path, help="pasta para salvar uma folha com quadros de cada transição")
    args = ap.parse_args()

    codificar("stinger_vs", quadros_vs(args.titulo, args.subtitulo), VS_TOTAL, audio_vs(),
              args.previa, {0, 8, 14, VS_IMPACTO, 20, 26, 33, 45, 48, 51, 58, 66})
    print(f"  OBS: ponto de transição = {VS_PONTO_DE_TRANSICAO_MS} ms")
    codificar("stinger_pixel", quadros_pixel(), PX_TOTAL, audio_pixel(),
              args.previa, {2, 6, 10, 14, 18, 22, 27, 33, 37, 41, 45, 50}, PX_PICO)
    print(f"  OBS: ponto de transição = {PX_PONTO_DE_TRANSICAO_MS} ms")


if __name__ == "__main__":
    main()
