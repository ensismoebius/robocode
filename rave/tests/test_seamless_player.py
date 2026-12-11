import argparse
import importlib.util
import sys
import tempfile
import threading
import unittest
import wave
from concurrent.futures import Future
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

path = Path(__file__).resolve().parents[1] / "seamless_player.py"
spec = importlib.util.spec_from_file_location("seamless_player", path)
player = importlib.util.module_from_spec(spec)
sys.modules[spec.name] = player
spec.loader.exec_module(player)


def slot(track=None):
    return SimpleNamespace(
        track=track,
        player=SimpleNamespace(volume=100.0, pause=False),
        loaded=threading.Event(),
        failed=threading.Event(),
        eof_reached=False,
        duration=lambda: 60.0,
        time_pos=lambda: 0.0,
    )


def make_app():
    app = player.SeamlessPlaylistPlayer.__new__(player.SeamlessPlaylistPlayer)
    app.args = argparse.Namespace(loop=False, shuffle=False, crossfade=4.0, volume=100)
    app.items = [player.PlaylistItem(i, f"track {i}", f"url{i}") for i in range(3)]
    app.cursor = 0
    app.active_idx, app.standby_idx = 0, 1
    app.slots = [slot(), slot()]
    app.pending_futures = {}
    app.standby_loaded_cursor = None
    app.transitioning = False
    app.paused = False
    app.force_next = False
    app.window = object()
    app.consecutive_failures = 0
    app.retry_after = 0.0
    app.shuffle_cycle_prepared = False
    app.transition_wait_cursor = None
    app.transition_wait_start = 0.0
    app.preload_cursor = None
    app.preload_start = 0.0
    return app


