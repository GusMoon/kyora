"""Ayudantes para las ventanas Qt de Kyora: estilo de ventana y conversión entre píxeles de Qt y de Windows."""
import logging

from PySide6.QtCore import QRectF, Qt
from PySide6.QtGui import QGuiApplication

log = logging.getLogger("kyora.ui")
GWLP_HWNDPARENT = -8  # en una ventana de primer nivel, su dueña


def make_tool_window(widget, click_through=False):
    """Ventana sin marco, siempre encima, fuera de Alt+Tab y con transparencia real por píxel.

    Con `click_through` los clics la atraviesan (y nunca recibe el foco).
    """
    flags = Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint | Qt.NoDropShadowWindowHint
    if click_through:
        flags |= Qt.WindowTransparentForInput | Qt.WindowDoesNotAcceptFocus
    widget.setWindowFlags(flags)
    widget.setAttribute(Qt.WA_TranslucentBackground)
    widget.setAttribute(Qt.WA_ShowWithoutActivating)


def hwnd_of(widget):
    return int(widget.winId())


def _desktop_window(widget, front):
    """Pone la ventana del escritorio de Kyora detrás de todas (`front` False) o delante de todas (True). Detrás no
    toma el foco ni sube al pulsarla, y se la hace «hija» del escritorio de Windows para que Win+D no la tape."""
    if QGuiApplication.platformName() != "windows":  # las pruebas, sin pantalla: no se toca ninguna ventana real
        return
    try:
        import ctypes
        from ctypes import wintypes

        import win32con
        import win32gui

        hwnd = hwnd_of(widget)
        desktop = win32gui.FindWindow("Progman", None)
        if desktop:
            set_owner = ctypes.windll.user32.SetWindowLongPtrW
            set_owner.argtypes = (wintypes.HWND, ctypes.c_int, ctypes.c_void_p)
            set_owner.restype = ctypes.c_void_p
            set_owner(hwnd, GWLP_HWNDPARENT, desktop)
        style = win32gui.GetWindowLong(hwnd, win32con.GWL_EXSTYLE)
        style = style & ~win32con.WS_EX_NOACTIVATE if front else style | win32con.WS_EX_NOACTIVATE
        win32gui.SetWindowLong(hwnd, win32con.GWL_EXSTYLE, style)
        keep = win32con.SWP_NOMOVE | win32con.SWP_NOSIZE | win32con.SWP_NOACTIVATE
        if front:
            win32gui.SetWindowPos(hwnd, win32con.HWND_TOPMOST, 0, 0, 0, 0, keep)
        else:
            win32gui.SetWindowPos(hwnd, win32con.HWND_NOTOPMOST, 0, 0, 0, 0, keep)
            win32gui.SetWindowPos(hwnd, win32con.HWND_BOTTOM, 0, 0, 0, 0, keep)
    except Exception:  # si Windows no deja, la ventana se queda donde esté
        log.exception("No se pudo colocar el escritorio de Kyora")


def to_desktop(widget):
    _desktop_window(widget, False)


def to_front(widget):
    _desktop_window(widget, True)


def desktop_lost(widget):
    """True si el escritorio de Windows se rehízo (se reinició el Explorador): la ventana que colgaba de él se perdió o
    se quedó sin dueña y hay que ponerla otra vez."""
    if QGuiApplication.platformName() != "windows":
        return False
    try:
        import win32con
        import win32gui

        desktop = win32gui.FindWindow("Progman", None)
        hwnd = int(widget.internalWinId())
        return bool(desktop) and (not win32gui.IsWindow(hwnd) or win32gui.GetWindow(hwnd, win32con.GW_OWNER) != desktop)
    except Exception:  # noqa: BLE001 - mientras el Explorador arranca: se vuelve a mirar luego
        return False


def place_under(widget, other):
    """Pone `widget` justo debajo de `other` en el orden de las ventanas (sin moverla, cambiarla de tamaño ni activarla)."""
    try:
        import win32con
        import win32gui

        win32gui.SetWindowPos(hwnd_of(widget), hwnd_of(other), 0, 0, 0, 0,
                              win32con.SWP_NOMOVE | win32con.SWP_NOSIZE | win32con.SWP_NOACTIVATE)
    except Exception:  # noqa: BLE001, S110 - sin Windows (las pruebas) o con una ventana que ya no existe: se queda donde esté
        pass


class ScreenMap:
    """Convierte entre píxeles físicos de Windows (los del gestor de ventanas) y lógicos de Qt."""

    def __init__(self, screen):
        self.geometry = screen.geometry()  # lógico
        self.dpr = screen.devicePixelRatio()

    def to_physical(self, logical):
        return round(logical * self.dpr)

    def rect_to_logical(self, left, top, right, bottom):
        """Rectángulo físico de la pantalla -> rectángulo lógico relativo a la ventana que cubre la pantalla."""
        ox, oy = self.geometry.x() * self.dpr, self.geometry.y() * self.dpr
        d = self.dpr
        return QRectF((left - ox) / d, (top - oy) / d, (right - left) / d, (bottom - top) / d)


