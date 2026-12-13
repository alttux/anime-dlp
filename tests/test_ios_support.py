import importlib
import sys
import unittest
from pathlib import Path
from unittest import mock

import anime_dlp.config as config_mod
from anime_dlp.core import downloader, settings


class TestIOSSupport(unittest.TestCase):
    def test_config_dirs_on_ios(self):
        fake_home = Path("/var/mobile/Containers/Data/Application/TEST-UUID")
        with mock.patch.object(sys, "platform", "ios"), mock.patch.object(
            Path, "home", return_value=fake_home
        ):
            self.assertEqual(
                config_mod._user_data_dir(),
                fake_home / "Library" / "Application Support" / "anime-dlp",
            )
            self.assertEqual(
                config_mod._user_cache_dir(),
                fake_home / "Library" / "Caches" / "anime-dlp",
            )

    def test_settings_ignores_stale_container_download_dir_on_ios(self):
        live_docs = Path("/var/mobile/Containers/Data/Application/NEW-UUID/Documents")
        stale = {"download_dir": "/var/mobile/Containers/Data/Application/OLD-UUID/Documents"}
        with mock.patch.object(sys, "platform", "ios"), mock.patch.object(
            settings, "DOWNLOAD_DIR", live_docs
        ), mock.patch.object(settings, "_settings_data", None), mock.patch.object(
            settings, "load_json_file", return_value=stale
        ):
            loaded = settings.load_settings()
            self.assertEqual(loaded["download_dir"], str(live_docs))

    def test_hls_download_raises_clear_error_on_ios(self):
        with mock.patch.object(sys, "platform", "ios"):
            with self.assertRaises(RuntimeError) as ctx:
                downloader._download_via_hls(
                    "https://example.com/playlist.m3u8",
                    Path("/tmp/ep1.mp4"),
                    on_progress=None,
                    cancel_event=None,
                )
            self.assertIn("iOS/iPadOS", str(ctx.exception))


if __name__ == "__main__":
    unittest.main()
