"""Ядро anime-dlp: поиск и каталог Kodik, скачивание, онлайн-плеер,
пользовательские данные (избранное, история, настройки, озвучки).

Это стабильная публичная поверхность для текущих клиентов (CLI, GTK- и
Qt-GUI) и будущих (новые ОС/фронтенды): пользуйтесь реэкспортами отсюда,
а не прямыми импортами из подмодулей. Реэкспорты ленивые (PEP 562), чтобы
`import anime_dlp.core` не тянул тяжёлые зависимости (anime_parsers_ru,
requests) до первого реального обращения.

Группы API:
  * поиск/каталог: search_anime, get_anime_info, get_popular_anime,
    get_genre_anime, get_anime_by_shikimori_id, get_download_link, GENRES;
    разбор записей — extract_anime_info, AnimeInfo;
  * скачивание: download_episode, download_episodes, DownloadEvents,
    EpisodeJob, BatchResult, DownloadCancelled;
  * онлайн-просмотр: PlaybackSource, EpisodeSource, episode_range,
    QUALITIES, DEFAULT_QUALITY;
  * пользовательские данные: модули favorites, watch_history, settings,
    translations, token_manager;
  * инфраструктура: модули cache, http.
"""

import importlib
from typing import TYPE_CHECKING

_API = {
    # anime_service
    "search_anime": "anime_service",
    "get_anime_info": "anime_service",
    "get_popular_anime": "anime_service",
    "get_genre_anime": "anime_service",
    "get_anime_by_shikimori_id": "anime_service",
    "get_shikimori_additional_info": "anime_service",
    "get_download_link": "anime_service",
    "reset_parser": "anime_service",
    "GENRES": "anime_service",
    # anime_info
    "extract_anime_info": "anime_info",
    "has_any_info": "anime_info",
    "build_detail_rows": "anime_info",
    "AnimeInfo": "anime_info",
    # downloader
    "download_episode": "downloader",
    "DownloadCancelled": "downloader",
    # episodes
    "download_episodes": "episodes",
    "DownloadEvents": "episodes",
    "EpisodeJob": "episodes",
    "BatchResult": "episodes",
    "plan_jobs": "episodes",
    "episode_filename": "episodes",
    "cancel_all": "episodes",
    # playback
    "PlaybackSource": "playback",
    "EpisodeSource": "playback",
    "episode_range": "playback",
    "QUALITIES": "playback",
    "DEFAULT_QUALITY": "playback",
}

_SUBMODULES = {
    "cache",
    "http",
    "favorites",
    "watch_history",
    "settings",
    "translations",
    "token_manager",
    "jsonstore",
}

__all__ = sorted([*_API, *_SUBMODULES])


def __getattr__(name: str):
    if name in _SUBMODULES:
        return importlib.import_module(f"anime_dlp.core.{name}")
    module = _API.get(name)
    if module is not None:
        value = getattr(importlib.import_module(f"anime_dlp.core.{module}"), name)
        globals()[name] = value  # кэшируем, чтобы не проходить __getattr__ повторно
        return value
    raise AttributeError(f"module {__name__!r} has no attribute {name!r}")


if TYPE_CHECKING:  # подсказки IDE/анализаторам без реального импорта
    from anime_dlp.core.anime_info import (
        AnimeInfo,
        build_detail_rows,
        extract_anime_info,
        has_any_info,
    )
    from anime_dlp.core.anime_service import (
        GENRES,
        get_anime_by_shikimori_id,
        get_anime_info,
        get_download_link,
        get_genre_anime,
        get_popular_anime,
        get_shikimori_additional_info,
        reset_parser,
        search_anime,
    )
    from anime_dlp.core.downloader import DownloadCancelled, download_episode
    from anime_dlp.core.episodes import (
        BatchResult,
        DownloadEvents,
        EpisodeJob,
        cancel_all,
        download_episodes,
        episode_filename,
        plan_jobs,
    )
    from anime_dlp.core.playback import (
        DEFAULT_QUALITY,
        QUALITIES,
        EpisodeSource,
        PlaybackSource,
        episode_range,
    )
