#!/home/ensismoebius/.venv/bin/python
"""Seamless YouTube playlist player with real-time GPU visual dissolve and equal-power audio crossfade.

Streams from YouTube or plays downloaded videos using dual libmpv instances
rendered into OpenGL FBOs.
"""

from __future__ import annotations

import argparse
import ctypes
import logging
import math
import random
import re
import subprocess
import sys
import threading
import time
from concurrent.futures import Future, ThreadPoolExecutor
from dataclasses import dataclass
from pathlib import Path
from typing import Optional

import glfw
import mpv
from OpenGL import GL
from OpenGL.GL import shaders
import yt_dlp

logging.basicConfig(
    level=logging.INFO,
    format="[%(asctime)s] %(levelname)s: %(message)s",
    datefmt="%H:%M:%S",
)
log = logging.getLogger("seamless_player")

VERTEX_SHADER_SRC = """
#version 330 core
layout (location = 0) in vec2 aPos;
layout (location = 1) in vec2 aTexCoord;
out vec2 vTexCoord;
void main() {
    gl_Position = vec4(aPos, 0.0, 1.0);
    vTexCoord = aTexCoord;
}
"""

FRAGMENT_SHADER_SRC = """
#version 330 core
in vec2 vTexCoord;
out vec4 FragColor;
uniform sampler2D uTexA;
uniform sampler2D uTexB;
uniform float uMix;
void main() {
    vec4 colA = texture(uTexA, vTexCoord);
    vec4 colB = texture(uTexB, vTexCoord);
    FragColor = mix(colA, colB, clamp(uMix, 0.0, 1.0));
}
"""

SILENCE_START_RE = re.compile(r"silence_start:\s*([0-9]+(?:\.[0-9]+)?)")
SILENCE_END_RE = re.compile(r"silence_end:\s*([0-9]+(?:\.[0-9]+)?)")
VIDEO_EXTENSIONS = {".avi", ".m4v", ".mkv", ".mov", ".mp4", ".mpeg", ".mpg", ".webm"}
PRELOAD_TIMEOUT = 45.0


@dataclass
class PlaylistItem:
    index: int
    title: str
    webpage_url: str
    duration_hint: Optional[float] = None


@dataclass
class ResolvedTrack:
    item: PlaylistItem
    video_url: str
    audio_url: Optional[str]
    duration: float
    start_offset: float
    end_trim: float


def fetch_playlist(playlist_url: str) -> list[PlaylistItem]:
    """Extract flat playlist entries from a YouTube playlist or video URL."""
    ydl_opts = {
        "extract_flat": "in_playlist",
        "quiet": True,
        "no_warnings": True,
        "ignoreerrors": True,
    }
    with yt_dlp.YoutubeDL(ydl_opts) as ydl:
        info = ydl.extract_info(playlist_url, download=False)

    if not info:
        raise RuntimeError(f"Could not extract info from {playlist_url}")

    entries = info.get("entries")
    if entries is None:
        # Single video fallback
        entries = [info]

    items: list[PlaylistItem] = []
    for idx, entry in enumerate(entries):
        if not entry:
            continue
        url = entry.get("url") or entry.get("webpage_url")
        if not url:
            continue
        if not url.startswith("http"):
            url = f"https://www.youtube.com/watch?v={url}"
        items.append(
            PlaylistItem(
                index=idx,
                title=entry.get("title") or f"Track {idx + 1}",
                webpage_url=url,
                duration_hint=entry.get("duration"),
            )
        )

    if not items:
        raise RuntimeError("Playlist is empty or no playable entries were found.")
    return items


def fetch_local_playlist(directory: str) -> list[PlaylistItem]:
    path = Path(directory).expanduser().resolve()
    if not path.is_dir():
        raise ValueError(f"Offline video directory does not exist: {path}")
    files = sorted(
        (entry for entry in path.iterdir()
         if entry.is_file()
         and entry.suffix.lower() in VIDEO_EXTENSIONS
         and not re.match(r"^\d+-[a-zA-Z0-9_-]+\.f[a-zA-Z0-9_-]+\.[^.]+$", entry.name)),
        key=lambda entry: entry.name.casefold(),
    )
    if not files:
        raise ValueError(f"No offline videos found in {path}")
    return [PlaylistItem(i, entry.stem, str(entry)) for i, entry in enumerate(files)]


