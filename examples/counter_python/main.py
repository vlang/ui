"""A ui app using only Python's standard library and the C ABI.

Build the library with `make c-api`, then run this file. Pass --validate to
exercise the Python callbacks and foreign handles without opening a window.
"""

import ctypes as C
from pathlib import Path
import sys

root = Path(__file__).resolve().parents[2]
name = {"darwin": "libui.dylib", "win32": "ui.dll"}.get(sys.platform, "libui.so")
ui = C.CDLL(str(root / "build" / "c" / name))

Build = C.CFUNCTYPE(C.c_void_p, C.c_void_p)
Event = C.CFUNCTYPE(None, C.c_void_p, C.c_char_p)


class Config(C.Structure):
    _fields_ = [
        ("title", C.c_char_p), ("width", C.c_int), ("height", C.c_int),
        ("build", Build), ("event", Event), ("user_data", C.c_void_p),
        ("key", Event), ("scroll", Event),
    ]


ui.ui_create.argtypes = [C.c_int, C.c_char_p] + [C.c_double] * 4
ui.ui_create.restype = C.c_void_p
ui.ui_add.argtypes = [C.c_void_p, C.c_void_p]
ui.ui_add.restype = None
ui.ui_set_text.argtypes = [C.c_void_p, C.c_char_p]
ui.ui_set_text.restype = None
ui.ui_set_flags.argtypes = [C.c_void_p, C.c_uint32]
ui.ui_set_flags.restype = None
ui.ui_run.argtypes = [C.POINTER(Config)]
ui.ui_run.restype = C.c_int
ui.ui_validate.argtypes = [C.POINTER(Config)]
ui.ui_validate.restype = C.c_int
ui.ui_last_error.argtypes = []
ui.ui_last_error.restype = C.c_char_p

count = 0


@Build
def build(_user_data):
    screen = ui.ui_create(0, None, 0, 0, 0, 0)
    label = ui.ui_create(2, b"count", 20, 16, 240, 30)
    ui.ui_set_text(label, f"Count: {count}".encode("utf-8"))
    button = ui.ui_create(4, b"increment", 20, 56, 240, 40)
    ui.ui_set_text(button, b"Increment")
    ui.ui_set_flags(button, 1)  # UI_NATIVE
    ui.ui_add(screen, label)
    ui.ui_add(screen, button)
    return screen


@Event
def event(_user_data, event_id):
    global count
    if event_id == b"increment":
        count += 1


# Keep the callbacks and config alive for the entire ui_run call.
config = Config(title=b"Counter from Python", width=280, height=120,
                build=build, event=event)
entry = ui.ui_validate if "--validate" in sys.argv else ui.ui_run
if entry(C.byref(config)) != 0:
    raise RuntimeError(ui.ui_last_error().decode("utf-8"))
