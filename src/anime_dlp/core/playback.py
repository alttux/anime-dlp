"""Источник серий для онлайн-плеера (общий, без привязки к GUI-тулкиту).

Отвечает на вопросы «какой URL играть для серии N в качестве Q» и «какая
серия следующая/предыдущая» для выбранной озвучки. Всё, что касается сети,
— блокирующие вызовы: GUI зовёт их из фонового потока.

Kodik не отдаёт master-плейлист со всеми качествами: на каждое качество
свой прямой `<q>.mp4` (поддерживающий HTTP Range-запросы) и сгенерированный
`<q>.mp4:hls:manifest.m3u8` рядом с ним. Онлайн-плеер предпочитает прямой
MP4: при HLS-стриминге серверы Kodik отдают TS-сегменты с расходящимися
счётчиками непрерывности (continuity counter mismatch) на стыках 6-секундных
фрагментов, из-за чего демультиплексор GStreamer сбрасывает данные и видео
регулярно прерывается и «сыплется». При недоступности MP4 используется HLS.
"""

import threading
import time
from concurrent.futures import Future, ThreadPoolExecutor
from dataclasses import dataclass

from anime_dlp.core.anime_service import get_download_link
from anime_dlp.core.http import TIMEOUT, get_session

QUALITIES = (360, 480, 720)
DEFAULT_QUALITY = 720

# Ссылки Kodik подписаны и со временем протухают; в пределах одного
# сеанса просмотра держим их недолго, а при ошибке воспроизведения
# сбрасываем (invalidate) и запрашиваем заново.
_LINK_TTL_SECONDS = 30 * 60


@dataclass(frozen=True)
class EpisodeSource:
    episode: int
    link: str  # //host/path/ — без схемы и качества, как отдаёт get_link
    max_quality: int
    skip_segments: tuple[tuple[int, int], ...]  # опенинг/эндинг, секунды
    supports_mp4: bool = True

    @property
    def qualities(self) -> list[int]:
        available = [q for q in QUALITIES if q <= self.max_quality]
        return available or [self.max_quality]

    def pick_quality(self, preferred: int) -> int:
        """Ближайшее доступное качество не выше желаемого (иначе минимальное)."""
        candidates = [q for q in self.qualities if q <= preferred]
        return max(candidates) if candidates else min(self.qualities)

    def direct_url(self, quality: int) -> str:
        return f"https:{self.link}{quality}.mp4"

    def hls_url(self, quality: int) -> str:
        return f"https:{self.link}{quality}.mp4:hls:manifest.m3u8"

    def stream_url(self, quality: int) -> str:
        """Рабочий URL для потокового воспроизведения.

        По умолчанию отдаёт прямой MP4 (с поддержкой HTTP Range), что избавляет
        от артефактов и регулярных прерываний, возникающих при воспроизведении
        HLS-потоков Kodik (в них MPEG-TS сегменты имеют сброшенные счётчики
        непрерывности). Если MP4 недоступен, откатывается на HLS-манифест.
        """
        if self.supports_mp4:
            return self.direct_url(quality)
        return self.hls_url(quality)

    def playlist_url(self, quality: int) -> str:
        """Совместимость с кодом, ожидающим имя playlist_url."""
        return self.stream_url(quality)


def episode_range(series_count: int | None, translation: dict) -> list[int]:
    """Серии, доступные в выбранной озвучке. Фильм — [0]."""
    if not series_count:
        return [0]
    first, last = translation.get("series_range") or (1, series_count)
    first = max(1, int(first))
    last = min(int(last), series_count)
    return list(range(first, last + 1)) or [0]


class PlaybackSource:
    """Ссылки на серии одной озвучки одного аниме, с кэшем и предзагрузкой.

    Ключ кэша — номер серии; каждый ответ get_download_link кладётся строго
    под тот номер, для которого его запрашивали, поэтому гонки «нажал
    «следующая» дважды» не могут подменить одну серию другой."""

    def __init__(self, shikimori_id: str, translation_id: str, episodes: list[int]):
        self.shikimori_id = shikimori_id
        self.translation_id = translation_id
        self.episodes = episodes
        self._lock = threading.Lock()
        self._cache: dict[int, tuple[float, EpisodeSource]] = {}
        self._pending: dict[int, Future] = {}
        self._executor = ThreadPoolExecutor(max_workers=2, thread_name_prefix="play-link")

    # --- навигация -------------------------------------------------------

    def previous_episode(self, episode: int) -> int | None:
        index = self.episodes.index(episode) if episode in self.episodes else -1
        return self.episodes[index - 1] if index > 0 else None

    def next_episode(self, episode: int) -> int | None:
        if episode not in self.episodes:
            return None
        index = self.episodes.index(episode)
        return self.episodes[index + 1] if index + 1 < len(self.episodes) else None

    # --- ссылки ----------------------------------------------------------

    def _probe_mp4(self, link: str, max_quality: int) -> bool:
        """Проверяет доступность прямого MP4 (Range-запрос первого байта).

        Одного сбоя недостаточно для отката на HLS: у Kodik HLS-стриминг
        нестабилен (см. docstring модуля), а 5xx/обрыв у CDN — событие
        регулярное, поэтому пробуем дважды с короткой паузой."""
        test_url = f"https:{link}{max_quality}.mp4"
        for attempt in range(2):
            try:
                resp = get_session().get(
                    test_url, headers={"Range": "bytes=0-0"}, stream=True, timeout=TIMEOUT
                )
                ok = resp.status_code < 400
                resp.close()
                if ok:
                    return True
            except Exception:
                pass
            if attempt == 0:
                time.sleep(0.3)
        return False

    def _fetch(self, episode: int) -> EpisodeSource:
        link, max_quality, skip = get_download_link(
            self.shikimori_id, episode, self.translation_id
        )
        max_q = int(max_quality)
        supports_mp4 = self._probe_mp4(link, max_q)

        source = EpisodeSource(
            episode=episode,
            link=link,
            max_quality=max_q,
            skip_segments=tuple((int(a), int(b)) for a, b in (skip or []) if b > a),
            supports_mp4=supports_mp4,
        )
        with self._lock:
            self._cache[episode] = (time.monotonic(), source)
            self._pending.pop(episode, None)
        return source

    def _cached(self, episode: int) -> EpisodeSource | None:
        entry = self._cache.get(episode)
        if entry and time.monotonic() - entry[0] < _LINK_TTL_SECONDS:
            return entry[1]
        return None

    def resolve(self, episode: int) -> EpisodeSource:
        """Блокирующий вызов: ссылка из кэша, из уже идущей предзагрузки
        или новым запросом."""
        with self._lock:
            cached = self._cached(episode)
            future = self._pending.get(episode)
        if cached is not None:
            return cached
        if future is not None:
            try:
                return future.result()
            except Exception:
                pass  # предзагрузка упала — попробуем ещё раз ниже
        return self._fetch(episode)

    def prefetch(self, episode: int | None) -> None:
        if episode is None:
            return
        with self._lock:
            if self._cached(episode) is not None or episode in self._pending:
                return
            future = self._executor.submit(self._fetch, episode)
            self._pending[episode] = future
        # Ошибку предзагрузки не теряем молча, но и не роняем поток:
        # resolve() повторит запрос сам.
        future.add_done_callback(lambda f: f.exception())

    def invalidate(self, episode: int) -> None:
        with self._lock:
            self._cache.pop(episode, None)

    def close(self) -> None:
        self._executor.shutdown(wait=False, cancel_futures=True)