def video_format(max_height: int) -> str:
    return (
        f"bestvideo[height<={max_height}][ext=mp4]+bestaudio[ext=m4a]/"
        f"bestvideo[height<={max_height}]+bestaudio/"
        f"best[height<={max_height}]/best"
    )


def download_playlist(playlist_url: str, directory: str, max_height: int) -> None:
    path = Path(directory).expanduser().resolve()
    path.mkdir(parents=True, exist_ok=True)
    options = {
        "format": video_format(max_height),
        "outtmpl": str(path / "%(playlist_index|0)05d-%(id)s.%(ext)s"),
        "noplaylist": False,
        "overwrites": False,
    }
    with yt_dlp.YoutubeDL(options) as ydl:
        if ydl.download([playlist_url]) != 0:
            raise RuntimeError("One or more videos could not be downloaded.")
    log.info("Downloads saved to %s", path)


def _detect_silence_bounds(
    audio_url: str,
    duration: float,
    noise_db: float,
    max_intro_scan: float,
    max_outro_scan: float,
) -> tuple[float, float]:
    """Use ffmpeg silencedetect on only the head and tail of the audio stream."""
    start_offset = 0.0
    end_trim = duration

    if duration <= 0:
        return start_offset, end_trim

    # 1. Scan intro (first max_intro_scan seconds)
    intro_scan = min(max_intro_scan, duration * 0.4)
    if intro_scan > 1.0:
        cmd = [
            "ffmpeg",
            "-hide_banner",
            "-nostats",
            "-t",
            f"{intro_scan:.2f}",
            "-i",
            audio_url,
            "-vn",
            "-af",
            f"silencedetect=noise={noise_db}dB:d=0.4",
            "-f",
            "null",
            "-",
        ]
        try:
            res = subprocess.run(cmd, capture_output=True, text=True, timeout=15)
            stderr = res.stderr
            starts = [float(m) for m in SILENCE_START_RE.findall(stderr)]
            ends = [float(m) for m in SILENCE_END_RE.findall(stderr)]
            if starts and starts[0] <= 0.5 and ends:
                start_offset = min(ends[0], intro_scan)
        except (subprocess.TimeoutExpired, OSError) as exc:
            log.debug("Intro silence scan skipped: %s", exc)

    # 2. Scan outro (last max_outro_scan seconds)
    outro_scan = min(max_outro_scan, max(0.0, duration - start_offset - 2.0))
    if outro_scan > 1.0:
        seek_pos = max(0.0, duration - outro_scan)
        cmd = [
            "ffmpeg",
            "-hide_banner",
            "-nostats",
            "-ss",
            f"{seek_pos:.2f}",
            "-i",
            audio_url,
            "-vn",
            "-af",
            f"silencedetect=noise={noise_db}dB:d=0.4",
            "-f",
            "null",
            "-",
        ]
        try:
            res = subprocess.run(cmd, capture_output=True, text=True, timeout=15)
            stderr = res.stderr
            starts = [float(m) for m in SILENCE_START_RE.findall(stderr)]
            ends = [float(m) for m in SILENCE_END_RE.findall(stderr)]
            if starts:
                last_start_abs = seek_pos + starts[-1]
                # Silence runs to the end if there is no end after last_start, or end is within 0.6s of EOF
                runs_to_eof = len(ends) < len(starts) or (seek_pos + ends[-1] >= duration - 0.6)
                if runs_to_eof and last_start_abs > start_offset + 2.0:
                    end_trim = last_start_abs
        except (subprocess.TimeoutExpired, OSError) as exc:
            log.debug("Outro silence scan skipped: %s", exc)

    return start_offset, end_trim


