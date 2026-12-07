"""Unit tests for the libmpv-based GTK4 PlayerPage and mpv_backend."""

import ctypes
import tempfile
import unittest
from pathlib import Path
from unittest.mock import MagicMock, patch

import gi

gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
from gi.repository import Gdk, Gtk

from anime_dlp.core import watch_history
from anime_dlp.core.playback import EpisodeSource
from anime_dlp.gui.gtk import mpv_backend, player_page


class MpvBackendUnitTests(unittest.TestCase):
    def test_decode_property_values(self):
        flag_val = ctypes.c_int(1)
        self.assertIs(
            mpv_backend.MpvPlayer._decode_property_value(
                mpv_backend.MPV_FORMAT_FLAG, ctypes.addressof(flag_val)
            ),
            True,
        )

        int_val = ctypes.c_int64(42)
        self.assertEqual(
            mpv_backend.MpvPlayer._decode_property_value(
                mpv_backend.MPV_FORMAT_INT64, ctypes.addressof(int_val)
            ),
            42,
        )

        dbl_val = ctypes.c_double(123.5)
        self.assertAlmostEqual(
            mpv_backend.MpvPlayer._decode_property_value(
                mpv_backend.MPV_FORMAT_DOUBLE, ctypes.addressof(dbl_val)
            ),
            123.5,
        )

        raw = ctypes.c_char_p(b"videotoolbox")
        self.assertEqual(
            mpv_backend.MpvPlayer._decode_property_value(
                mpv_backend.MPV_FORMAT_STRING, ctypes.addressof(raw)
            ),
            "videotoolbox",
        )

        self.assertIsNone(
            mpv_backend.MpvPlayer._decode_property_value(mpv_backend.MPV_FORMAT_NONE, None)
        )

    @patch.object(mpv_backend, "load_libmpv", return_value=None)
    def test_unavailable_reason_when_libmpv_missing(self, _mock_load):
        reason = mpv_backend.unavailable_reason()
        self.assertIsNotNone(reason)
        self.assertIn("libmpv", reason)

    @patch.object(mpv_backend, "load_libmpv", return_value=MagicMock())
    def test_unavailable_reason_when_libmpv_present(self, _mock_load):
        self.assertIsNone(mpv_backend.unavailable_reason())


class _FakeMpvPlayer:
    """In-memory stub of MpvPlayer for deterministic GTK PlayerPage unit tests."""

    def __init__(self, options=None):
        self.options = options or {}
        self.props: dict[str, object] = {"duration": 1440.0, "time-pos": 0.0, "pause": True}
        self.commands: list[tuple[str, ...]] = []
        self.observed: list[tuple[str, int]] = []
        self.destroyed = False
        self.render_freed = False

    def request_log_messages(self, level="warn"):
        pass

    def observe_property(self, name, fmt, reply_userdata=0):
        self.observed.append((name, fmt))

    def set_wakeup_callback(self, cb):
        self._wakeup = cb

    def init_opengl_render(self, on_update, gdk_display=None):
        self._on_update = on_update

    def init_sw_render(self, on_update):
        self._on_update = on_update

    def set_property_flag(self, name, value):
        self.props[name] = bool(value)
        return 0

    def set_property_double(self, name, value):
        self.props[name] = float(value)
        return 0

    def set_property_string(self, name, value):
        self.props[name] = str(value)
        return 0

    def get_property_double(self, name):
        val = self.props.get(name)
        return float(val) if isinstance(val, (int, float)) else None

    def get_property_flag(self, name):
        val = self.props.get(name)
        return bool(val) if val is not None else None

    def command(self, *args, async_call=False):
        self.commands.append(tuple(args))
        return 0

    def error_string(self, code):
        return f"mpv-err-{code}"

    def free_render_context(self):
        self.render_freed = True

    def destroy(self):
        self.destroyed = True


