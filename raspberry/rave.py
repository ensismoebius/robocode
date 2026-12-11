#!/usr/bin/env python3
"""Robocode Rave: audio-reactive psychedelic visuals for a Raspberry Pi (3 or newer).

Listens to the sound sent by the central's OBS over the network (RTMP, port 1935) or to the room
through a USB microphone, finds the beat (spectral flux onsets + tempo
estimate) and the energy of bass, mids and highs, and drives full-screen GPU shaders with
MilkDrop-style feedback trails. Scenes change every 32 beats or on a "drop".

Sources, best first: network (while the central is sending), microphone (while one is plugged in).
With neither, it waits in a calm standby: slow, dim, no beat and no flashes, so nobody takes it for
music playing. It switches by itself as sources come and go. --demo plays an internal 126 BPM beat.

Safety: full-screen flashes are limited to fewer than 3 per second and are never saturated red
(WCAG 2.3.1 / ITU-R BT.1702 photosensitivity thresholds). Use --sem-flash to turn them off.

Usage:
  python3 rave.py                    # full screen: network, else microphone, else standby
  python3 rave.py --sem-rede         # do not listen on the network
  python3 rave.py --janela           # in a window
  python3 rave.py --arquivo m.wav    # plays the analysis from a WAV file (tests, demos)
  python3 rave.py --foto pasta       # renders a few frames to PNG and exits (tests)
Keys: Esc/Q quit, Space/→ next scene, F toggles flashes.
Network: OBS (obs/scripts/rave-raspberry.lua, or ffmpeg) pushes to rtmp://<pi>:1935/live with stream key "rave".
It also answers "robocode-rave?" on UDP 1935, so the central's installer and OBS shortcut find the Pi
on any network (obs/instalar/achar-rave.py).
Environment: RAVE_FPS=N logs frame rate, tempo and scene changes every N seconds (1 = every 5 s);
             RAVE_PORTA=N listens on another RTMP port.
"""
import argparse, glob, math, os, socket, subprocess, sys, threading, time, wave
from collections import deque

import numpy as np

TAXA = 48000
SALTO = 1024            # samples per analysis step (21 ms)
JANELA_FFT = 2048
BPM_DEMO = 126.0
FLASH_MIN_INTERVALO = 0.4   # s: at most 2.5 flashes per second (< 3 Hz)


