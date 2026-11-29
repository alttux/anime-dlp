"""Общие HTTP-сессии для скачивания видео и обложек.

requests.Session держит пул keep-alive соединений: без неё каждый запрос
(каждый диапазон байт, каждая обложка в сетке) заново проходит TCP + TLS
рукопожатие с CDN. Сессия официально не потокобезопасна, поэтому у каждого
потока своя (threading.local) — потоков у нас ограниченное число (пул
скачивания, предзагрузка, воркеры GUI), так что сессий тоже немного.
"""

import threading

import requests
from requests.adapters import HTTPAdapter
from urllib3.util.retry import Retry

from anime_dlp.config import HEADERS, NUM_THREADS

# (connect, read): без таймаута зависшее соединение с CDN блокирует поток
# скачивания навсегда — с ним запрос падает и уходит на повтор.
TIMEOUT = (10, 30)

# Прозрачные повторы на уровне адаптера для идемпотентных GET: 5xx и обрывы
# соединения — норма для CDN Kodik, без этого каждый такой сбой всплывал в
# верхний уровень (вплоть до выбора худшего протокола в плеере).
# raise_on_status=False: решение об ошибке остаётся за вызывающим кодом,
# собственные повторы загрузчика (downloader.py) сохраняются как запасной
# уровень.
_RETRIES = Retry(
    total=3,
    connect=3,
    read=2,
    status=3,
    backoff_factor=0.3,
    status_forcelist=(429, 500, 502, 503, 504),
    allowed_methods=frozenset({"GET", "HEAD"}),
    raise_on_status=False,
)

_local = threading.local()


def get_session() -> requests.Session:
    session = getattr(_local, "session", None)
    if session is None:
        session = requests.Session()
        session.headers.update(HEADERS)
        adapter = HTTPAdapter(
            pool_connections=4, pool_maxsize=NUM_THREADS, max_retries=_RETRIES
        )
        session.mount("https://", adapter)
        session.mount("http://", adapter)
        _local.session = session
    return session
