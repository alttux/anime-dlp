from pathlib import Path


def run_gui(download_dir: Path) -> int:
    from anime_dlp.gui.gtk.app import run_gui as _run_gui

    return _run_gui(download_dir)


__all__ = ["run_gui"]
