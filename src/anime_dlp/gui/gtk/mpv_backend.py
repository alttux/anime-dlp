"""Тонкая ctypes-обёртка над libmpv (Core API + OpenGL/SW Render API) для GTK4.

Не требует сторонних Python-пакетов: работает напрямую с системной библиотекой
libmpv (libmpv.so.2 на Linux, libmpv.2.dylib на macOS, libmpv-2.dll на Windows).
"""

from __future__ import annotations

import ctypes
import ctypes.util
import locale
import os
import sys
from collections.abc import Callable
from typing import Any

# ----------------------------------------------------------------- constants

MPV_ERROR_SUCCESS = 0

MPV_FORMAT_NONE = 0
MPV_FORMAT_STRING = 1
MPV_FORMAT_OSD_STRING = 2
MPV_FORMAT_FLAG = 3
MPV_FORMAT_INT64 = 4
MPV_FORMAT_DOUBLE = 5

MPV_EVENT_NONE = 0
MPV_EVENT_SHUTDOWN = 1
MPV_EVENT_LOG_MESSAGE = 2
MPV_EVENT_GET_PROPERTY_REPLY = 3
MPV_EVENT_SET_PROPERTY_REPLY = 4
MPV_EVENT_COMMAND_REPLY = 5
MPV_EVENT_START_FILE = 6
MPV_EVENT_END_FILE = 7
MPV_EVENT_FILE_LOADED = 8
MPV_EVENT_VIDEO_RECONFIG = 17
MPV_EVENT_AUDIO_RECONFIG = 18
MPV_EVENT_SEEK = 20
MPV_EVENT_PLAYBACK_RESTART = 21
MPV_EVENT_PROPERTY_CHANGE = 22
MPV_EVENT_QUEUE_OVERFLOW = 24

MPV_END_FILE_REASON_EOF = 0
MPV_END_FILE_REASON_STOP = 2
MPV_END_FILE_REASON_QUIT = 3
MPV_END_FILE_REASON_ERROR = 4
MPV_END_FILE_REASON_REDIRECT = 5

MPV_LOG_LEVEL_FATAL = 10
MPV_LOG_LEVEL_ERROR = 20
MPV_LOG_LEVEL_WARN = 30

MPV_RENDER_PARAM_INVALID = 0
MPV_RENDER_PARAM_API_TYPE = 1
MPV_RENDER_PARAM_OPENGL_INIT_PARAMS = 2
MPV_RENDER_PARAM_OPENGL_FBO = 3
MPV_RENDER_PARAM_FLIP_Y = 4
MPV_RENDER_PARAM_X11_DISPLAY = 8
MPV_RENDER_PARAM_WL_DISPLAY = 9
MPV_RENDER_PARAM_ADVANCED_CONTROL = 10
MPV_RENDER_PARAM_BLOCK_FOR_TARGET_TIME = 12
MPV_RENDER_PARAM_SW_SIZE = 17
MPV_RENDER_PARAM_SW_FORMAT = 18
MPV_RENDER_PARAM_SW_STRIDE = 19
MPV_RENDER_PARAM_SW_POINTER = 20

MPV_RENDER_API_TYPE_OPENGL = b"opengl"
MPV_RENDER_API_TYPE_SW = b"sw"

MPV_RENDER_UPDATE_FRAME = 1

GL_FRAMEBUFFER_BINDING = 0x8CA6

# ------------------------------------------------------------------- structs

_WAKEUP_CB_TYPE = ctypes.CFUNCTYPE(None, ctypes.c_void_p)
_RENDER_UPDATE_CB_TYPE = ctypes.CFUNCTYPE(None, ctypes.c_void_p)
_GET_PROC_ADDR_TYPE = ctypes.CFUNCTYPE(ctypes.c_void_p, ctypes.c_void_p, ctypes.c_char_p)
_GL_GET_INTEGERV_TYPE = ctypes.CFUNCTYPE(None, ctypes.c_uint, ctypes.POINTER(ctypes.c_int))


class MpvEvent(ctypes.Structure):
    _fields_ = [
        ("event_id", ctypes.c_int),
        ("error", ctypes.c_int),
        ("reply_userdata", ctypes.c_uint64),
        ("data", ctypes.c_void_p),
    ]


class MpvEventProperty(ctypes.Structure):
    _fields_ = [
        ("name", ctypes.c_char_p),
        ("format", ctypes.c_int),
        ("data", ctypes.c_void_p),
    ]


