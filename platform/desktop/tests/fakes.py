from kyora.core.layout import Rect


class FakeSystem:
    """Sistema de ventanas simulado para probar WindowManager sin Windows."""

    def __init__(self, area=None):
        self.maximized = set()
        self.raised = []
        self.borders = []  # ventanas a las que se quitó el borde nativo
        self.area = area or Rect(0, 0, 1920, 1200)
        self.alive = set()
        self.shown = set()
        self.minimized = set()
        self.rects = {}
        self.fg = 0
        self.focused = []
        self.closed = []
        self.calls = []


    # ---- manipulación desde las pruebas ----
    def open(self, hwnd, rect=None):
        self.alive.add(hwnd)
        self.shown.add(hwnd)
        self.fg = hwnd
        if rect is not None:
            self.rects[hwnd] = rect

    def kill(self, hwnd):
        self.alive.discard(hwnd)
        self.shown.discard(hwnd)

    # ---- interfaz que usa WindowManager ----
    def work_area(self):
        return self.area

    def list_windows(self):
        return [h for h in sorted(self.alive, reverse=True) if h in self.shown]  # las minimizadas también

    def is_alive(self, hwnd):
        return hwnd in self.alive

    def is_maximized(self, hwnd):
        return hwnd in self.maximized

    def maximize(self, hwnd):
        self.minimized.discard(hwnd)
        self.maximized.add(hwnd)

    def minimize(self, hwnd):
        self.minimized.add(hwnd)

    def restore(self, hwnd):
        if hwnd in self.minimized:  # como en Windows: una minimizada vuelve a como estaba
            self.minimized.discard(hwnd)
        else:
            self.maximized.discard(hwnd)

    def raise_(self, hwnd):
        self.raised.append(hwnd)

    def borderless(self, hwnd):
        self.borders.append(hwnd)

    def is_manageable(self, hwnd):
        return hwnd in self.alive and hwnd in self.shown

    def is_minimized(self, hwnd):
        return hwnd in self.minimized

    def is_shown(self, hwnd):
        return hwnd in self.shown

    def foreground(self):
        return self.fg

    def show(self, hwnd):
        self.calls.append(("show", hwnd))
        self.shown.add(hwnd)

    def hide(self, hwnd):
        self.calls.append(("hide", hwnd))
        self.shown.discard(hwnd)

    def place(self, hwnd, rect, keep=False):
        self.calls.append(("place", hwnd))
        self.minimized.discard(hwnd)
        self.maximized.discard(hwnd)
        self.rects[hwnd] = rect
        return rect

    def focus(self, hwnd):
        self.fg = hwnd
        self.focused.append(hwnd)

    def close(self, hwnd):
        self.closed.append(hwnd)

    def describe(self, hwnd):
        return f"App{hwnd}", f"Ventana {hwnd}"

    def exe_path(self, hwnd):
        return f"C:/fake/App{hwnd}.exe"

    def capture(self, hwnd):
        return (2, 1, bytes([hwnd % 256]) * 8) if hwnd in self.shown else None

    def frame_rect(self, hwnd):
        return self.rects.get(hwnd) or Rect(0, 0, 100, 100)  # una ventana nueva ya tiene su sitio de origen
