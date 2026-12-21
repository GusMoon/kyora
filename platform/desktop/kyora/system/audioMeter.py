"""El medidor de audio del escritorio (ver docs/diseno.md, «El reactor»): cuánto suena ahora mismo por el altavoz por
defecto (lo que sea: música de Kyora, un video, una llamada) y cuánto entra por el micrófono.

Lo da Core Audio con `IAudioMeterInformation.GetPeakValue` (0 a 1, el pico del último instante), por ctypes como
`audio.py`. Va en un hilo propio con COM iniciado y muestrea unas 25 veces por segundo **solo mientras alguien ve el
escritorio** (`active()`); si no, duerme. Es un medidor de pico, no un espectro: la animación del reactor reparte ese
valor entre sus barras.
"""
import ctypes
import logging
import threading
import time
from ctypes import wintypes

from kyora.system.audio import (
    CLSCTX_ALL,
    CLSID_ENUMERATOR,
    E_MULTIMEDIA,
    E_RENDER,
    GUID,
    IID_ENUMERATOR,
    _call,
    _release,
    ole32,
)

log = logging.getLogger("kyora.audio")

E_CAPTURE = 1
IID_METER = GUID.of("C02216F6-8C67-4B5B-9D00-D008E73E0064")  # IAudioMeterInformation
SAMPLE_S = 0.04  # unas 25 lecturas por segundo
IDLE_S = 0.5  # cuando nadie ve el escritorio
REOPEN_S = 5.0  # cada cuánto se vuelve a pedir el dispositivo por defecto (cambió de altavoz, se enchufó un micrófono…)
COINIT_MULTITHREADED = 0


class Meter:
    """El medidor de un dispositivo por defecto (`flow`: E_RENDER el altavoz, E_CAPTURE el micrófono)."""

    def __init__(self, flow):
        self.flow = flow
        self._objects = []
        self._meter = None

    def open(self):
        self.close()
        enumerator = ctypes.c_void_p()
        hr = ole32.CoCreateInstance(ctypes.byref(CLSID_ENUMERATOR), None, CLSCTX_ALL,
                                    ctypes.byref(IID_ENUMERATOR), ctypes.byref(enumerator))
        if hr < 0:
            raise OSError(f"No hay Core Audio ({hr & 0xFFFFFFFF:#010x})")
        self._objects.append(enumerator)
        device = ctypes.c_void_p()
        _call(enumerator, 4, self.flow, E_MULTIMEDIA, ctypes.byref(device),
              argtypes=(ctypes.c_int, ctypes.c_int, ctypes.POINTER(ctypes.c_void_p)))
        self._objects.append(device)
        meter = ctypes.c_void_p()
        _call(device, 3, ctypes.byref(IID_METER), CLSCTX_ALL, None, ctypes.byref(meter),
              argtypes=(ctypes.POINTER(GUID), wintypes.DWORD, ctypes.c_void_p, ctypes.POINTER(ctypes.c_void_p)))
        self._objects.append(meter)
        self._meter = meter

    def peak(self):
        """El pico de ahora (0 a 1); OSError si no hay dispositivo (o se quitó)."""
        if self._meter is None:
            raise OSError("El medidor no está abierto")
        value = ctypes.c_float()
        _call(self._meter, 3, ctypes.byref(value), argtypes=(ctypes.POINTER(ctypes.c_float),))
        return min(max(value.value, 0.0), 1.0)

    def close(self):
        objects, self._objects, self._meter = self._objects, [], None
        for obj in reversed(objects):
            try:
                _release(obj)
            except OSError:
                pass


class AudioMeter:
    """`levels()` da (salida, entrada) con el pico de cada una (0 a 1). `start()` lo pone en marcha; `stop()` lo para."""

    def __init__(self, active=lambda: True, make=Meter, clock=time.monotonic):
        """`active()`: ¿hay que medir? (el escritorio se ve); `make(flow)`: crea el medidor de un dispositivo (las
        pruebas ponen uno falso); `clock()`: los segundos."""
        self._active, self._make, self._clock = active, make, clock
        self.out = 0.0
        self.mic = 0.0
        self._meters = {E_RENDER: None, E_CAPTURE: None}
        self._opened = {E_RENDER: float("-inf"), E_CAPTURE: float("-inf")}
        self._stop = threading.Event()
        self._thread = None

    def levels(self):
        return self.out, self.mic

    def start(self):
        if self._thread is None:
            self._stop.clear()
            self._thread = threading.Thread(target=self._run, daemon=True, name="kyora-audio-meter")
            self._thread.start()

    def stop(self):
        self._stop.set()
        thread, self._thread = self._thread, None
        if thread is not None and thread is not threading.current_thread():
            thread.join(timeout=1.0)

    def step(self):
        """Una lectura de los dos dispositivos. Devuelve cuánto esperar hasta la siguiente."""
        if not self._active():
            self.out = self.mic = 0.0
            self._close_all()
            return IDLE_S
        self.out = self._read(E_RENDER)
        self.mic = self._read(E_CAPTURE)
        return SAMPLE_S

    def _read(self, flow):
        now = self._clock()
        meter = self._meters[flow]
        if meter is not None and now - self._opened[flow] >= REOPEN_S:
            meter.close()  # el dispositivo por defecto pudo cambiar
            meter = self._meters[flow] = None
        if meter is None:
            if now - self._opened[flow] < REOPEN_S:
                return 0.0  # no se insiste en un dispositivo que no está (sin micrófono)
            self._opened[flow] = now
            try:
                meter = self._make(flow)
                meter.open()
            except OSError:
                return 0.0
            self._meters[flow] = meter
        try:
            return meter.peak()
        except OSError:
            meter.close()
            self._meters[flow] = None
            return 0.0

    def _close_all(self):
        for flow, meter in self._meters.items():
            if meter is not None:
                meter.close()
                self._meters[flow] = None
            self._opened[flow] = float("-inf")  # al volver se abren al momento

    def _run(self):
        ole32.CoInitializeEx(None, COINIT_MULTITHREADED)
        try:
            while not self._stop.is_set():
                try:
                    wait = self.step()
                except Exception:
                    log.exception("Medidor de audio")
                    wait = 1.0
                self._stop.wait(wait)
        finally:
            self._close_all()
            ole32.CoUninitialize()