class MpvEventStartFile(ctypes.Structure):
    _fields_ = [
        ("playlist_entry_id", ctypes.c_int64),
    ]


class MpvEventEndFile(ctypes.Structure):
    _fields_ = [
        ("reason", ctypes.c_int),
        ("error", ctypes.c_int),
        ("playlist_entry_id", ctypes.c_int64),
        ("playlist_insert_id", ctypes.c_int64),
        ("playlist_insert_num_entries", ctypes.c_int),
    ]


class MpvEventLogMessage(ctypes.Structure):
    _fields_ = [
        ("prefix", ctypes.c_char_p),
        ("level", ctypes.c_char_p),
        ("text", ctypes.c_char_p),
        ("log_level", ctypes.c_int),
    ]


class MpvRenderParam(ctypes.Structure):
    _fields_ = [
        ("type", ctypes.c_int),
        ("data", ctypes.c_void_p),
    ]


class MpvOpenGLInitParams(ctypes.Structure):
    _fields_ = [
        ("get_proc_address", _GET_PROC_ADDR_TYPE),
        ("get_proc_address_ctx", ctypes.c_void_p),
    ]


class MpvOpenGLFBO(ctypes.Structure):
    _fields_ = [
        ("fbo", ctypes.c_int),
        ("w", ctypes.c_int),
        ("h", ctypes.c_int),
        ("internal_format", ctypes.c_int),
    ]


# ----------------------------------------------------------- library loading

_libmpv: ctypes.CDLL | None = None
_libmpv_load_error: str | None = None


def _candidate_library_names() -> list[str]:
    names: list[str] = []
    override = os.environ.get("ANIME_DLP_LIBMPV")
    if override:
        names.append(override)
    if sys.platform == "darwin":
        names.extend(
            [
                "/opt/homebrew/lib/libmpv.2.dylib",
                "/usr/local/lib/libmpv.2.dylib",
                "/opt/homebrew/lib/libmpv.dylib",
                "/usr/local/lib/libmpv.dylib",
                "libmpv.2.dylib",
                "libmpv.dylib",
            ]
        )
    elif sys.platform == "win32":
        names.extend(["libmpv-2.dll", "mpv-2.dll", "mpv-1.dll", "libmpv.dll"])
    else:
        names.extend(["libmpv.so.2", "libmpv.so.1", "libmpv.so"])
    found = ctypes.util.find_library("mpv")
    if found and found not in names:
        names.append(found)
    return names


def _configure_signatures(lib: ctypes.CDLL) -> None:
    lib.mpv_client_api_version.argtypes = []
    lib.mpv_client_api_version.restype = ctypes.c_ulong

    lib.mpv_error_string.argtypes = [ctypes.c_int]
    lib.mpv_error_string.restype = ctypes.c_char_p

    lib.mpv_free.argtypes = [ctypes.c_void_p]
    lib.mpv_free.restype = None

    lib.mpv_create.argtypes = []
    lib.mpv_create.restype = ctypes.c_void_p

    lib.mpv_initialize.argtypes = [ctypes.c_void_p]
    lib.mpv_initialize.restype = ctypes.c_int

    lib.mpv_terminate_destroy.argtypes = [ctypes.c_void_p]
    lib.mpv_terminate_destroy.restype = None

    lib.mpv_set_option_string.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_char_p]
    lib.mpv_set_option_string.restype = ctypes.c_int

    lib.mpv_set_property.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_int, ctypes.c_void_p]
    lib.mpv_set_property.restype = ctypes.c_int

    lib.mpv_set_property_string.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_char_p]
    lib.mpv_set_property_string.restype = ctypes.c_int

    lib.mpv_get_property.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_int, ctypes.c_void_p]
    lib.mpv_get_property.restype = ctypes.c_int

    lib.mpv_get_property_string.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
    lib.mpv_get_property_string.restype = ctypes.c_void_p

    lib.mpv_observe_property.argtypes = [ctypes.c_void_p, ctypes.c_uint64, ctypes.c_char_p, ctypes.c_int]
    lib.mpv_observe_property.restype = ctypes.c_int

    lib.mpv_command.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_char_p)]
    lib.mpv_command.restype = ctypes.c_int

    lib.mpv_command_async.argtypes = [ctypes.c_void_p, ctypes.c_uint64, ctypes.POINTER(ctypes.c_char_p)]
    lib.mpv_command_async.restype = ctypes.c_int

    lib.mpv_wait_event.argtypes = [ctypes.c_void_p, ctypes.c_double]
    lib.mpv_wait_event.restype = ctypes.POINTER(MpvEvent)

    lib.mpv_set_wakeup_callback.argtypes = [ctypes.c_void_p, _WAKEUP_CB_TYPE, ctypes.c_void_p]
    lib.mpv_set_wakeup_callback.restype = None

    lib.mpv_request_log_messages.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
    lib.mpv_request_log_messages.restype = ctypes.c_int

    lib.mpv_render_context_create.argtypes = [
        ctypes.POINTER(ctypes.c_void_p),
        ctypes.c_void_p,
        ctypes.POINTER(MpvRenderParam),
    ]
    lib.mpv_render_context_create.restype = ctypes.c_int

    lib.mpv_render_context_set_update_callback.argtypes = [
        ctypes.c_void_p,
        _RENDER_UPDATE_CB_TYPE,
        ctypes.c_void_p,
    ]
    lib.mpv_render_context_set_update_callback.restype = None

    lib.mpv_render_context_update.argtypes = [ctypes.c_void_p]
    lib.mpv_render_context_update.restype = ctypes.c_uint64

    lib.mpv_render_context_render.argtypes = [ctypes.c_void_p, ctypes.POINTER(MpvRenderParam)]
    lib.mpv_render_context_render.restype = ctypes.c_int

    lib.mpv_render_context_report_swap.argtypes = [ctypes.c_void_p]
    lib.mpv_render_context_report_swap.restype = None

    lib.mpv_render_context_free.argtypes = [ctypes.c_void_p]
    lib.mpv_render_context_free.restype = None


