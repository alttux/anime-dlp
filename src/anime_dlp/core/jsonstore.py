"""Общие примитивы JSON-хранилищ ядра (избранное, настройки, история,
озвучки): чтение файла с откатом на значение по умолчанию и сериализация
для атомарной записи. Вынесены сюда, чтобы новые типы пользовательских
данных добавлялись без копирования одних и тех же try/except вокруг
json.loads."""

import json
from pathlib import Path

from anime_dlp.core.cache import atomic_write

__all__ = ["atomic_write", "load_json_file", "dump_json", "save_json_file"]


def load_json_file(path: Path, fallback):
    """Читает JSON из файла; при отсутствии файла или битом содержимом
    возвращает fallback (копию, если это изменяемый тип)."""
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return fallback.copy() if hasattr(fallback, "copy") else fallback


def dump_json(data, indent: int | None = None) -> bytes:
    return json.dumps(data, ensure_ascii=False, indent=indent).encode("utf-8")


def save_json_file(path: Path, data, indent: int | None = None) -> None:
    """Атомарно (tmp + os.replace) записывает данные в JSON-файл."""
    atomic_write(path, dump_json(data, indent=indent))