class PlayerRecoveryTests(unittest.TestCase):
    def test_end_file_error_marks_only_current_entry_failed(self):
        test_slot = player.PlayerSlot.__new__(player.PlayerSlot)
        test_slot.slot_id = 0
        test_slot.failed = threading.Event()
        test_slot.eof_reached = False
        test_slot._state_lock = threading.Lock()
        test_slot._entry_id = 2
        error = SimpleNamespace(
            reason=player.mpv.MpvEventEndFile.ERROR,
            error=-13,
            playlist_entry_id=1,
        )
        with patch.object(player.glfw, "post_empty_event"):
            test_slot._handle_end_file(error)
            self.assertFalse(test_slot.failed.is_set())
            error.playlist_entry_id = 2
            test_slot._handle_end_file(error)
        self.assertTrue(test_slot.failed.is_set())
        self.assertTrue(test_slot.eof_reached)

    def test_transition_does_not_wait_for_pending_resolution(self):
        app = make_app()
        pending = Future()
        app._schedule_resolve = lambda _cursor: pending
        app.force_next = True
        app._update_playback()
        self.assertEqual(app.cursor, 0)
        self.assertTrue(app.force_next)
        self.assertFalse(pending.done())

    def test_transition_waits_for_mpv_to_load_before_fading(self):
        app = make_app()
        app.standby_loaded_cursor = 1
        self.assertFalse(app._start_transition())
        app.slots[1].loaded.set()
        self.assertTrue(app._start_transition())
        self.assertTrue(app.transitioning)

    def test_active_error_advances_to_ready_track(self):
        app = make_app()
        app.slots[0].failed.set()
        app.slots[0].eof_reached = True
        app.slots[1].loaded.set()
        app.standby_loaded_cursor = 1
        app._update_playback()
        self.assertTrue(app.transitioning)

    def test_active_error_at_end_closes_without_loop(self):
        app = make_app()
        app.cursor = 2
        app.slots[0].failed.set()
        app.slots[0].eof_reached = True
        with patch.object(player.glfw, "set_window_should_close") as close:
            app._update_playback()
        close.assert_called_once_with(app.window, True)

    def test_failed_standby_is_skipped(self):
        app = make_app()
        app.standby_loaded_cursor = 1
        app.slots[1].failed.set()
        app._schedule_resolve = lambda _cursor: Future()
        app._ensure_standby_preloaded()
        self.assertEqual(app.cursor, 1)
        self.assertIsNone(app.standby_loaded_cursor)

    def test_failed_standby_during_fade_restores_audio(self):
        app = make_app()
        app.transitioning = True
        app.standby_loaded_cursor = 1
        app.slots[0].player.volume = 35
        app.slots[1].failed.set()
        app._update_playback()
        self.assertFalse(app.transitioning)
        self.assertEqual(app.slots[0].player.volume, 100)
        self.assertTrue(app.slots[1].player.pause)
        self.assertTrue(app.force_next)

    def test_next_cursor_shuffles_only_once_per_loop(self):
        app = make_app()
        app.args.loop = app.args.shuffle = True
        with patch.object(player.random, "shuffle") as shuffle:
            self.assertEqual(app._next_cursor(2), 0)
            self.assertEqual(app._next_cursor(2), 0)
        shuffle.assert_called_once_with(app.items)

    def test_pending_track_times_out_without_blocking(self):
        app = make_app()
        pending = Future()
        app.pending_futures[1] = pending
        app._schedule_resolve = lambda cursor: app.pending_futures[cursor]
        app.force_next = True
        with patch.object(player.time, "monotonic", return_value=100.0):
            app._update_playback()
        with patch.object(player.time, "monotonic", return_value=116.0):
            app._update_playback()
        self.assertTrue(pending.cancelled())
        self.assertEqual(app.cursor, 1)
        self.assertTrue(app.force_next)

    def test_preload_times_out_while_current_track_is_still_playing(self):
        app = make_app()
        pending = Future()
        app.pending_futures[1] = pending
        app._schedule_resolve = lambda cursor: app.pending_futures[cursor]
        with patch.object(player.time, "monotonic", return_value=100.0):
            app._update_playback()
        with patch.object(player.time, "monotonic", return_value=146.0):
            app._update_playback()
        self.assertTrue(pending.cancelled())
        self.assertEqual(app.cursor, 1)
        self.assertFalse(app.slots[0].player.pause)
        self.assertFalse(app.transitioning)

    def test_all_failed_tracks_back_off_when_looping(self):
        app = make_app()
        app.args.loop = True
        with patch.object(player.time, "monotonic", return_value=100.0):
            for cursor in range(3):
                app._skip_failed_track(cursor)
            app._schedule_resolve = unittest.mock.Mock()
            app._ensure_standby_preloaded()
        self.assertEqual(app.retry_after, 105.0)
        app._schedule_resolve.assert_not_called()

    def test_real_mpv_load_failure_then_success(self):
        instance = player.mpv.MPV(vo="null", ao="null", keep_open="yes")
        context = SimpleNamespace(update_cb=None)
        try:
            with (
                tempfile.TemporaryDirectory() as directory,
                patch.object(player.mpv, "MPV", return_value=instance),
                patch.object(player.mpv, "MpvRenderContext", return_value=context),
                patch.object(player, "FBO"),
                patch.object(player.glfw, "post_empty_event"),
            ):
                real_slot = player.PlayerSlot(0, 1, 1, None)
                item = player.PlaylistItem(0, "test", "")
                bad = player.ResolvedTrack(item, str(Path(directory) / "missing.wav"), None, 1.0, 0, 0)
                real_slot.load(bad)
                self.assertTrue(real_slot.failed.wait(5))
                self.assertTrue(real_slot.eof_reached)

                audio = Path(directory) / "valid.wav"
                with wave.open(str(audio), "wb") as wav:
                    wav.setparams((1, 2, 8000, 8000, "NONE", "not compressed"))
                    wav.writeframes(b"\0\0" * 8000)
                good = player.ResolvedTrack(item, str(audio), None, 1.0, 0, 0)
                real_slot.load(good)
                self.assertTrue(real_slot.loaded.wait(5))
                self.assertFalse(real_slot.failed.is_set())
                self.assertFalse(real_slot.eof_reached)
        finally:
            instance.terminate()


class OfflineTests(unittest.TestCase):
    def test_offline_playlist_and_resolution_do_not_use_youtube(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory)
            for name in (
                "00002-second.webm", "00001-first.mp4", "00003-incomplete.f137.mp4",
                "clip.mp4.part", "movie.final.mp4",
            ):
                (path / name).touch()
            with patch.object(player.yt_dlp, "YoutubeDL", side_effect=AssertionError("network access")):
                items = player.fetch_local_playlist(directory)
                self.assertEqual([item.title for item in items], ["00001-first", "00002-second", "movie.final"])
                with patch.object(player.subprocess, "run", return_value=SimpleNamespace(stdout="12.5\n")):
                    track = player.resolve_track(items[0], 1080, False, -40, 15, 20, offline=True)
            self.assertEqual(track.video_url, str(path / "00001-first.mp4"))
            self.assertIsNone(track.audio_url)
            self.assertEqual(track.duration, 12.5)

    def test_offline_directory_must_contain_videos(self):
        with tempfile.TemporaryDirectory() as directory, self.assertRaisesRegex(ValueError, "No offline videos"):
            player.fetch_local_playlist(directory)

    def test_download_errors_are_reported(self):
        downloader = unittest.mock.MagicMock()
        downloader.__enter__.return_value.download.return_value = 1
        with (
            tempfile.TemporaryDirectory() as directory,
            patch.object(player.yt_dlp, "YoutubeDL", return_value=downloader),
            self.assertRaisesRegex(RuntimeError, "could not be downloaded"),
        ):
            player.download_playlist("https://example.com/playlist", directory, 1080)


if __name__ == "__main__":
    unittest.main()