def resolve_track(
    item: PlaylistItem,
    max_height: int,
    trim_silence: bool,
    silence_db: float,
    max_intro_scan: float,
    max_outro_scan: float,
    offline: bool = False,
) -> ResolvedTrack:
    """Resolve streams or inspect a local file and optionally detect silence."""
    if offline:
        probe = subprocess.run(
            ["ffprobe", "-v", "error", "-show_entries", "format=duration",
             "-of", "default=noprint_wrappers=1:nokey=1", item.webpage_url],
            capture_output=True, text=True, timeout=15, check=True,
        )
        duration = float(probe.stdout.strip())
        video_url = item.webpage_url
        audio_url = None
    else:
        ydl_opts = {
            "format": video_format(max_height),
            "quiet": True,
            "no_warnings": True,
            "socket_timeout": 15,
            "retries": 2,
            "extractor_retries": 2,
        }
        with yt_dlp.YoutubeDL(ydl_opts) as ydl:
            info = ydl.extract_info(item.webpage_url, download=False)

        if not info:
            raise RuntimeError(f"Failed to resolve stream URLs for {item.title}")

        duration = float(info.get("duration") or item.duration_hint or 0.0)
        requested = info.get("requested_formats")
        if requested and len(requested) >= 2:
            video_url = requested[0]["url"]
            audio_url = requested[1]["url"]
        else:
            video_url = info.get("url")
            audio_url = None

    if not video_url:
        raise RuntimeError(f"No stream URL found for {item.title}")

    start_offset = 0.0
    end_trim = duration
    if trim_silence and duration > 0:
        probe_url = audio_url or video_url
        start_offset, end_trim = _detect_silence_bounds(
            probe_url, duration, silence_db, max_intro_scan, max_outro_scan
        )
        if start_offset > 0.2 or (duration - end_trim) > 0.2:
            log.info(
                "Trimmed silence for '%s': start=%.2fs, end=%.2fs (of %.2fs)",
                item.title,
                start_offset,
                end_trim,
                duration,
            )

    return ResolvedTrack(
        item=item,
        video_url=video_url,
        audio_url=audio_url,
        duration=duration,
        start_offset=start_offset,
        end_trim=end_trim,
    )


class FBO:
    """Offscreen OpenGL framebuffer + color texture for one mpv render context."""

    def __init__(self, width: int, height: int) -> None:
        self.width = max(1, width)
        self.height = max(1, height)
        self.fbo_id = GL.glGenFramebuffers(1)
        self.tex_id = GL.glGenTextures(1)
        self._configure()

    def _configure(self) -> None:
        GL.glBindTexture(GL.GL_TEXTURE_2D, self.tex_id)
        GL.glTexImage2D(
            GL.GL_TEXTURE_2D,
            0,
            GL.GL_RGBA8,
            self.width,
            self.height,
            0,
            GL.GL_RGBA,
            GL.GL_UNSIGNED_BYTE,
            None,
        )
        GL.glTexParameteri(GL.GL_TEXTURE_2D, GL.GL_TEXTURE_MIN_FILTER, GL.GL_LINEAR)
        GL.glTexParameteri(GL.GL_TEXTURE_2D, GL.GL_TEXTURE_MAG_FILTER, GL.GL_LINEAR)
        GL.glTexParameteri(GL.GL_TEXTURE_2D, GL.GL_TEXTURE_WRAP_S, GL.GL_CLAMP_TO_EDGE)
        GL.glTexParameteri(GL.GL_TEXTURE_2D, GL.GL_TEXTURE_WRAP_T, GL.GL_CLAMP_TO_EDGE)

        GL.glBindFramebuffer(GL.GL_FRAMEBUFFER, self.fbo_id)
        GL.glFramebufferTexture2D(
            GL.GL_FRAMEBUFFER,
            GL.GL_COLOR_ATTACHMENT0,
            GL.GL_TEXTURE_2D,
            self.tex_id,
            0,
        )
        GL.glBindFramebuffer(GL.GL_FRAMEBUFFER, 0)
        GL.glBindTexture(GL.GL_TEXTURE_2D, 0)

    def resize(self, width: int, height: int) -> None:
        w, h = max(1, width), max(1, height)
        if w == self.width and h == self.height:
            return
        self.width, self.height = w, h
        self._configure()

    def destroy(self) -> None:
        GL.glDeleteFramebuffers(1, [self.fbo_id])
        GL.glDeleteTextures(1, [self.tex_id])