class GtkPlayerPageTests(unittest.TestCase):
    def setUp(self):
        self.temp_dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp_dir.cleanup)

        self.watch_patcher = patch(
            "anime_dlp.core.watch_history._path",
            return_value=Path(self.temp_dir.name) / "watched.json",
        )
        self.watch_patcher.start()
        self.addCleanup(self.watch_patcher.stop)
        watch_history._data = None

        # Reset shared player preferences between tests.
        player_page._prefs["volume"] = 1.0
        player_page._prefs["muted"] = False
        player_page._prefs["quality"] = 720

    def _make_page(self, episode=1, series_count=3):
        window = MagicMock()
        window.is_fullscreen.return_value = False
        window.nav_view.connect.return_value = 101
        window.connect.return_value = 102

        item = {"shikimori_id": "sid42", "title": "Test Anime"}
        translation = {"id": "609", "name": "AniDUB", "series_range": (1, series_count)}

        with (
            patch.object(player_page, "MpvPlayer", _FakeMpvPlayer),
            patch.object(player_page.threading, "Thread") as mock_thread,
            patch.dict(player_page.os.environ, {"ANIME_DLP_PLAYER_GL": "0"}),
        ):
            mock_thread.return_value.start.return_value = None
            page = player_page.PlayerPage(
                window=window,
                item=item,
                translation=translation,
                series_count=series_count,
                episode=episode,
            )
        self.addCleanup(page.shutdown)
        return page, window

    def test_stale_token_is_discarded(self):
        page, _ = self._make_page(episode=1)
        old_token = page._token
        # Switch to episode 2 (increments token).
        with patch.object(player_page.threading, "Thread"):
            page._load(2)
        src_ep1 = EpisodeSource(1, "//cdn/ep1/", 720, (), supports_mp4=True)
        page._on_resolved(old_token, src_ep1)
        # Stale episode 1 response must not touch episode 2 state.
        self.assertEqual(page._episode, 2)
        self.assertIsNone(page._src)
        self.assertEqual(page._phase, "resolving")

    def test_load_hls_and_near_end_history_restarts_from_zero(self):
        watch_history.save_position("sid42", 1, 1430.0, 1440.0, 3)
        # Watch history marks >= 90% as watched; simulate a saved position near end directly.
        watch_history._data["sid42"]["positions"]["1"] = 1430.0

        page, _ = self._make_page(episode=1)
        src = EpisodeSource(1, "//cdn/ep1/", 720, ((90, 180),), supports_mp4=True)
        page._on_resolved(page._token, src)

        self.assertEqual(page._phase, "prerolling")
        self.assertEqual(page.mpv.props["start"], "1430.000")
        self.assertIn(("loadfile", src.hls_url(720), "replace"), page.mpv.commands)

        page.mpv.props["duration"] = 1440.0
        page._on_file_loaded()
        self.assertEqual(page._phase, "ready")
        # Within 15s of end -> seeks back to 0.0.
        self.assertIn(("seek", "0.000", "absolute", "exact"), page.mpv.commands)
        self.assertIs(page.mpv.props["pause"], False)

    def test_hls_error_retries_then_falls_back_to_direct_mp4_then_errors(self):
        page, _ = self._make_page(episode=1)
        src = EpisodeSource(1, "//cdn/ep1/", 720, (), supports_mp4=True)
        page._on_resolved(page._token, src)
        page._active_entry_id = 7

        scheduled: list = []

        def fake_schedule(token, url, start_at):
            scheduled.append((token, url, start_at))

        page._schedule_retry_load = fake_schedule

        # 1st error: silent HLS retry.
        page._on_end_file({"reason": mpv_backend.MPV_END_FILE_REASON_ERROR, "playlist_entry_id": 7, "end_error": -13})
        self.assertEqual(len(scheduled), 1)
        self.assertEqual(scheduled[0][1], src.hls_url(720))
        self.assertEqual(page._phase, "prerolling")

        # 2nd error: fallback to direct MP4.
        page._on_end_file({"reason": mpv_backend.MPV_END_FILE_REASON_ERROR, "playlist_entry_id": 7, "end_error": -13})
        self.assertEqual(len(scheduled), 2)
        self.assertEqual(scheduled[1][1], src.direct_url(720))
        self.assertEqual(page._phase, "prerolling")

        # Stale entry_id is ignored.
        page._on_end_file({"reason": mpv_backend.MPV_END_FILE_REASON_ERROR, "playlist_entry_id": 999, "end_error": -13})
        self.assertEqual(page._phase, "prerolling")

        # 3rd error on active entry: displays error box.
        page._on_end_file({"reason": mpv_backend.MPV_END_FILE_REASON_ERROR, "playlist_entry_id": 7, "end_error": -13})
        self.assertEqual(page._phase, "error")
        self.assertTrue(page.error_box.get_visible())

    def test_volume_cubic_scale_and_mute(self):
        page, _ = self._make_page(episode=1)
        page.volume_scale.set_value(0.5)
        self.assertAlmostEqual(page.mpv.props["volume"], (0.5**3) * 100.0, places=3)
        self.assertIs(page.mpv.props["mute"], False)

        page._toggle_mute()
        self.assertIs(page.mpv.props["mute"], True)
        page._toggle_mute()
        self.assertIs(page.mpv.props["mute"], False)

    def test_eos_auto_advances_and_ends_on_last_episode(self):
        page, window = self._make_page(episode=2, series_count=3)
        src = EpisodeSource(2, "//cdn/ep2/", 720, (), supports_mp4=True)
        page._on_resolved(page._token, src)
        page._on_file_loaded()

        # Episode 2 -> auto-advances to episode 3.
        with patch.object(player_page.threading, "Thread"):
            page._on_property_change("eof-reached", True)
        self.assertEqual(page._episode, 3)
        self.assertIn(2, watch_history.watched_episodes("sid42"))

        # Episode 3 (last) -> transitions to "ended".
        src3 = EpisodeSource(3, "//cdn/ep3/", 720, (), supports_mp4=True)
        page._on_resolved(page._token, src3)
        page._on_file_loaded()
        page._on_property_change("eof-reached", True)
        self.assertEqual(page._phase, "ended")
        self.assertFalse(page._want_playing)
        self.assertIn(3, watch_history.watched_episodes("sid42"))
        window.show_toast.assert_called_with("Это была последняя серия")

        # Pressing Play from "ended" restarts from 0.
        page._toggle_play()
        self.assertEqual(page._phase, "ready")
        self.assertTrue(page._want_playing)
        self.assertIn(("seek", "0.000", "absolute", "exact"), page.mpv.commands)
        self.assertIs(page.mpv.props["pause"], False)

    def test_skip_intro_and_buffering_and_keys(self):
        page, window = self._make_page(episode=1)
        src = EpisodeSource(1, "//cdn/ep1/", 720, ((90, 180),), supports_mp4=True)
        page._on_resolved(page._token, src)
        page._on_file_loaded()

        # Inside skip segment -> skip button visible and seeks to end.
        page.mpv.props["time-pos"] = 100.0
        page._on_tick()
        self.assertTrue(page.skip_button.get_visible())
        page._on_skip_clicked(page.skip_button)
        self.assertIn(("seek", "180.000", "absolute", "exact"), page.mpv.commands)

        # Buffering shows/hides loading overlay without changing _want_playing.
        page._on_property_change("paused-for-cache", True)
        self.assertTrue(page._buffering)
        self.assertTrue(page.loading_box.get_visible())
        page._on_property_change("paused-for-cache", False)
        self.assertFalse(page._buffering)
        self.assertFalse(page.loading_box.get_visible())
        self.assertTrue(page._want_playing)

        # Space key toggles pause.
        handled = page._on_key_pressed(None, Gdk.KEY_space, 0, Gdk.ModifierType(0))
        self.assertTrue(handled)
        self.assertFalse(page._want_playing)
        self.assertIs(page.mpv.props["pause"], True)

        # F key toggles fullscreen.
        page._on_key_pressed(None, Gdk.KEY_f, 0, Gdk.ModifierType(0))
        window.fullscreen.assert_called_once()

    def test_shutdown_destroys_mpv_and_saves_progress(self):
        page, _ = self._make_page(episode=1)
        src = EpisodeSource(1, "//cdn/ep1/", 720, (), supports_mp4=True)
        page._on_resolved(page._token, src)
        page._on_file_loaded()
        page.mpv.props["time-pos"] = 250.0
        page.shutdown()
        self.assertTrue(page.mpv.destroyed)
        self.assertAlmostEqual(watch_history.get_position("sid42", 1), 250.0, places=1)


if __name__ == "__main__":
    unittest.main()
