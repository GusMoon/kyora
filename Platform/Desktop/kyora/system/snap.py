"""El acople de ventanas de Windows (arrastrar arriba maximiza, a los lados acopla, Win+flechas, los diseños de acople).
Kyora ya no lo apaga: las ventanas se manejan como en Windows.

Versiones anteriores lo apagaban solo para la sesión (sin escribir en el registro). Si Kyora se cerró mal, la sesión pudo
quedarse sin él; `repair()` lo vuelve a encender cuando tu configuración de Windows (el registro) lo tiene encendido.
"""
import ctypes
import logging
import winreg

log = logging.getLogger("kyora.system")

SPI_GETWINARRANGING, SPI_SETWINARRANGING = 0x0082, 0x0083
SPI_GETDOCKMOVING, SPI_SETDOCKMOVING = 0x0090, 0x0091
# (leer, poner, valor del registro en HKCU\Control Panel\Desktop)
SETTINGS = ((SPI_GETWINARRANGING, SPI_SETWINARRANGING, "WindowArrangementActive"),
            (SPI_GETDOCKMOVING, SPI_SETDOCKMOVING, "DockMoving"))
DESKTOP_KEY = r"Control Panel\Desktop"


def _get(getter):
    value = ctypes.c_int(0)
    ok = ctypes.windll.user32.SystemParametersInfoW(getter, 0, ctypes.byref(value), 0)
    return bool(value.value) if ok else None


def _set(setter, on):
    return bool(ctypes.windll.user32.SystemParametersInfoW(setter, 0, ctypes.c_void_p(1 if on else 0), 0))


def _wanted(name):
    """Lo que dice tu configuración de Windows (True si no se puede leer: es lo de fábrica)."""
    try:
        with winreg.OpenKey(winreg.HKEY_CURRENT_USER, DESKTOP_KEY) as key:
            value, _ = winreg.QueryValueEx(key, name)
        return str(value).strip() != "0"
    except OSError:
        return True


def repair(get=_get, put=_set, wanted=_wanted):
    """Enciende para la sesión lo que tu configuración de Windows tiene encendido y la sesión no. Devuelve cuántos
    ajustes se encendieron."""
    fixed = 0
    for getter, setter, name in SETTINGS:
        if get(getter) is False and wanted(name):
            if put(setter, True):
                fixed += 1
            else:
                log.warning("No se pudo encender el acople de ventanas de Windows (%#x)", setter)
    if fixed:
        log.info("Acople de ventanas de Windows encendido de nuevo")
    return fixed