# ------------------------------------------------------------------------------------------------
# Audio analysis
# ------------------------------------------------------------------------------------------------
class Analisador:
    """Turns blocks of mono float samples into the values the shaders use."""

    def __init__(self):
        self.janela = np.hanning(JANELA_FFT).astype(np.float32)
        f = np.fft.rfftfreq(JANELA_FFT, 1 / TAXA)
        self.bandas = [(f >= 30) & (f < 150), (f >= 150) & (f < 2000), (f >= 2000) & (f < 10000)]
        self.peso_fluxo = np.where(f < 200, 2.0, np.where(f < 5000, 1.0, 0.5)).astype(np.float32)
        self.buf = np.zeros(JANELA_FFT, np.float32)
        self.picos = np.full(3, 0.05, np.float32)      # automatic gain per band
        self.log_ant = None
        passos_s = TAXA / SALTO
        self.fluxos = deque(maxlen=int(1.0 * passos_s))  # for the adaptive onset threshold
        self.envelope = deque(maxlen=int(6.0 * passos_s))  # for the tempo
        self.energias = deque(maxlen=int(6.0 * passos_s))  # for drop detection
        self.passo = 0
        self.ultimo_onset = -1e9
        self.ultimo_drop = -1e9
        self.trava = threading.Lock()
        # what the renderer reads
        self.niveis = np.zeros(3, np.float32)   # bass, mids, highs (0..1, smoothed)
        self.bpm = BPM_DEMO
        self.fase = 0.0                         # 0..1 inside the current beat
        self.batidas = 0                        # beat counter (for scene changes)
        self.forca_batida = 0.0                 # strength of the last onset (0..1)
        self.intensidade = 0.0                  # long-term loudness (0..1)
        self.drop = False                       # set on a drop, cleared by the reader
        self._t_batida = time.monotonic()

    def processar(self, bloco):
        self.passo += 1
        agora = self.passo * SALTO / TAXA
        self.buf = np.concatenate((self.buf[len(bloco):], bloco))
        mag = np.abs(np.fft.rfft(self.buf * self.janela)) / (JANELA_FFT / 4)
        energias = np.array([np.sqrt(np.mean(mag[b] ** 2)) for b in self.bandas], np.float32)
        total = float(np.sqrt(np.mean(mag ** 2)))

        # automatic gain: each band against its own slowly falling peak (floor = room silence)
        self.picos = np.maximum(np.maximum(self.picos * 0.9985, energias), 0.004)
        alvo = np.clip(energias / self.picos, 0, 1) ** 1.5
        silencio = total < 0.0008

        # spectral flux on log magnitude, low frequencies weighted (kick drums)
        logm = np.log1p(200.0 * mag)
        fluxo = 0.0 if self.log_ant is None else float(np.sum(np.maximum(logm - self.log_ant, 0) * self.peso_fluxo))
        self.log_ant = logm
        self.fluxos.append(fluxo)
        self.envelope.append(fluxo)
        self.energias.append(total)

        onset = False
        if len(self.fluxos) > 10 and not silencio:
            arr = np.fromiter(self.fluxos, np.float32)
            limiar = float(np.median(arr) + 1.4 * np.std(arr)) + 0.5
            if fluxo > limiar and agora - self.ultimo_onset > 0.26:
                onset, self.ultimo_onset = True, agora
                forca = min(1.0, (fluxo - limiar) / (limiar + 1e-6) + 0.4)

        if self.passo % 24 == 0 and len(self.envelope) == self.envelope.maxlen:
            self._estimar_tempo()

        drop = False
        if len(self.energias) == self.energias.maxlen and self.passo % 4 == 0:
            e = np.fromiter(self.energias, np.float32)
            n = len(e) // 6
            antes, agora_e = float(np.mean(e[: 4 * n])), float(np.mean(e[-n:]))
            if agora_e > 2.2 * antes + 0.002 and antes < 0.6 * float(np.max(e)) and agora - self.ultimo_drop > 10:
                drop, self.ultimo_drop = True, agora

        with self.trava:
            sobe = alvo > self.niveis
            k = np.where(sobe, 0.6, 0.12)            # fast attack, slower release
            if silencio:
                alvo = alvo * 0
            self.niveis += (alvo - self.niveis) * k
            self.intensidade += (min(1.0, total / 0.05) - self.intensidade) * 0.01
            periodo = 60.0 / self.bpm
            self.fase = (time.monotonic() - self._t_batida) / periodo
            if self.fase >= 1.0:
                self.batidas += int(self.fase)
                self._t_batida += periodo * math.floor(self.fase)
                self.fase %= 1.0
            if onset:
                # an onset close to the predicted beat re-aligns the beat clock
                if self.fase > 0.75 or self.fase < 0.25:
                    if self.fase > 0.5:
                        self.batidas += 1      # it came a little early: that beat starts now
                    self._t_batida = time.monotonic()
                    self.fase = 0.0
                self.forca_batida = forca
            if drop:
                self.drop = True
            self._onset = onset or getattr(self, "_onset", False)

    def _estimar_tempo(self):
        env = np.fromiter(self.envelope, np.float32)
        env = env - env.mean()
        if not env.any():
            return
        ac = np.correlate(env, env, "full")[len(env) - 1:]
        passos_s = TAXA / SALTO
        lags = np.arange(len(ac))
        bpm_lag = 60.0 * passos_s / np.maximum(lags, 1)
        faixa = (bpm_lag >= 85) & (bpm_lag <= 180)
        if not faixa.any() or ac[0] <= 0:
            return
        # prefer tempos near 125 BPM (dance music), avoid half/double errors
        pesos = np.exp(-0.5 * (np.log2(bpm_lag / 125.0) / 0.6) ** 2)
        melhor = int(np.argmax(np.where(faixa, ac * pesos, -np.inf)))
        if ac[melhor] > 0.15 * ac[0]:
            novo = float(bpm_lag[melhor])
            with self.trava:
                self.bpm += (novo - self.bpm) * 0.3

    def ler(self):
        """Snapshot for the renderer. Returns (bass, mid, high, bpm, phase, beats, onset_strength_or_0, intensity, drop)."""
        with self.trava:
            onset = getattr(self, "_onset", False)
            self._onset = False
            drop, self.drop = self.drop, False
            periodo = 60.0 / self.bpm
            fase = (time.monotonic() - self._t_batida) / periodo
            batidas = self.batidas + int(fase)
            return (*self.niveis.tolist(), self.bpm, fase % 1.0, batidas,
                    self.forca_batida if onset else 0.0, self.intensidade, drop)


class Espera:
    """Standby while no real sound arrives (same interface as Analisador.ler): slow breathing, no beats,
    no drops (so no flashes), a new scene every 90 s. The renderer also slows and dims the picture."""

    def __init__(self):
        self.t0 = time.monotonic()

    def ler(self):
        t = time.monotonic() - self.t0
        grave = 0.15 + 0.1 * math.sin(t * 0.5)
        medio = 0.2 + 0.1 * math.sin(t * 0.23)
        return (grave, medio, 0.05, 60.0, (t * 0.1) % 1.0, int(t * 32 / 90), 0.0, 0.2, False)