class PlayerSlot:
    """Encapsulates one libmpv instance, its OpenGL render context, and its FBO."""

    def __init__(self, slot_id: int, fb_w: int, fb_h: int, get_proc_addr_fn) -> None:
        self.slot_id = slot_id
        self.needs_render = threading.Event()
        self.track: Optional[ResolvedTrack] = None
        self.eof_reached = False
        self.loaded = threading.Event()
        self.failed = threading.Event()
        self._state_lock = threading.Lock()
        self._entry_id: Optional[int] = None
        self._event_entry_id: Optional[int] = None

        self.player = mpv.MPV(
            vo="libmpv",
            hwdec="auto-safe",
            keep_open="yes",
            pause=True,
            volume=0,
            cache="yes",
            demuxer_max_bytes="64MiB",
            demuxer_readahead_secs=25,
            ytdl=False,
        )
        self.ctx = mpv.MpvRenderContext(
            self.player,
            "opengl",
            opengl_init_params={"get_proc_address": get_proc_addr_fn},
        )
        self.ctx.update_cb = self._on_mpv_update
        self.fbo = FBO(fb_w, fb_h)

        @self.player.property_observer("eof-reached")
        def _on_eof(_name, value):
            with self._state_lock:
                if value and self._entry_id == self._event_entry_id and self._entry_id is not None:
                    self.eof_reached = True

        @self.player.event_callback("start-file")
        def _on_start_file(event):
            with self._state_lock:
                self._event_entry_id = event.data.playlist_entry_id

        @self.player.event_callback("file-loaded")
        def _on_file_loaded(_event):
            with self._state_lock:
                if self._entry_id == self._event_entry_id and self._entry_id is not None:
                    self.loaded.set()
                    glfw.post_empty_event()

        @self.player.event_callback("end-file")
        def _on_end_file(event):
            self._handle_end_file(event.data)

    def _handle_end_file(self, data) -> None:
        with self._state_lock:
            if (
                data.reason == mpv.MpvEventEndFile.ERROR
                and data.playlist_entry_id == self._entry_id
                and self._entry_id is not None
            ):
                log.warning(
                    "Playback failed in slot %d: %s",
                    self.slot_id,
                    mpv.ErrorCode.human_readable(data.error),
                )
                self.eof_reached = True
                self.failed.set()
                glfw.post_empty_event()

    def _on_mpv_update(self) -> None:
        self.needs_render.set()
        glfw.post_empty_event()

    def load(self, track: ResolvedTrack, paused: bool = True, volume: float = 0.0) -> None:
        self.track = track
        self.player.pause = paused
        self.player.volume = volume

        # Reset external audio files before loading new media
        try:
            self.player.command("audio-remove")
        except Exception:
            pass

        self.player.start = f"{track.start_offset:.3f}" if track.start_offset > 0 else "none"
        if track.audio_url:
            self.player.audio_files = [track.audio_url]
        else:
            self.player.audio_files = []

        # Serialize event callbacks until the new playlist entry ID is known.
        with self._state_lock:
            self.eof_reached = False
            self.loaded.clear()
            self.failed.clear()
            self._entry_id = None
            result = self.player.command("loadfile", track.video_url, "replace")
            if not isinstance(result, dict) or "playlist_entry_id" not in result:
                raise RuntimeError("libmpv did not return a playlist entry ID")
            self._entry_id = result["playlist_entry_id"]

    def time_pos(self) -> float:
        try:
            val = self.player.time_pos
            return float(val) if val is not None else 0.0
        except Exception:
            return 0.0

    def duration(self) -> float:
        try:
            val = self.player.duration
            if val is not None and val > 0:
                return float(val)
        except Exception:
            pass
        return self.track.duration if self.track else 0.0

    def render_if_needed(self) -> None:
        if self.needs_render.is_set():
            self.needs_render.clear()
        if self.ctx.update():
            self.ctx.render(
                flip_y=True,
                opengl_fbo={"w": self.fbo.width, "h": self.fbo.height, "fbo": self.fbo.fbo_id},
            )

    def destroy(self) -> None:
        self.ctx.update_cb = None
        self.ctx.free()
        self.fbo.destroy()
        self.player.terminate()


