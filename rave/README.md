# Seamless YouTube Playlist Player

Streams a YouTube playlist or plays downloaded videos using dual `libmpv` instances rendered into an OpenGL window, with:

- **GPU visual dissolve** (cosine-eased alpha blend between the outgoing and incoming video textures)
- **Equal-power audio crossfade** (`cos` / `sin` volume curves so total loudness stays constant)
- **Silent intro/outro trimming** via `ffmpeg silencedetect` on the stream head/tail
- **Pre-buffering** of the next track in the background while the current track plays
- **Shuffle** (`--shuffle`), **loop** (`--loop`), and **fullscreen** (`--fullscreen`)

## Usage

```bash
~/.venv/bin/python seamless_player.py "https://www.youtube.com/playlist?list=..."
```

Common options:

```bash
~/.venv/bin/python seamless_player.py "https://www.youtube.com/playlist?list=..." \
  --crossfade 5.0 \
  --shuffle \
  --loop \
  --fullscreen
```

Run `--help` to see all flags (`--silence-db`, `--no-trim-silence`, `--max-height`, `--volume`, etc.).

## Offline playback

While connected to the internet, download a playlist (or a single video):

```bash
~/.venv/bin/python seamless_player.py "https://www.youtube.com/playlist?list=..." \
  --download --download-dir ./rave-videos
```

The download command exits after saving the files. It requires `ffmpeg` to
merge separate video and audio streams. Keep each playlist in its own directory.
Then play that directory without an internet connection:

```bash
~/.venv/bin/python seamless_player.py ./rave-videos --offline --loop
```

Offline mode uses local video files in filename order and requires `ffprobe`
(normally included with `ffmpeg`). It does not contact YouTube. Both modes
preload the next track while the current one plays; a stalled preload is skipped
after 45 seconds so another track can be tried.

If a track fails to load, the player logs the error and skips it. When a
transition is due, it waits up to 15 seconds for the next track without
blocking the window. With `--loop`, if every track fails, it retries after
five seconds.

## Keyboard Controls

| Key | Action |
|---|---|
| `F` / `F11` | Toggle fullscreen |
| `Space` / `P` | Pause / Resume |
| `N` / `Right` | Crossfade immediately to the next track |
| `Q` / `Esc` | Quit |