class Demo:
    """Internal 126 BPM beat for showing the visuals without sound (--demo; same interface as Analisador.ler)."""

    def __init__(self):
        self.t0 = time.monotonic()
        self.ultima = -1

    def ler(self):
        t = time.monotonic() - self.t0
        b = t * BPM_DEMO / 60.0
        n, fase = int(b), b % 1.0
        onset = 0.9 if n != self.ultima else 0.0
        self.ultima = n
        compasso = (n // 32) % 2          # 32 beats "build", 32 beats "drop"
        grave = math.exp(-fase * 6) * (0.4 + 0.6 * compasso)
        medio = 0.3 + 0.3 * math.sin(t * 0.7) ** 2
        agudo = math.exp(-((b * 2) % 1.0) * 10) * 0.8
        return (grave, medio, agudo, BPM_DEMO, fase, n, onset, 0.5 + 0.4 * compasso, n % 64 == 32 and onset > 0)


def tem_microfone():
    return bool(glob.glob("/dev/snd/pcmC*D*c"))


SEM_DADOS = 1.0     # s without audio before a source counts as gone


class Entrada(threading.Thread):
    """Feeds an analyser from the microphone (arecord through PipeWire) or from a WAV file."""

    def __init__(self, analisador, arquivo=None):
        super().__init__(daemon=True)
        self.a = analisador
        self.arquivo = arquivo
        self.ultimo = -1e9      # monotonic time of the last block of real audio

    @property
    def ativa(self):
        return time.monotonic() - self.ultimo < SEM_DADOS

    def _ler(self, p):
        """Reads s16le mono from a process until it ends."""
        try:
            while True:
                dados = p.stdout.read(SALTO * 2)
                if len(dados) < SALTO * 2:
                    break
                self.ultimo = time.monotonic()
                self.a.processar(np.frombuffer(dados, "<i2").astype(np.float32) / 32768.0)
        finally:
            p.kill()
            p.wait()
            self.ultimo = -1e9

    def run(self):
        if self.arquivo:
            return self._arquivo()
        while True:
            if not tem_microfone():
                time.sleep(3)
                continue
            self._ler(subprocess.Popen(["arecord", "-q", "-D", "default", "-f", "S16_LE", "-r", str(TAXA), "-c", "1", "-t", "raw"],
                                       stdout=subprocess.PIPE, stderr=subprocess.DEVNULL))
            time.sleep(2)   # unplugged or failed: try again

    def _arquivo(self):
        with wave.open(self.arquivo) as w:
            canais, taxa, n = w.getnchannels(), w.getframerate(), w.getnframes()
            dados = np.frombuffer(w.readframes(n), "<i2").astype(np.float32) / 32768.0
        dados = dados.reshape(-1, canais).mean(axis=1)
        if taxa != TAXA:
            dados = np.interp(np.arange(0, len(dados), taxa / TAXA), np.arange(len(dados)), dados).astype(np.float32)
        inicio = time.monotonic()
        while True:
            for i in range(0, len(dados) - SALTO, SALTO):
                alvo = inicio + (i + SALTO) / TAXA
                espera = alvo - time.monotonic()
                if espera > 0:
                    time.sleep(espera)
                self.ultimo = time.monotonic()
                self.a.processar(dados[i:i + SALTO])
            inicio = time.monotonic()


OLA = b"robocode-rave?"


def anunciar(porta):
    """Answers the central's "where is the Rave?" (achar-rave.py) with this Pi's name."""
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.bind(("0.0.0.0", porta))
    except OSError as e:
        print(f"rave: não deu para anunciar na porta UDP {porta}: {e}", flush=True)
        return
    resposta = b"robocode-rave " + socket.gethostname().encode()
    while True:
        try:
            dados, quem = s.recvfrom(64)
            if dados.strip() == OLA:
                s.sendto(resposta, quem)
        except OSError:
            time.sleep(1)


class Rede(Entrada):
    """Waits for an RTMP stream (OBS on the central) and analyses its audio. The video, if any, is
    dropped without being decoded. ffmpeg serves one stream and exits when it ends: start it again."""

    def __init__(self, analisador, porta):
        super().__init__(analisador)
        self.url = f"rtmp://0.0.0.0:{porta}/live/rave"

    def run(self):
        while True:
            inicio = time.monotonic()
            self._ler(subprocess.Popen(
                ["ffmpeg", "-nostdin", "-hide_banner", "-loglevel", "error", "-fflags", "nobuffer", "-flags", "low_delay",
                 "-probesize", "32768", "-analyzeduration", "0",   # starts in ~0.5 s, ~0.3 s behind OBS
                 "-listen", "1", "-i", self.url, "-map", "0:a:0", "-vn", "-sn", "-dn", "-ac", "1", "-ar", str(TAXA),
                 "-f", "s16le", "-"], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL))
            if time.monotonic() - inicio < 2:
                time.sleep(2)   # ffmpeg failed right away (port taken?): do not spin


# ------------------------------------------------------------------------------------------------
# Shaders (GLSL 1.20: the Pi 3 GPU does OpenGL 2.1 / GLES 2.0)
# ------------------------------------------------------------------------------------------------
VERT = """
#version 120
attribute vec2 pos;
varying vec2 uv;
void main() { uv = pos * 0.5 + 0.5; gl_Position = vec4(pos, 0.0, 1.0); }
"""

COMUM = """
#version 120
varying vec2 uv;
uniform float t, beat, bass, mid, high, fase, hue, inten, bpm;
uniform vec2 res;
uniform sampler2D prev;
vec3 hsv(vec3 c) {
    vec3 p = abs(fract(c.xxx + vec3(1.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0);
    return c.z * mix(vec3(1.0), clamp(p - 1.0, 0.0, 1.0), c.y);
}
vec2 centro() { return (uv - 0.5) * vec2(res.x / res.y, 1.0); }
// MilkDrop-style feedback: last frame, zoomed, rotated, and subtly warped, with prism drift
vec3 rastro(float zoom, float giro, float apaga) {
    vec2 q = uv - 0.5;
    float r = length(q);
    float g = giro + 0.018 * sin(t * 0.7 + r * 6.0) * (0.3 + mid);
    float c = cos(g), s = sin(g);
    q = mat2(c, -s, s, c) * q * (1.0 - zoom);
    q += 0.004 * vec2(sin(q.y * 10.0 + t * 1.9), cos(q.x * 10.0 - t * 1.7)) * (0.4 + bass);
    vec3 f = texture2D(prev, q + 0.5).rgb;
    vec3 drift = mix(f.gbr, f.brg, 0.5 + 0.5 * sin(t * 0.4));
    return mix(f, drift, 0.14) * apaga;
}
"""

CENAS = {
    # double-folded kaleidoscope tunnel with moire interference
    "tunel": """
void main() {
    vec2 p = centro();
    float r = length(p) + 1e-3;
    float a = atan(p.y, p.x);
    float seg = 6.2831853 / (8.0 + 4.0 * floor(mid * 2.0 + 0.5));
    a = abs(mod(a + t * 0.15 + 0.25 * sin(r * 5.0 - t), seg) - seg * 0.5);
    float z = 0.35 / r + t * (0.35 + bpm / 220.0) + fase * 0.3;
    float anel = sin(z * 10.0 - beat * 3.0 + sin(a * 6.0) * 1.5);
    float raio = sin(a * 24.0 + z * 3.5 + mid * 5.0);
    float v = smoothstep(0.12, 0.0, abs(anel * raio)) + 0.3 * smoothstep(0.55, 1.0, anel);
    vec3 c = hsv(vec3(hue + z * 0.1 + a * 0.5, 0.95, v * (0.6 + 0.65 * bass + 0.45 * beat)));
    c *= smoothstep(0.0, 0.22, r);
    gl_FragColor = vec4(max(c, rastro(0.025 + 0.035 * bass, 0.015, 0.89)), 1.0);
}""",
    # domain-warped liquid acid plasma
    "plasma": """
void main() {
    vec2 p = centro() * (3.2 - 1.1 * bass);
    p += 0.45 * vec2(sin(p.y * 2.3 + t * 1.1), cos(p.x * 2.1 - t * 0.9));
    p += 0.25 * vec2(cos(p.y * 4.1 - t * 1.7 + mid * 2.0), sin(p.x * 3.9 + t * 1.4));
    float v = sin(p.x * 1.9 + t) + sin(p.y * 2.2 - t * 1.3)
            + sin((p.x + p.y) * 1.5 + t * 0.8 + bass * 2.5)
            + sin(length(p + vec2(sin(t * 0.41), cos(t * 0.33)) * 2.2) * 3.2 - beat * 3.5);
    float b = 0.5 + 0.5 * sin(v * 3.14159 + fase * 6.2831);
    float b2 = smoothstep(0.75, 1.0, abs(sin(v * 2.0 + t)));
    vec3 c = hsv(vec3(hue + v * 0.16, 0.92, b * (0.55 + 0.55 * inten + 0.35 * beat) + 0.35 * b2 * high));
    gl_FragColor = vec4(max(c, rastro(0.014, -0.025 * (mid - 0.5), 0.86)), 1.0);
}""",
    # fractal kaleidoscope (sacred geometry / orbit-trap fold)
    "caleido": """
void main() {
    vec2 p = centro() * (1.4 - 0.35 * bass);
    float a = atan(p.y, p.x);
    float r = length(p);
    float seg = 6.2831853 / 10.0;
    a = abs(mod(a + t * 0.12, seg) - seg * 0.5);
    vec2 z = vec2(cos(a), sin(a)) * r;
    vec2 k = vec2(0.72 + 0.18 * sin(t * 0.43), 0.65 + 0.18 * cos(t * 0.37 + mid * 1.5));
    float trap = 1e9;
    for (int i = 0; i < 6; i++) {
        z = abs(z) / clamp(dot(z, z), 0.15, 1.8) - k;
        trap = min(trap, length(z));
    }
    float glow = exp(-trap * (3.5 - 1.5 * beat));
    vec3 c = hsv(vec3(hue + trap * 0.45 + r * 0.25 + t * 0.04, 0.95, glow * (0.7 + 0.6 * bass + 0.4 * beat)));
    c += hsv(vec3(hue + 0.5, 0.8, 0.25 * high)) * smoothstep(0.18, 0.0, abs(trap - 0.25));
    gl_FragColor = vec4(max(c, rastro(0.02 + 0.025 * bass, 0.012, 0.88)), 1.0);
}""",
    # laser beams from two sources at the bottom, like a stage
    "lasers": """
float feixes(vec2 d, float n, float giro) {
    float a = atan(d.x, d.y);
    return pow(abs(cos(a * n + giro)), 70.0) * smoothstep(0.0, 0.15, length(d));
}
void main() {
    vec2 p = centro();
    float n = 4.0 + floor(mid * 7.0);
    float l1 = feixes(p - vec2(-0.5, -0.55), n, sin(t * 0.95) * 1.6);
    float l2 = feixes(p - vec2(0.5, -0.55), n, -sin(t * 0.85) * 1.6);
    float l3 = feixes(p - vec2(0.0, 0.6), n * 0.5, cos(t * 0.6) * 1.2) * (0.4 + 0.6 * high);
    vec3 c = hsv(vec3(hue, 1.0, 1.0)) * l1
           + hsv(vec3(hue + 0.45, 1.0, 1.0)) * l2
           + hsv(vec3(hue + 0.72, 0.9, 1.0)) * l3;
    c *= 0.55 + 1.25 * beat + 0.55 * high;
    c += hsv(vec3(hue + 0.25, 0.85, 0.08 * bass));
    gl_FragColor = vec4(max(c, rastro(0.018, 0.008 * sin(t), 0.82)), 1.0);
}""",
    # cymatics standing-wave interference mandala
    "onda": """
void main() {
    vec2 p = centro() * 4.5;
    float f = 3.5 + 2.0 * bass;
    float w = 0.0;
    for (int i = 0; i < 5; i++) {
        float ang = float(i) * 1.256637 + t * 0.35;
        vec2 src = vec2(cos(ang), sin(ang)) * (1.3 + 0.5 * sin(t * 0.5 + float(i)));
        w += sin(length(p - src) * f - t * 3.5 - beat * 2.5);
    }
    w /= 5.0;
    float ridge = smoothstep(0.25, 0.0, abs(w));
    vec3 c = hsv(vec3(hue + w * 0.35 + length(p) * 0.06, 0.95,
                      (ridge * 0.9 + 0.35 * (0.5 + 0.5 * w)) * (0.55 + 0.6 * inten + 0.4 * beat)));
    gl_FragColor = vec4(max(c, rastro(-0.015, 0.015 * (mid - 0.5), 0.86)), 1.0);
}""",
    # neon grid and striped sun (synthwave)
    "grade": """
void main() {
    vec2 p = centro();
    vec3 c = vec3(0.0);
    vec2 s = p - vec2(0.0, 0.18);
    float rs = 0.32 + 0.055 * bass + 0.045 * beat;
    float k = clamp((0.08 - s.y) / 0.3, 0.0, 1.0);
    bool faixa = fract(s.y * 12.0 - t * bpm / 120.0) < 0.5 * k;
    if (length(s) < rs && p.y > -0.05 && !faixa)
        c = mix(hsv(vec3(hue + 0.83, 0.95, 1.0)), hsv(vec3(hue + 0.08, 0.95, 1.0)), smoothstep(-0.15, 0.5, s.y));
    if (p.y < -0.05) {
        float z = 0.35 / (-p.y + 0.02);
        vec2 g = vec2(p.x * z + 0.25 * sin(z * 0.4 - t), z + t * bpm / 30.0);
        vec2 l = abs(fract(g) - 0.5);
        float linha = smoothstep(0.42, 0.49, max(l.x, l.y));
        c += hsv(vec3(hue + 0.55 + 0.15 * sin(g.y * 0.25), 0.95, 1.0)) * linha * (0.55 + 0.85 * beat) / (1.0 + z * 0.14);
    }
    gl_FragColor = vec4(max(c, rastro(0.008, 0.0, 0.72)), 1.0);
}""",
    # dual counter-rotating hypnotic spiral
    "espiral": """
void main() {
    vec2 p = centro();
    float r = length(p) + 1e-3;
    float a = atan(p.y, p.x);
    float s1 = sin(a * 5.0 + log(r) * 10.0 - t * 3.2 - beat * 2.2);
    float s2 = sin(a * 3.0 - log(r) * 7.0 + t * 2.1 + mid * 3.0);
    float v = smoothstep(0.0, 0.28, s1 * 0.65 + s2 * 0.35) * (0.45 + 0.85 * bass);
    vec3 c = hsv(vec3(hue - log(r) * 0.28 + t * 0.06, 0.98, v));
    c += hsv(vec3(hue + 0.5, 0.7, 1.0)) * (0.3 + 0.5 * high) * smoothstep(0.07, 0.0, abs(r - 0.25 - 0.25 * fase));
    gl_FragColor = vec4(max(c, rastro(-0.025 - 0.025 * bass, 0.032, 0.88)), 1.0);
}""",
    # shattered prism voronoi
    "cristal": """
vec2 hash2(vec2 p) {
    p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
    return fract(sin(p) * 43758.5453);
}
void main() {
    vec2 p = centro() * (3.5 + 1.5 * mid);
    vec2 n = floor(p), f = fract(p);
    float d1 = 8.0, d2 = 8.0;
    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            vec2 g = vec2(float(i), float(j));
            vec2 o = 0.5 + 0.45 * sin(t * 1.3 + 6.2831 * hash2(n + g));
            float d = length(g + o - f);
            if (d < d1) { d2 = d1; d1 = d; }
            else if (d < d2) { d2 = d; }
        }
    }
    float edge = smoothstep(0.14, 0.0, d2 - d1);
    vec3 c = hsv(vec3(hue + d1 * 0.6 + t * 0.05, 0.95, edge * (0.7 + 0.8 * beat + 0.4 * high)));
    c += hsv(vec3(hue + 0.35 + d2 * 0.4, 0.85, (1.0 - d1) * 0.28 * bass));
    gl_FragColor = vec4(max(c, rastro(0.018, -0.015, 0.85)), 1.0);
}""",
}

FINAL = """
#version 120
varying vec2 uv;
uniform sampler2D cena;
uniform float beat, flash, brilho;
void main() {
    vec2 q = uv - 0.5;
    vec2 d = q * (0.010 * beat + 0.002);              // radial prism aberration on the beat
    vec2 p = vec2(-q.y, q.x) * (0.003 * beat);        // slight rotational dispersion
    vec3 c = vec3(
        texture2D(cena, uv + d + p).r,
        texture2D(cena, uv).g,
        texture2D(cena, uv - d - p).b
    );
    // lightweight 4-tap glow
    vec2 e = vec2(0.0035, 0.0035);
    vec3 glow = (
        texture2D(cena, uv + vec2(e.x, 0.0)).rgb +
        texture2D(cena, uv - vec2(e.x, 0.0)).rgb +
        texture2D(cena, uv + vec2(0.0, e.y)).rgb +
        texture2D(cena, uv - vec2(0.0, e.y)).rgb
    ) * 0.25;
    c = max(c, c * 0.85 + glow * (0.28 + 0.25 * beat));
    c *= 1.0 - 0.42 * dot(q, q) * 2.0;                // vignette
    c *= brilho;                                      // dimmer in standby
    c = mix(c, vec3(0.85, 0.9, 1.0), flash);          // flashes: cool white, never red
    gl_FragColor = vec4(c, 1.0);
}
"""


# ------------------------------------------------------------------------------------------------
# Renderer
# ------------------------------------------------------------------------------------------------
def main():
    ap = argparse.ArgumentParser(description="Imagens psicodélicas que reagem ao som (Raspberry Pi).")
    ap.add_argument("--janela", action="store_true", help="numa janela, em vez de tela cheia")
    ap.add_argument("--arquivo", help="analisa um WAV em vez do microfone")
    ap.add_argument("--demo", action="store_true", help="batida interna de 126 BPM, sem microfone nem rede (para mostrar)")
    ap.add_argument("--sem-rede", action="store_true", help="não espera o som do OBS pela rede")
    ap.add_argument("--escala", type=float, default=1 / 3, help="resolução interna em relação à tela (1/3 = 640x360 em Full HD)")
    ap.add_argument("--sem-flash", action="store_true", help="sem flashes de tela cheia")
    ap.add_argument("--foto", help="salva algumas imagens nesta pasta e sai (teste)")
    ap.add_argument("--cena", choices=list(CENAS), help="começa nesta cena")
    args = ap.parse_args()

    import pygame
    from OpenGL import GL as gl
    from OpenGL.GL import shaders
    from OpenGL.GL.framebufferobjects import (glBindFramebuffer, glCheckFramebufferStatus, glFramebufferTexture2D,
                                              glGenFramebuffers)

    pygame.init()
    if args.janela or args.foto:
        tela = pygame.display.set_mode((960, 540), pygame.OPENGL | pygame.DOUBLEBUF)
    else:
        tela = pygame.display.set_mode((0, 0), pygame.OPENGL | pygame.DOUBLEBUF | pygame.FULLSCREEN, vsync=1)
    pygame.display.set_caption("Robocode Rave")
    # SDL leaves a GL error behind when it creates the context; PyOpenGL would blame the next call
    while gl.glGetError() != gl.GL_NO_ERROR:
        pass
    pygame.mouse.set_visible(False)
    L, A = tela.get_size()

    def programa(frag):
        p = shaders.compileProgram(shaders.compileShader(VERT, gl.GL_VERTEX_SHADER),
                                   shaders.compileShader(frag, gl.GL_FRAGMENT_SHADER), validate=False)
        return p, {n: gl.glGetUniformLocation(p, n) for n in
                   ("t", "beat", "bass", "mid", "high", "fase", "hue", "inten", "bpm", "res", "prev", "cena", "flash", "brilho")}

    progs = {n: programa(COMUM + f) for n, f in CENAS.items()}
    final = programa(FINAL)
    nomes = list(CENAS)

    quad = np.array([-1, -1, 1, -1, -1, 1, 1, 1], np.float32)
    vbo = gl.glGenBuffers(1)
    gl.glBindBuffer(gl.GL_ARRAY_BUFFER, vbo)
    gl.glBufferData(gl.GL_ARRAY_BUFFER, quad.nbytes, quad, gl.GL_STATIC_DRAW)

    def alvo(w, h):
        tex = gl.glGenTextures(1)
        gl.glBindTexture(gl.GL_TEXTURE_2D, tex)
        gl.glTexImage2D(gl.GL_TEXTURE_2D, 0, gl.GL_RGBA, w, h, 0, gl.GL_RGBA, gl.GL_UNSIGNED_BYTE, None)
        for k, v in ((gl.GL_TEXTURE_MIN_FILTER, gl.GL_LINEAR), (gl.GL_TEXTURE_MAG_FILTER, gl.GL_LINEAR),
                     (gl.GL_TEXTURE_WRAP_S, gl.GL_CLAMP_TO_EDGE), (gl.GL_TEXTURE_WRAP_T, gl.GL_CLAMP_TO_EDGE)):
            gl.glTexParameteri(gl.GL_TEXTURE_2D, k, v)
        fbo = glGenFramebuffers(1)
        glBindFramebuffer(gl.GL_FRAMEBUFFER, fbo)
        glFramebufferTexture2D(gl.GL_FRAMEBUFFER, gl.GL_COLOR_ATTACHMENT0, gl.GL_TEXTURE_2D, tex, 0)
        assert glCheckFramebufferStatus(gl.GL_FRAMEBUFFER) == gl.GL_FRAMEBUFFER_COMPLETE
        gl.glClear(gl.GL_COLOR_BUFFER_BIT)
        return fbo, tex

    escala = args.escala
    def criar_alvos():
        w, h = max(64, round(L * escala)), max(36, round(A * escala))
        return w, h, [alvo(w, h), alvo(w, h)]
    w, h, alvos = criar_alvos()

    def desenhar(prog, locs):
        gl.glUseProgram(prog)
        pos = gl.glGetAttribLocation(prog, "pos")
        gl.glBindBuffer(gl.GL_ARRAY_BUFFER, vbo)
        gl.glEnableVertexAttribArray(pos)
        gl.glVertexAttribPointer(pos, 2, gl.GL_FLOAT, False, 0, None)
        gl.glDrawArrays(gl.GL_TRIANGLE_STRIP, 0, 4)

    # one analyser per source: each keeps its own gain and tempo
    entradas = []           # (name, input), best first
    if not args.demo:
        if not (args.sem_rede or args.arquivo):
            porta = int(os.environ.get("RAVE_PORTA") or 1935)
            entradas.append(("rede", Rede(Analisador(), porta)))
            threading.Thread(target=anunciar, args=(porta,), daemon=True).start()
        entradas.append(("arquivo" if args.arquivo else "microfone", Entrada(Analisador(), args.arquivo)))
        for _, e in entradas:
            e.start()
    sem_som = ("demo", Demo()) if args.demo else ("espera", Espera())
    nome_fonte = None
    t_cena = 0.0            # scene clock: runs slower in standby
    ritmo = 1.0             # 1 with real sound, 0.35 in standby (eased)
    brilho = 1.0            # 1 with real sound, 0.45 in standby (eased)

    cena = nomes.index(args.cena) if args.cena else 0
    batida_troca = None
    pulso = 0.0
    flash = 0.0
    ultimo_flash = -10.0
    flashes = not args.sem_flash
    hue = 0.0
    t0 = time.monotonic()
    anterior = t0
    tempos = deque(maxlen=90)
    lento_desde = None
    fotos = 0
    relogio = pygame.time.Clock()
    if args.foto:
        os.makedirs(args.foto, exist_ok=True)

    while True:
        for e in pygame.event.get():
            if e.type == pygame.QUIT or (e.type == pygame.KEYDOWN and e.key in (pygame.K_ESCAPE, pygame.K_q)):
                pygame.quit(); return
            if e.type == pygame.KEYDOWN and e.key in (pygame.K_SPACE, pygame.K_RIGHT):
                cena = (cena + 1) % len(nomes)
            if e.type == pygame.KEYDOWN and e.key == pygame.K_f:
                flashes = not flashes

        agora = time.monotonic()
        dt = min(0.1, agora - anterior)
        anterior = agora
        t = agora - t0
        som, fonte = next(((n, e.a) for n, e in entradas if e.ativa), sem_som)
        if som != nome_fonte:
            print(f"rave: som agora vem de: {som}", flush=True)
            nome_fonte = som
            batida_troca = None     # each source counts beats on its own
        grave, medio, agudo, bpm, fase, batidas, onset, inten, drop = fonte.ler()
        espera = som == "espera"
        k = 1 - math.exp(-dt / 1.5)                 # ~1.5 s fade between standby and music
        ritmo += ((0.35 if espera else 1.0) - ritmo) * k
        brilho += ((0.45 if espera else 1.0) - brilho) * k
        t_cena += dt * ritmo

        # beat pulse: jumps on an onset, decays in ~0.2 s
        if onset > 0:
            pulso = max(pulso, 0.5 + 0.5 * onset)
            hue += 0.07 + 0.05 * onset
        pulso *= math.exp(-dt / 0.12)
        hue += dt * ritmo * (0.02 + 0.05 * medio)

        # scene changes: every 32 beats, or right away on a drop
        if batida_troca is None:
            batida_troca = batidas + 32
        if batidas >= batida_troca or drop:
            cena = (cena + 1) % len(nomes)
            if os.environ.get("RAVE_FPS"):
                print(f"rave: t={t:.1f}s cena -> {nomes[cena]} ({'drop' if drop else '32 batidas'}), {bpm:.0f} BPM", flush=True)
            batida_troca = batidas + 32
            if drop and flashes and agora - ultimo_flash > FLASH_MIN_INTERVALO:
                flash, ultimo_flash = 0.7, agora
        # flashes on strong beats only, never faster than FLASH_MIN_INTERVALO
        if flashes and not espera and onset > 0.85 and grave > 0.7 and agora - ultimo_flash > FLASH_MIN_INTERVALO * 2:
            flash, ultimo_flash = 0.35, agora
        flash *= math.exp(-dt / 0.06)

        # 1) scene into the small target, reading the previous frame (feedback)
        destino, origem = alvos
        glBindFramebuffer(gl.GL_FRAMEBUFFER, destino[0])
        gl.glViewport(0, 0, w, h)
        prog, loc = progs[nomes[cena]]
        gl.glUseProgram(prog)
        gl.glActiveTexture(gl.GL_TEXTURE0)
        gl.glBindTexture(gl.GL_TEXTURE_2D, origem[1])
        for nome, valor in (("t", t_cena), ("beat", pulso), ("bass", grave), ("mid", medio), ("high", agudo),
                            ("fase", fase), ("hue", hue % 1.0), ("inten", inten), ("bpm", bpm)):
            if loc[nome] >= 0:
                gl.glUniform1f(loc[nome], valor)
        if loc["res"] >= 0:
            gl.glUniform2f(loc["res"], w, h)
        if loc["prev"] >= 0:
            gl.glUniform1i(loc["prev"], 0)
        desenhar(prog, loc)

        # 2) small target -> screen, with the finishing touches
        glBindFramebuffer(gl.GL_FRAMEBUFFER, 0)
        gl.glViewport(0, 0, L, A)
        prog, loc = final
        gl.glUseProgram(prog)
        gl.glBindTexture(gl.GL_TEXTURE_2D, destino[1])
        gl.glUniform1i(loc["cena"], 0)
        gl.glUniform1f(loc["beat"], pulso)
        gl.glUniform1f(loc["flash"], flash)
        gl.glUniform1f(loc["brilho"], brilho)
        desenhar(prog, loc)
        alvos.reverse()

        if args.foto and t > 1.0 and int(t * 2) > fotos:
            px = gl.glReadPixels(0, 0, L, A, gl.GL_RGB, gl.GL_UNSIGNED_BYTE)
            img = pygame.image.frombuffer(px, (L, A), "RGB")
            pygame.image.save(pygame.transform.flip(img, False, True), os.path.join(args.foto, f"{fotos:02d}-{nomes[cena]}.png"))
            fotos += 1
            cena = fotos % len(nomes)
            if fotos >= 2 * len(nomes):
                pygame.quit(); return

        pygame.display.flip()
        if args.janela or args.foto:
            relogio.tick(60)

        # automatic quality: too slow for 3 s -> smaller internal picture
        tempos.append(dt)
        fps = len(tempos) / max(1e-6, sum(tempos))
        intervalo = float(os.environ.get("RAVE_FPS") or 0)
        intervalo = 5.0 if 0 < intervalo <= 1 else intervalo
        if intervalo and int(agora / intervalo) != int((agora - dt) / intervalo):
            print(f"rave: {fps:.1f} fps, interno {w}x{h}, cena {nomes[cena]}, {som}, {bpm:.0f} BPM", flush=True)
        if fps < 22 and len(tempos) == tempos.maxlen and escala > 0.12 and not args.foto:
            lento_desde = lento_desde or agora
            if agora - lento_desde > 3:
                escala *= 0.8
                w, h, alvos = criar_alvos()
                tempos.clear(); lento_desde = None
                print(f"rave: {fps:.0f} fps, resolução interna agora {w}x{h}", flush=True)
        else:
            lento_desde = None


if __name__ == "__main__":
    main()