class SeamlessPlaylistPlayer:
    """Coordinates playlist scheduling, pre-buffering, OpenGL dissolve, and equal-power audio crossfade."""

    def __init__(self, args: argparse.Namespace) -> None:
        self.args = args
        self.items = (
            fetch_local_playlist(args.playlist_url)
            if args.offline else fetch_playlist(args.playlist_url)
        )
        if args.shuffle:
            random.shuffle(self.items)
        log.info("Loaded %d playlist item(s).", len(self.items))

        self.cursor = 0
        self.executor = ThreadPoolExecutor(max_workers=2, thread_name_prefix="yt-prefetch")
        self.pending_futures: dict[int, Future[ResolvedTrack]] = {}

        self.fullscreen = args.fullscreen
        self.paused = False
        self.force_next = False
        self.windowed_rect = (100, 100, args.width, args.height)

        self._init_window_and_gl()
        fb_w, fb_h = glfw.get_framebuffer_size(self.window)
        self.slots = [
            PlayerSlot(0, fb_w, fb_h, self._get_proc_address),
            PlayerSlot(1, fb_w, fb_h, self._get_proc_address),
        ]
        self.active_idx = 0
        self.standby_idx = 1

        self.transitioning = False
        self.transition_start = 0.0
        self.transition_duration = args.crossfade
        self.standby_loaded_cursor: Optional[int] = None
        self.consecutive_failures = 0
        self.retry_after = 0.0
        self.shuffle_cycle_prepared = False
        self.transition_wait_cursor: Optional[int] = None
        self.transition_wait_start = 0.0
        self.preload_cursor: Optional[int] = None
        self.preload_start = 0.0

    def _init_window_and_gl(self) -> None:
        if not glfw.init():
            raise RuntimeError("Failed to initialize GLFW")

        glfw.window_hint(glfw.CONTEXT_VERSION_MAJOR, 3)
        glfw.window_hint(glfw.CONTEXT_VERSION_MINOR, 3)
        glfw.window_hint(glfw.OPENGL_PROFILE, glfw.OPENGL_CORE_PROFILE)

        monitor = glfw.get_primary_monitor() if self.fullscreen else None
        if monitor:
            mode = glfw.get_video_mode(monitor)
            w, h = mode.size.width, mode.size.height
        else:
            w, h = self.args.width, self.args.height

        self.window = glfw.create_window(w, h, "Seamless YouTube Player", monitor, None)
        if not self.window:
            glfw.terminate()
            raise RuntimeError("Failed to create GLFW window")

        glfw.make_context_current(self.window)
        glfw.swap_interval(1)
        glfw.set_key_callback(self.window, self._on_key)
        glfw.set_framebuffer_size_callback(self.window, self._on_resize)

        # Build proc address wrapper compatible with python-mpv
        self._get_proc_address = mpv.MpvGlGetProcAddressFn(
            lambda _ctx, name: glfw.get_proc_address(name.decode("utf-8"))
        )

        # Compile shader program
        vs = shaders.compileShader(VERTEX_SHADER_SRC, GL.GL_VERTEX_SHADER)
        fs = shaders.compileShader(FRAGMENT_SHADER_SRC, GL.GL_FRAGMENT_SHADER)
        self.shader = shaders.compileProgram(vs, fs)
        self.u_tex_a = GL.glGetUniformLocation(self.shader, "uTexA")
        self.u_tex_b = GL.glGetUniformLocation(self.shader, "uTexB")
        self.u_mix = GL.glGetUniformLocation(self.shader, "uMix")

        # Fullscreen quad VAO/VBO
        quad_vertices = (ctypes.c_float * 16)(
            -1.0,  1.0, 0.0, 1.0,
            -1.0, -1.0, 0.0, 0.0,
             1.0, -1.0, 1.0, 0.0,
             1.0,  1.0, 1.0, 1.0,
        )
        quad_indices = (ctypes.c_uint * 6)(0, 1, 2, 0, 2, 3)

        self.vao = GL.glGenVertexArrays(1)
        self.vbo = GL.glGenBuffers(1)
        self.ebo = GL.glGenBuffers(1)

        GL.glBindVertexArray(self.vao)
        GL.glBindBuffer(GL.GL_ARRAY_BUFFER, self.vbo)
        GL.glBufferData(GL.GL_ARRAY_BUFFER, ctypes.sizeof(quad_vertices), quad_vertices, GL.GL_STATIC_DRAW)
        GL.glBindBuffer(GL.GL_ELEMENT_ARRAY_BUFFER, self.ebo)
        GL.glBufferData(GL.GL_ELEMENT_ARRAY_BUFFER, ctypes.sizeof(quad_indices), quad_indices, GL.GL_STATIC_DRAW)

        stride = 4 * ctypes.sizeof(ctypes.c_float)
        GL.glEnableVertexAttribArray(0)
        GL.glVertexAttribPointer(0, 2, GL.GL_FLOAT, GL.GL_FALSE, stride, ctypes.c_void_p(0))
        GL.glEnableVertexAttribArray(1)
        GL.glVertexAttribPointer(1, 2, GL.GL_FLOAT, GL.GL_FALSE, stride, ctypes.c_void_p(2 * ctypes.sizeof(ctypes.c_float)))
        GL.glBindVertexArray(0)

    def _on_resize(self, _window, width: int, height: int) -> None:
        for slot in self.slots:
            slot.fbo.resize(width, height)

    def _toggle_fullscreen(self) -> None:
        self.fullscreen = not self.fullscreen
        if self.fullscreen:
            x, y = glfw.get_window_pos(self.window)
            w, h = glfw.get_window_size(self.window)
            self.windowed_rect = (x, y, w, h)
            monitor = glfw.get_primary_monitor()
            mode = glfw.get_video_mode(monitor)
            glfw.set_window_monitor(
                self.window, monitor, 0, 0, mode.size.width, mode.size.height, mode.refresh_rate
            )
        else:
            x, y, w, h = self.windowed_rect
            glfw.set_window_monitor(self.window, None, x, y, w, h, 0)

    def _on_key(self, _window, key: int, _scancode: int, action: int, _mods: int) -> None:
        if action != glfw.PRESS:
            return
        if key in (glfw.KEY_ESCAPE, glfw.KEY_Q):
            glfw.set_window_should_close(self.window, True)
        elif key in (glfw.KEY_F, glfw.KEY_F11):
            self._toggle_fullscreen()
        elif key in (glfw.KEY_SPACE, glfw.KEY_P):
            self.paused = not self.paused
            self.slots[self.active_idx].player.pause = self.paused
            if self.transitioning:
                self.slots[self.standby_idx].player.pause = self.paused
        elif key in (glfw.KEY_N, glfw.KEY_RIGHT):
            self.force_next = True

    def _next_cursor(self, current: int) -> Optional[int]:
        nxt = current + 1
        if nxt < len(self.items):
            return nxt
        if self.args.loop:
            if self.args.shuffle and not self.shuffle_cycle_prepared:
                random.shuffle(self.items)
                self.shuffle_cycle_prepared = True
            return 0
        return None

    def _schedule_resolve(self, cursor: int) -> Future[ResolvedTrack]:
        if cursor not in self.pending_futures:
            item = self.items[cursor]
            self.pending_futures[cursor] = self.executor.submit(
                resolve_track,
                item,
                self.args.max_height,
                not self.args.no_trim_silence,
                self.args.silence_db,
                self.args.max_intro_scan,
                self.args.max_outro_scan,
                self.args.offline,
            )
        return self.pending_futures[cursor]

    def _ensure_standby_preloaded(self) -> None:
        standby = self.slots[self.standby_idx]
        if self.standby_loaded_cursor is not None and standby.failed.is_set():
            failed_cursor = self.standby_loaded_cursor
            log.warning("Skipping failed preloaded track #%d", failed_cursor + 1)
            self._skip_failed_track(failed_cursor)
            self.standby_loaded_cursor = None

        if time.monotonic() < self.retry_after:
            return
        nxt = self._next_cursor(self.cursor)
        if nxt is None:
            return
        now = time.monotonic()
        if self.preload_cursor != nxt:
            self.preload_cursor = nxt
            self.preload_start = now
        if self.standby_loaded_cursor == nxt and standby.loaded.is_set():
            return
        if now - self.preload_start >= PRELOAD_TIMEOUT:
            log.warning("Timed out preloading track #%d; skipping it.", nxt + 1)
            future = self.pending_futures.get(nxt)
            if future is not None:
                future.cancel()
            self._skip_failed_track(nxt)
            self.standby_loaded_cursor = None
            self.preload_cursor = None
            return
        if self.standby_loaded_cursor == nxt:
            return
        fut = self._schedule_resolve(nxt)
        if fut.done():
            try:
                track = fut.result()
                self.slots[self.standby_idx].load(track, paused=True, volume=0.0)
                self.standby_loaded_cursor = nxt
                log.info("Pre-buffered next: '%s'", track.item.title)
            except Exception as exc:
                log.warning("Skipping unplayable track #%d: %s", nxt + 1, exc)
                self._skip_failed_track(nxt)

    def _skip_failed_track(self, cursor: int) -> None:
        self.pending_futures.pop(cursor, None)
        self.cursor = cursor
        self.consecutive_failures += 1
        if self.args.loop and self.consecutive_failures >= len(self.items):
            self.retry_after = time.monotonic() + 5.0
            self.consecutive_failures = 0
            log.warning("All tracks failed; retrying in 5 seconds.")

    def _start_transition(self) -> bool:
        nxt = self._next_cursor(self.cursor)
        if nxt is None:
            return False

        if self.standby_loaded_cursor != nxt:
            return False

        active_slot = self.slots[self.active_idx]
        standby_slot = self.slots[self.standby_idx]
        if standby_slot.failed.is_set() or not standby_slot.loaded.is_set():
            return False

        # Clamp crossfade for very short tracks
        eff_dur = active_slot.duration()
        if active_slot.track and active_slot.track.end_trim > 0:
            eff_dur = active_slot.track.end_trim - active_slot.track.start_offset
        self.transition_duration = min(self.args.crossfade, max(0.5, eff_dur * 0.4)) if eff_dur > 0 else self.args.crossfade

        standby_slot.player.volume = 0.0
        standby_slot.player.pause = self.paused
        self.transitioning = True
        self.transition_start = time.monotonic()
        log.info(
            "Crossfading (%.1fs) -> '%s'",
            self.transition_duration,
            standby_slot.track.item.title if standby_slot.track else "Next",
        )
        return True

    def _update_playback(self) -> None:
        if self.paused:
            return

        active_slot = self.slots[self.active_idx]
        standby_slot = self.slots[self.standby_idx]

        if not self.transitioning:
            self._ensure_standby_preloaded()

            should_crossfade = self.force_next or active_slot.eof_reached

            if not should_crossfade and active_slot.track:
                pos = active_slot.time_pos()
                end_point = active_slot.track.end_trim if active_slot.track.end_trim > 0 else active_slot.duration()
                if end_point > 0 and pos >= max(0.0, end_point - self.args.crossfade):
                    should_crossfade = True

            if should_crossfade:
                started = self._start_transition()
                if started:
                    self.force_next = False
                    self.transition_wait_cursor = None
                else:
                    nxt = self._next_cursor(self.cursor)
                    now = time.monotonic()
                    if nxt is None or now < self.retry_after:
                        self.transition_wait_cursor = None
                    elif self.transition_wait_cursor != nxt:
                        self.transition_wait_cursor = nxt
                        self.transition_wait_start = now
                    elif now - self.transition_wait_start >= 15.0:
                        log.warning("Timed out waiting for track #%d; skipping it.", nxt + 1)
                        future = self.pending_futures.get(nxt)
                        if future is not None:
                            future.cancel()
                        self._skip_failed_track(nxt)
                        self.standby_loaded_cursor = None
                        self.transition_wait_cursor = None
                if not started and active_slot.eof_reached and self._next_cursor(self.cursor) is None:
                    log.info("Playlist finished.")
                    glfw.set_window_should_close(self.window, True)
                elif not started and self._next_cursor(self.cursor) is None:
                    self.force_next = False
        else:
            if standby_slot.failed.is_set():
                log.warning("Next track failed during crossfade; keeping the current track.")
                active_slot.player.volume = float(self.args.volume)
                standby_slot.player.pause = True
                standby_slot.player.volume = 0.0
                self.transitioning = False
                self.force_next = True
                return
            elapsed = time.monotonic() - self.transition_start
            progress = min(1.0, elapsed / max(0.01, self.transition_duration))

            # Equal-power audio crossfade (constant perceived loudness)
            angle = progress * (math.pi / 2.0)
            base_vol = float(self.args.volume)
            active_slot.player.volume = base_vol * math.cos(angle)
            standby_slot.player.volume = base_vol * math.sin(angle)

            if progress >= 1.0:
                active_slot.player.pause = True
                active_slot.player.volume = 0.0
                standby_slot.player.volume = base_vol

                # Swap active and standby
                self.pending_futures.pop(self.cursor, None)
                self.cursor = self.standby_loaded_cursor if self.standby_loaded_cursor is not None else self.cursor
                self.active_idx, self.standby_idx = self.standby_idx, self.active_idx
                self.standby_loaded_cursor = None
                self.transitioning = False
                self.consecutive_failures = 0
                self.shuffle_cycle_prepared = False
                self.preload_cursor = None

                # Immediately start resolving the following track
                nxt = self._next_cursor(self.cursor)
                if nxt is not None:
                    self._schedule_resolve(nxt)

    def _draw(self) -> None:
        fb_w, fb_h = glfw.get_framebuffer_size(self.window)
        for slot in self.slots:
            slot.render_if_needed()

        GL.glBindFramebuffer(GL.GL_FRAMEBUFFER, 0)
        GL.glViewport(0, 0, fb_w, fb_h)
        GL.glClearColor(0.0, 0.0, 0.0, 1.0)
        GL.glClear(GL.GL_COLOR_BUFFER_BIT)

        mix_alpha = 0.0
        if self.transitioning:
            elapsed = time.monotonic() - self.transition_start
            progress = min(1.0, elapsed / max(0.01, self.transition_duration))
            # Smooth cosine ease-in-out for visual dissolve
            mix_alpha = 0.5 * (1.0 - math.cos(math.pi * progress))

        GL.glUseProgram(self.shader)
        GL.glActiveTexture(GL.GL_TEXTURE0)
        GL.glBindTexture(GL.GL_TEXTURE_2D, self.slots[self.active_idx].fbo.tex_id)
        GL.glUniform1i(self.u_tex_a, 0)

        GL.glActiveTexture(GL.GL_TEXTURE1)
        GL.glBindTexture(GL.GL_TEXTURE_2D, self.slots[self.standby_idx].fbo.tex_id)
        GL.glUniform1i(self.u_tex_b, 1)

        GL.glUniform1f(self.u_mix, mix_alpha)

        GL.glBindVertexArray(self.vao)
        GL.glDrawElements(GL.GL_TRIANGLES, 6, GL.GL_UNSIGNED_INT, None)
        GL.glBindVertexArray(0)

        glfw.swap_buffers(self.window)
        for slot in self.slots:
            slot.ctx.report_swap()

    def run(self) -> None:
        # Resolve and start first playable track
        while self.cursor < len(self.items):
            try:
                first_track = self._schedule_resolve(self.cursor).result()
                break
            except Exception as exc:
                log.warning("Skipping initial track '%s': %s", self.items[self.cursor].title, exc)
                self.cursor += 1
        else:
            raise RuntimeError("No playable tracks in playlist.")

        log.info("Playing: '%s'", first_track.item.title)
        self.slots[self.active_idx].load(first_track, paused=False, volume=float(self.args.volume))

        # Kick off pre-resolve for track #2
        nxt = self._next_cursor(self.cursor)
        if nxt is not None:
            self._schedule_resolve(nxt)

        try:
            while not glfw.window_should_close(self.window):
                glfw.wait_events_timeout(0.016)
                self._update_playback()
                self._draw()
        finally:
            self.executor.shutdown(wait=False, cancel_futures=True)
            for slot in self.slots:
                slot.destroy()
            GL.glDeleteProgram(self.shader)
            GL.glDeleteVertexArrays(1, [self.vao])
            GL.glDeleteBuffers(1, [self.vbo])
            GL.glDeleteBuffers(1, [self.ebo])
            glfw.terminate()


