# Seamless YouTube Playlist Player

Streams a YouTube playlist directly in memory (no merged video files created) using dual `libmpv` instances rendered into an OpenGL window, with:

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

## Keyboard Controls

| Key | Action |
|---|---|
| `F` / `F11` | Toggle fullscreen |
| `Space` / `P` | Pause / Resume |
| `N` / `Right` | Crossfade immediately to the next track |
| `Q` / `Esc` | Quit |