def load_libmpv() -> ctypes.CDLL | None:
    """Загружает libmpv один раз на процесс; возвращает None, если не найдена."""
    global _libmpv, _libmpv_load_error
    if _libmpv is not None:
        return _libmpv
    errors: list[str] = []
    for candidate in _candidate_library_names():
        try:
            lib = ctypes.CDLL(candidate)
            _configure_signatures(lib)
            _libmpv = lib
            _libmpv_load_error = None
            return lib
        except OSError as exc:
            errors.append(f"{candidate}: {exc}")
    _libmpv_load_error = "; ".join(errors[:2]) if errors else "libmpv not found"
    return None


def unavailable_reason() -> str | None:
    """None, если libmpv доступна; иначе понятный текст ошибки для пользователя."""
    if load_libmpv() is not None:
        return None
    if sys.platform == "darwin":
        hint = "Установите mpv: brew install mpv."
    elif sys.platform == "win32":
        hint = "Установите libmpv (libmpv-2.dll) и добавьте в PATH."
    else:
        hint = "Установите libmpv (например, пакет mpv / libmpv2)."
    return f"Для просмотра требуется библиотека libmpv. {hint}"


# ------------------------------------------------------- OpenGL proc address

class _GLProcResolver:
    """Кроссплатформенный поиск адресов OpenGL-функций для mpv_opengl_init_params."""

    def __init__(self) -> None:
        self._resolvers: list[Callable[[bytes], int]] = []
        self._libs: list[ctypes.CDLL] = []
        self._init_platform()

    def _init_platform(self) -> None:
        if sys.platform == "darwin":
            self._init_darwin()
        elif sys.platform == "win32":
            self._init_win32()
        else:
            self._init_linux()

    def _init_darwin(self) -> None:
        # На macOS символы OpenGL живут в OpenGL.framework; dlsym возвращает
        # точный указатель на функцию для текущего CGL-контекста Gtk.GLArea.
        rtld_default = ctypes.c_void_p(-2)
        libc = ctypes.CDLL("/usr/lib/libSystem.B.dylib")
        libc.dlsym.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
        libc.dlsym.restype = ctypes.c_void_p
        gl_lib = ctypes.CDLL("/System/Library/Frameworks/OpenGL.framework/OpenGL")
        self._libs.extend([libc, gl_lib])

        handle = ctypes.c_void_p(gl_lib._handle)

        def lookup(name: bytes) -> int:
            addr = libc.dlsym(handle, name)
            if not addr:
                addr = libc.dlsym(rtld_default, name)
            return int(addr or 0)

        self._resolvers.append(lookup)

    def _init_linux(self) -> None:
        # GTK4 на Linux использует EGL (Wayland и современный X11), а на
        # старом X11 — GLX. Поддерживаем оба, плюс dlsym по libGL/libGLESv2.
        for lib_name, fn_name in (
            ("libEGL.so.1", "eglGetProcAddress"),
            ("libGL.so.1", "glXGetProcAddressARB"),
            ("libGL.so.1", "glXGetProcAddress"),
        ):
            try:
                lib = ctypes.CDLL(lib_name)
                fn = getattr(lib, fn_name)
                fn.argtypes = [ctypes.c_char_p]
                fn.restype = ctypes.c_void_p
                self._libs.append(lib)
                self._resolvers.append(lambda name, _fn=fn: int(_fn(name) or 0))
            except (OSError, AttributeError):
                pass

        try:
            libc = ctypes.CDLL(None)
            libc.dlsym.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
            libc.dlsym.restype = ctypes.c_void_p
            self._libs.append(libc)
            for gl_name in ("libGL.so.1", "libGLESv2.so.2", "libOpenGL.so.0"):
                try:
                    gl_lib = ctypes.CDLL(gl_name)
                    self._libs.append(gl_lib)
                    handle = ctypes.c_void_p(gl_lib._handle)
                    self._resolvers.append(
                        lambda name, _dlsym=libc.dlsym, _h=handle: int(_dlsym(_h, name) or 0)
                    )
                except OSError:
                    pass
        except (OSError, AttributeError):
            pass

    def _init_win32(self) -> None:
        try:
            opengl32 = ctypes.WinDLL("opengl32")
            wgl = opengl32.wglGetProcAddress
            wgl.argtypes = [ctypes.c_char_p]
            wgl.restype = ctypes.c_void_p
            kernel32 = ctypes.WinDLL("kernel32")
            get_proc = kernel32.GetProcAddress
            get_proc.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
            get_proc.restype = ctypes.c_void_p
            handle = ctypes.c_void_p(opengl32._handle)
            self._libs.extend([opengl32, kernel32])

            def lookup(name: bytes) -> int:
                addr = int(wgl(name) or 0)
                # wglGetProcAddress возвращает 0, 1, 2, 3 или -1 для базовых GL 1.1 функций.
                if addr in (0, 1, 2, 3, (1 << (ctypes.sizeof(ctypes.c_void_p) * 8)) - 1):
                    addr = int(get_proc(handle, name) or 0)
                return addr

            self._resolvers.append(lookup)
        except (OSError, AttributeError):
            pass

    def get_proc_address(self, name: bytes) -> int:
        for resolver in self._resolvers:
            addr = resolver(name)
            if addr:
                return addr
        return 0