def parse_args(argv: Optional[list[str]] = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Play a YouTube playlist with imperceptible GPU video dissolve and equal-power audio crossfade."
    )
    parser.add_argument("playlist_url", help="YouTube URL, or a local directory with --offline")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--offline", action="store_true", help="Play videos from a local directory without YouTube")
    mode.add_argument("--download", action="store_true", help="Download the URL and exit without playing")
    parser.add_argument("--download-dir", default="rave-videos", help="Download directory (default: rave-videos)")
    parser.add_argument("--crossfade", type=float, default=4.0, help="Crossfade duration in seconds (default: 4.0)")
    parser.add_argument("--volume", type=int, default=100, help="Base playback volume 0-100 (default: 100)")
    parser.add_argument("--max-height", type=int, default=1080, help="Max video height in pixels (default: 1080)")
    parser.add_argument("--shuffle", action="store_true", help="Shuffle the playlist order")
    parser.add_argument("--loop", action="store_true", help="Loop the playlist indefinitely")
    parser.add_argument("--fullscreen", action="store_true", help="Start in fullscreen mode")
    parser.add_argument("--width", type=int, default=1280, help="Window width when not fullscreen (default: 1280)")
    parser.add_argument("--height", type=int, default=720, help="Window height when not fullscreen (default: 720)")
    parser.add_argument("--no-trim-silence", action="store_true", help="Disable skipping silent intros/outros")
    parser.add_argument("--silence-db", type=float, default=-40.0, help="Silence threshold in dB (default: -40)")
    parser.add_argument("--max-intro-scan", type=float, default=15.0, help="Max seconds to scan for intro silence (default: 15)")
    parser.add_argument("--max-outro-scan", type=float, default=20.0, help="Max seconds to scan for outro silence (default: 20)")
    return parser.parse_args(argv)


def main() -> int:
    args = parse_args()
    try:
        if args.download:
            download_playlist(args.playlist_url, args.download_dir, args.max_height)
            return 0
        app = SeamlessPlaylistPlayer(args)
        app.run()
        return 0
    except KeyboardInterrupt:
        return 0
    except Exception as exc:
        log.error("%s", exc)
        return 1


if __name__ == "__main__":
    sys.exit(main())
