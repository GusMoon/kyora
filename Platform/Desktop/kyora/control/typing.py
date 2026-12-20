"""Escribir en la PC desde el móvil: texto Unicode y teclas especiales con `SendInput`.

El texto va como caracteres Unicode (`KEYEVENTF_UNICODE`), así sale igual con cualquier distribución de teclado. Las
teclas especiales (Enter, flechas…) y las combinaciones con Ctrl/Alt/Shift van como teclas virtuales. La tecla Windows no
se manda nunca: Kyora la bloquea a propósito (ver kyora/core/winkey.py).

El gancho de teclado de Kyora deja pasar lo inyectado (`LLKHF_INJECTED`, ver kyora/system/keys.py).
"""
import ctypes

INPUT_KEYBOARD = 1
KEYEVENTF_EXTENDEDKEY = 0x0001
KEYEVENTF_KEYUP = 0x0002
KEYEVENTF_UNICODE = 0x0004
INPUT_MOUSE = 0
MOUSEEVENTF_WHEEL = 0x0800
WHEEL_NOTCH = 120  # lo que Windows cuenta por cada «clic» de la rueda
MAX_NOTCHES = 40  # lo que se mueve la rueda como mucho en un mensaje
MAX_TEXT = 200  # caracteres por mensaje: una pulsación son uno o dos, pegar algo largo no debe colgar la PC

MODIFIERS = {"ctrl": 0x11, "alt": 0x12, "shift": 0x10}
KEYS = {
    "enter": 0x0D, "backspace": 0x08, "tab": 0x09, "esc": 0x1B, "space": 0x20,
    "left": 0x25, "up": 0x26, "right": 0x27, "down": 0x28,
    "delete": 0x2E, "home": 0x24, "end": 0x23, "pageup": 0x21, "pagedown": 0x22,
    **{f"f{n}": 0x6F + n for n in range(1, 13)},  # F1 es 0x70
}
EXTENDED = {0x25, 0x26, 0x27, 0x28, 0x2E, 0x24, 0x23, 0x21, 0x22}


class TypingError(ValueError):
    pass


def text_events(text):
    """Los eventos (vk, scan, flags) que escriben `text`: cada unidad UTF-16 se pulsa y se suelta. Los saltos de línea
    son Enter y los tabuladores, Tab."""
    events = []
    for char in str(text)[:MAX_TEXT]:
        if char in "\r\n":
            if char == "\n":
                events += _tap(KEYS["enter"])
            continue
        if char == "\t":
            events += _tap(KEYS["tab"])
            continue
        data = char.encode("utf-16-le")
        for i in range(0, len(data), 2):
            unit = int.from_bytes(data[i:i + 2], "little")
            events += [(0, unit, KEYEVENTF_UNICODE), (0, unit, KEYEVENTF_UNICODE | KEYEVENTF_KEYUP)]
    return events


def key_events(name, mods=()):
    """Los eventos de una tecla con sus modificadores: se pulsan los modificadores, la tecla, y se sueltan al revés.

    `name` es una tecla de `KEYS` o, con modificadores, una letra o cifra (Ctrl+C, Ctrl+Z…).
    """
    name = str(name).lower()
    vk = KEYS.get(name)
    if vk is None and len(name) == 1 and name.isascii() and name.isalnum():
        vk = ord(name.upper())
    if vk is None:
        raise TypingError(f"Tecla desconocida: {name}")
    held = []
    for mod in mods or ():
        code = MODIFIERS.get(str(mod).lower())
        if code is None:
            raise TypingError(f"Modificador desconocido: {mod}")
        if code not in held:
            held.append(code)
    events = [(code, 0, 0) for code in held]
    events += _tap(vk)
    events += [(code, 0, KEYEVENTF_KEYUP) for code in reversed(held)]
    return events


def _tap(vk):
    extra = KEYEVENTF_EXTENDEDKEY if vk in EXTENDED else 0
    return [(vk, 0, extra), (vk, 0, extra | KEYEVENTF_KEYUP)]


class Typer:
    """Manda los eventos a Windows. `send` se puede cambiar en las pruebas (recibe la lista de (vk, scan, flags))."""

    def __init__(self, send=None, send_wheel=None):
        self._send = send or _send_input
        self._send_wheel = send_wheel or _send_wheel

    def text(self, text):
        events = text_events(text)
        if events:
            self._send(events)

    def key(self, name, mods=()):
        self._send(key_events(name, mods))

    def wheel(self, notches):
        """Gira la rueda del ratón (positivo, hacia arriba) sobre la ventana de delante: `notches` clics, con decimales."""
        amount = round(max(-MAX_NOTCHES, min(MAX_NOTCHES, float(notches))) * WHEEL_NOTCH)
        if amount:
            self._send_wheel(amount)


def _send_input(events):
    from kyora.system import keys  # solo en Windows de verdad

    batch = (keys.INPUT * len(events))()
    for slot, (vk, scan, flags) in zip(batch, events, strict=True):
        slot.type = INPUT_KEYBOARD
        slot.ki = keys._KEYBDINPUT(vk, scan, flags, 0, 0)
    sent = keys.user32.SendInput(len(events), batch, ctypes.sizeof(keys.INPUT))
    if sent != len(events):
        raise OSError("Windows no dejó escribir (¿la ventana de delante es de administrador?)")


def _cursor_over_front_window(user32):
    """La rueda la recibe la ventana que está bajo el cursor: si el cursor está fuera de la ventana de delante, se lleva a su
    centro (el móvil está manejando esa ventana)."""
    from ctypes import wintypes

    hwnd = user32.GetForegroundWindow()
    rect, point = wintypes.RECT(), wintypes.POINT()
    if not hwnd or not user32.GetWindowRect(hwnd, ctypes.byref(rect)) or not user32.GetCursorPos(ctypes.byref(point)):
        return
    if not (rect.left <= point.x < rect.right and rect.top <= point.y < rect.bottom):
        user32.SetCursorPos((rect.left + rect.right) // 2, (rect.top + rect.bottom) // 2)


def _send_wheel(amount):
    from kyora.system import keys  # solo en Windows de verdad

    _cursor_over_front_window(keys.user32)
    event = keys.INPUT()
    event.type = INPUT_MOUSE
    event.mi = keys._MOUSEINPUT(0, 0, amount & 0xFFFFFFFF, MOUSEEVENTF_WHEEL, 0, 0)
    if keys.user32.SendInput(1, ctypes.byref(event), ctypes.sizeof(keys.INPUT)) != 1:
        raise OSError("Windows no dejó mover la rueda")