_gl_resolver: _GLProcResolver | None = None


def _get_gl_resolver() -> _GLProcResolver:
    global _gl_resolver
    if _gl_resolver is None:
        _gl_resolver = _GLProcResolver()
    return _gl_resolver


def _extract_native_display_param(gdk_display: Any) -> tuple[int, int] | None:
    """Извлекает нативный wl_display или X11 Display* на Linux для zero-copy VA-API."""
    if not sys.platform.startswith("linux") or gdk_display is None:
        return None
    type_name = type(gdk_display).__name__
    try:
        libgtk = ctypes.CDLL("libgtk-4.so.1")
    except OSError:
        return None

    # Получаем сырой GObject* указатель через встроенный C-хелпер PyGObject (hash(obj) не указатель!).
    # Используем ctypes.pythonapi только если доступен g_object_ref? Нет — надёжнее через
    # gdk_display_get_default() напрямую из libgtk-4.so.1, т.к. дисплей в приложении один.
    try:
        libgtk.gdk_display_get_default.argtypes = []
        libgtk.gdk_display_get_default.restype = ctypes.c_void_p
        raw_display = libgtk.gdk_display_get_default()
        if not raw_display:
            return None
        if "Wayland" in type_name:
            fn = libgtk.gdk_wayland_display_get_wl_display
            fn.argtypes = [ctypes.c_void_p]
            fn.restype = ctypes.c_void_p
            wl = fn(raw_display)
            if wl:
                return (MPV_RENDER_PARAM_WL_DISPLAY, int(wl))
        elif "X11" in type_name:
            fn = libgtk.gdk_x11_display_get_xdisplay
            fn.argtypes = [ctypes.c_void_p]
            fn.restype = ctypes.c_void_p
            x11 = fn(raw_display)
            if x11:
                return (MPV_RENDER_PARAM_X11_DISPLAY, int(x11))
    except AttributeError:
        pass
    return None


# --------------------------------------------------------------- MpvPlayer

class MpvError(RuntimeError):
    """Ошибка вызова libmpv API."""


class MpvPlayer:
    """Управляемый экземпляр libmpv с поддержкой OpenGL и SW-рендеринга."""

    def __init__(self, options: dict[str, str] | None = None) -> None:
        lib = load_libmpv()
        if lib is None:
            raise MpvError(unavailable_reason() or "libmpv недоступна")
        self._lib = lib
        self._destroyed = False
        self._handle: int | None = None
        self._render_ctx: int | None = None
        self._render_mode: str | None = None  # "opengl" | "sw"
        self._gl_get_integerv = None
        self._wakeup_cb = None
        self._render_update_cb = None
        self._get_proc_addr_cb = None

        # libmpv требует LC_NUMERIC=C до mpv_create(), иначе возвращает NULL.
        try:
            locale.setlocale(locale.LC_NUMERIC, "C")
        except locale.Error:
            pass

        handle = lib.mpv_create()
        if not handle:
            raise MpvError("Не удалось создать экземпляр libmpv (mpv_create вернул NULL)")
        self._handle = int(handle)

        # Базовые опции для встроенного плеера без собственного окна/OSD.
        base_options = {
            "vo": "libmpv",
            "config": "no",
            "terminal": "no",
            "osd-level": "0",
            "audio-display": "no",
            "ytdl": "no",
            "keepaspect": "yes",
            "background-color": "#000000",
            "keep-open": "yes",
            "keep-open-pause": "yes",
            "hwdec": "auto-safe",
            "cache": "yes",
            "cache-secs": "120",
            "demuxer-max-bytes": "48MiB",
            "demuxer-max-back-bytes": "16MiB",
            "demuxer-readahead-secs": "20",
            "hr-seek": "yes",
            "network-timeout": "20",
            "video-timing-offset": "0",
        }
        if options:
            base_options.update(options)

        for key, value in base_options.items():
            # Не падаем на неизвестной опции старой/новой версии libmpv.
            lib.mpv_set_option_string(self._handle, key.encode("utf-8"), str(value).encode("utf-8"))

        rc = lib.mpv_initialize(self._handle)
        if rc < 0:
            err = self.error_string(rc)
            lib.mpv_terminate_destroy(self._handle)
            self._handle = None
            raise MpvError(f"mpv_initialize не удался: {err}")

    def error_string(self, code: int) -> str:
        raw = self._lib.mpv_error_string(code)
        return raw.decode("utf-8", errors="replace") if raw else f"error {code}"

    # --- events & callbacks ---------------------------------------------

    def set_wakeup_callback(self, callback: Callable[[], None] | None) -> None:
        if not self._handle or self._destroyed:
            return
        if callback is None:
            self._lib.mpv_set_wakeup_callback(self._handle, _WAKEUP_CB_TYPE(0), None)
            self._wakeup_cb = None
            return

        def _c_cb(_userdata: int) -> None:
            if not self._destroyed:
                callback()

        self._wakeup_cb = _WAKEUP_CB_TYPE(_c_cb)
        self._lib.mpv_set_wakeup_callback(self._handle, self._wakeup_cb, None)

    def observe_property(self, name: str, fmt: int, reply_userdata: int = 0) -> None:
        if not self._handle or self._destroyed:
            return
        self._lib.mpv_observe_property(self._handle, reply_userdata, name.encode("utf-8"), fmt)

    def request_log_messages(self, level: str = "warn") -> None:
        if not self._handle or self._destroyed:
            return
        self._lib.mpv_request_log_messages(self._handle, level.encode("utf-8"))

    def poll_events(self) -> list[tuple[int, dict[str, Any]]]:
        """Неблокирующе вычитывает все накопившиеся события из очереди libmpv."""
        if not self._handle or self._destroyed:
            return []
        events: list[tuple[int, dict[str, Any]]] = []
        while True:
            ev_ptr = self._lib.mpv_wait_event(self._handle, 0.0)
            if not ev_ptr:
                break
            ev = ev_ptr.contents
            ev_id = ev.event_id
            if ev_id == MPV_EVENT_NONE:
                break
            payload: dict[str, Any] = {"error": ev.error, "reply_userdata": ev.reply_userdata}
            if ev_id == MPV_EVENT_PROPERTY_CHANGE and ev.data:
                prop = ctypes.cast(ev.data, ctypes.POINTER(MpvEventProperty)).contents
                name = prop.name.decode("utf-8", errors="replace") if prop.name else ""
                payload["name"] = name
                payload["value"] = self._decode_property_value(prop.format, prop.data)
            elif ev_id == MPV_EVENT_START_FILE and ev.data:
                sf = ctypes.cast(ev.data, ctypes.POINTER(MpvEventStartFile)).contents
                payload["playlist_entry_id"] = sf.playlist_entry_id
            elif ev_id == MPV_EVENT_END_FILE and ev.data:
                ef = ctypes.cast(ev.data, ctypes.POINTER(MpvEventEndFile)).contents
                payload["reason"] = ef.reason
                payload["end_error"] = ef.error
                payload["playlist_entry_id"] = ef.playlist_entry_id
            elif ev_id == MPV_EVENT_LOG_MESSAGE and ev.data:
                lm = ctypes.cast(ev.data, ctypes.POINTER(MpvEventLogMessage)).contents
                payload["prefix"] = lm.prefix.decode("utf-8", errors="replace") if lm.prefix else ""
                payload["level"] = lm.level.decode("utf-8", errors="replace") if lm.level else ""
                payload["text"] = lm.text.decode("utf-8", errors="replace").strip() if lm.text else ""
                payload["log_level"] = lm.log_level
            events.append((ev_id, payload))
        return events

    @staticmethod
    def _decode_property_value(fmt: int, data_ptr: int | None) -> Any:
        if not data_ptr or fmt == MPV_FORMAT_NONE:
            return None
        if fmt == MPV_FORMAT_FLAG:
            return bool(ctypes.cast(data_ptr, ctypes.POINTER(ctypes.c_int)).contents.value)
        if fmt == MPV_FORMAT_INT64:
            return int(ctypes.cast(data_ptr, ctypes.POINTER(ctypes.c_int64)).contents.value)
        if fmt == MPV_FORMAT_DOUBLE:
            return float(ctypes.cast(data_ptr, ctypes.POINTER(ctypes.c_double)).contents.value)
        if fmt in (MPV_FORMAT_STRING, MPV_FORMAT_OSD_STRING):
            c_str = ctypes.cast(data_ptr, ctypes.POINTER(ctypes.c_char_p)).contents.value
            return c_str.decode("utf-8", errors="replace") if c_str else ""
        return None

    # --- commands & properties ------------------------------------------

    def command(self, *args: str, async_call: bool = False) -> int:
        if not self._handle or self._destroyed:
            return -1
        encoded = [a.encode("utf-8") for a in args]
        c_args = (ctypes.c_char_p * (len(encoded) + 1))(*encoded, None)
        if async_call:
            return self._lib.mpv_command_async(self._handle, 0, c_args)
        return self._lib.mpv_command(self._handle, c_args)

    def set_property_flag(self, name: str, value: bool) -> int:
        if not self._handle or self._destroyed:
            return -1
        val = ctypes.c_int(1 if value else 0)
        return self._lib.mpv_set_property(
            self._handle, name.encode("utf-8"), MPV_FORMAT_FLAG, ctypes.byref(val)
        )

    def set_property_double(self, name: str, value: float) -> int:
        if not self._handle or self._destroyed:
            return -1
        val = ctypes.c_double(float(value))
        return self._lib.mpv_set_property(
            self._handle, name.encode("utf-8"), MPV_FORMAT_DOUBLE, ctypes.byref(val)
        )

    def set_property_string(self, name: str, value: str) -> int:
        if not self._handle or self._destroyed:
            return -1
        return self._lib.mpv_set_property_string(
            self._handle, name.encode("utf-8"), value.encode("utf-8")
        )

    def get_property_double(self, name: str) -> float | None:
        if not self._handle or self._destroyed:
            return None
        val = ctypes.c_double(0.0)
        rc = self._lib.mpv_get_property(
            self._handle, name.encode("utf-8"), MPV_FORMAT_DOUBLE, ctypes.byref(val)
        )
        return float(val.value) if rc >= 0 else None

    def get_property_int64(self, name: str) -> int | None:
        if not self._handle or self._destroyed:
            return None
        val = ctypes.c_int64(0)
        rc = self._lib.mpv_get_property(
            self._handle, name.encode("utf-8"), MPV_FORMAT_INT64, ctypes.byref(val)
        )
        return int(val.value) if rc >= 0 else None

    def get_property_flag(self, name: str) -> bool | None:
        if not self._handle or self._destroyed:
            return None
        val = ctypes.c_int(0)
        rc = self._lib.mpv_get_property(
            self._handle, name.encode("utf-8"), MPV_FORMAT_FLAG, ctypes.byref(val)
        )
        return bool(val.value) if rc >= 0 else None

    def get_property_string(self, name: str) -> str | None:
        if not self._handle or self._destroyed:
            return None
        ptr = self._lib.mpv_get_property_string(self._handle, name.encode("utf-8"))
        if not ptr:
            return None
        try:
            raw = ctypes.cast(ptr, ctypes.c_char_p).value
            return raw.decode("utf-8", errors="replace") if raw is not None else None
        finally:
            self._lib.mpv_free(ptr)

    # --- render API -----------------------------------------------------

    def init_opengl_render(
        self,
        on_update: Callable[[], None],
        gdk_display: Any = None,
    ) -> None:
        """Создаёт OpenGL render context. Должен вызываться при текущем GL-контексте."""
        if not self._handle or self._destroyed or self._render_ctx:
            return

        resolver = _get_gl_resolver()

        def _get_proc(_ctx: int, name: bytes) -> int:
            return resolver.get_proc_address(name)

        self._get_proc_addr_cb = _GET_PROC_ADDR_TYPE(_get_proc)
        gl_init = MpvOpenGLInitParams(
            get_proc_address=self._get_proc_addr_cb,
            get_proc_address_ctx=None,
        )

        api_type = ctypes.create_string_buffer(MPV_RENDER_API_TYPE_OPENGL)
        params_list: list[MpvRenderParam] = [
            MpvRenderParam(MPV_RENDER_PARAM_API_TYPE, ctypes.cast(api_type, ctypes.c_void_p)),
            MpvRenderParam(MPV_RENDER_PARAM_OPENGL_INIT_PARAMS, ctypes.addressof(gl_init)),
        ]
        native_disp = _extract_native_display_param(gdk_display)
        if native_disp is not None:
            param_type, disp_ptr = native_disp
            params_list.append(MpvRenderParam(param_type, ctypes.c_void_p(disp_ptr)))
        params_list.append(MpvRenderParam(MPV_RENDER_PARAM_INVALID, None))

        params_arr = (MpvRenderParam * len(params_list))(*params_list)
        ctx_out = ctypes.c_void_p(0)
        rc = self._lib.mpv_render_context_create(ctypes.byref(ctx_out), self._handle, params_arr)
        if rc < 0:
            raise MpvError(f"mpv_render_context_create (opengl) не удался: {self.error_string(rc)}")

        self._render_ctx = int(ctx_out.value)
        self._render_mode = "opengl"

        # Получаем glGetIntegerv через тот же resolver, чтобы читать текущий FBO Gtk.GLArea.
        gl_get_int_addr = resolver.get_proc_address(b"glGetIntegerv")
        if gl_get_int_addr:
            self._gl_get_integerv = _GL_GET_INTEGERV_TYPE(gl_get_int_addr)

        self._set_render_update_callback(on_update)

    def init_sw_render(self, on_update: Callable[[], None]) -> None:
        """Создаёт программный render context (запасной вариант без OpenGL)."""
        if not self._handle or self._destroyed or self._render_ctx:
            return
        api_type = ctypes.create_string_buffer(MPV_RENDER_API_TYPE_SW)
        params_arr = (MpvRenderParam * 2)(
            MpvRenderParam(MPV_RENDER_PARAM_API_TYPE, ctypes.cast(api_type, ctypes.c_void_p)),
            MpvRenderParam(MPV_RENDER_PARAM_INVALID, None),
        )
        ctx_out = ctypes.c_void_p(0)
        rc = self._lib.mpv_render_context_create(ctypes.byref(ctx_out), self._handle, params_arr)
        if rc < 0:
            raise MpvError(f"mpv_render_context_create (sw) не удался: {self.error_string(rc)}")
        self._render_ctx = int(ctx_out.value)
        self._render_mode = "sw"
        self._set_render_update_callback(on_update)

    def _set_render_update_callback(self, on_update: Callable[[], None] | None) -> None:
        if not self._render_ctx:
            return
        if on_update is None:
            self._lib.mpv_render_context_set_update_callback(
                self._render_ctx, _RENDER_UPDATE_CB_TYPE(0), None
            )
            self._render_update_cb = None
            return

        def _c_update(_userdata: int) -> None:
            if not self._destroyed:
                on_update()

        self._render_update_cb = _RENDER_UPDATE_CB_TYPE(_c_update)
        self._lib.mpv_render_context_set_update_callback(
            self._render_ctx, self._render_update_cb, None
        )

    def render_opengl(self, width: int, height: int, fbo: int | None = None) -> None:
        """Рисует текущий кадр в активный OpenGL FBO (должен вызываться в сигнале render)."""
        if not self._render_ctx or self._destroyed or width <= 0 or height <= 0:
            return
        if fbo is None:
            fbo = 0
            if self._gl_get_integerv is not None:
                bound = ctypes.c_int(0)
                self._gl_get_integerv(GL_FRAMEBUFFER_BINDING, ctypes.byref(bound))
                fbo = bound.value

        fbo_struct = MpvOpenGLFBO(fbo=fbo, w=int(width), h=int(height), internal_format=0)
        flip_y = ctypes.c_int(1)
        block_target = ctypes.c_int(0)
        params = (MpvRenderParam * 4)(
            MpvRenderParam(MPV_RENDER_PARAM_OPENGL_FBO, ctypes.addressof(fbo_struct)),
            MpvRenderParam(MPV_RENDER_PARAM_FLIP_Y, ctypes.addressof(flip_y)),
            MpvRenderParam(MPV_RENDER_PARAM_BLOCK_FOR_TARGET_TIME, ctypes.addressof(block_target)),
            MpvRenderParam(MPV_RENDER_PARAM_INVALID, None),
        )
        self._lib.mpv_render_context_render(self._render_ctx, params)

    def render_sw(self, width: int, height: int, buf: ctypes.Array, stride: int) -> None:
        """Рисует текущий кадр в буфер памяти формата bgr0 (для Gdk.MemoryFormat.B8G8R8X8)."""
        if not self._render_ctx or self._destroyed or width <= 0 or height <= 0:
            return
        size_arr = (ctypes.c_int * 2)(int(width), int(height))
        fmt_buf = ctypes.create_string_buffer(b"bgr0")
        c_stride = ctypes.c_size_t(stride)
        block_target = ctypes.c_int(0)
        params = (MpvRenderParam * 6)(
            MpvRenderParam(MPV_RENDER_PARAM_SW_SIZE, ctypes.addressof(size_arr)),
            MpvRenderParam(MPV_RENDER_PARAM_SW_FORMAT, ctypes.cast(fmt_buf, ctypes.c_void_p)),
            MpvRenderParam(MPV_RENDER_PARAM_SW_STRIDE, ctypes.addressof(c_stride)),
            MpvRenderParam(MPV_RENDER_PARAM_SW_POINTER, ctypes.addressof(buf)),
            MpvRenderParam(MPV_RENDER_PARAM_BLOCK_FOR_TARGET_TIME, ctypes.addressof(block_target)),
            MpvRenderParam(MPV_RENDER_PARAM_INVALID, None),
        )
        self._lib.mpv_render_context_render(self._render_ctx, params)

    def check_render_update(self) -> bool:
        """Возвращает True, если у mpv есть новый кадр для отрисовки."""
        if not self._render_ctx or self._destroyed:
            return False
        flags = self._lib.mpv_render_context_update(self._render_ctx)
        return bool(flags & MPV_RENDER_UPDATE_FRAME)

    def free_render_context(self) -> None:
        """Освобождает render context (для OpenGL вызывать с активным GL-контекстом!)."""
        ctx = self._render_ctx
        if not ctx:
            return
        self._render_ctx = None
        self._lib.mpv_render_context_set_update_callback(ctx, _RENDER_UPDATE_CB_TYPE(0), None)
        self._render_update_cb = None
        self._lib.mpv_render_context_free(ctx)

    def destroy(self) -> None:
        """Окончательно останавливает и освобождает экземпляр libmpv."""
        if self._destroyed:
            return
        self._destroyed = True
        if self._render_ctx:
            self.free_render_context()
        handle = self._handle
        if handle:
            self._handle = None
            self._lib.mpv_set_wakeup_callback(handle, _WAKEUP_CB_TYPE(0), None)
            self._wakeup_cb = None
            self._lib.mpv_terminate_destroy(handle)
