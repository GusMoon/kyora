"""Los cuadros del mapa (OpenStreetMap, como en el móvil) y las cuentas para ponerlos en la pantalla.

Cada cuadro se baja una vez y se guarda en la carpeta de datos de Kyora; pasado `FRESH_S` se vuelve a pedir y, sin red, vale el
que había. El servicio de mapas sabe qué zona se mira (no quién es ni quién la comparte): solo se le piden cuadros.
"""
import logging
import math
import queue
import threading
import time
import urllib.error
import urllib.request
from pathlib import Path

log = logging.getLogger("kyora.family")

URL = "https://tile.openstreetmap.org/{z}/{x}/{y}.png"
AGENT = "com.kyora.kyora_chat"  # el mismo que usa la app del móvil
SIDE = 256  # el lado de un cuadro, en píxeles
MIN_ZOOM, MAX_ZOOM = 2, 19
MAX_LAT = 85.0511  # hasta donde llega la proyección
FRESH_S = 30 * 86_400
TIMEOUT = 15
WORKERS = 2  # las normas de uso piden no pedir muchos a la vez


# ---------------------------------------------------------------- las cuentas

def project(lat, lng, zoom):
    """(x, y) en píxeles del mundo entero con ese acercamiento (proyección de Mercator)."""
    lat = max(-MAX_LAT, min(MAX_LAT, lat))
    size, angle = SIDE * 2 ** zoom, math.radians(lat)
    return (lng + 180.0) / 360.0 * size, (1.0 - math.asinh(math.tan(angle)) / math.pi) / 2.0 * size


def unproject(x, y, zoom):
    """(latitud, longitud) de un punto del mundo en píxeles."""
    size = SIDE * 2 ** zoom
    return math.degrees(math.atan(math.sinh(math.pi * (1.0 - 2.0 * y / size)))), x / size * 360.0 - 180.0


def meters_per_pixel(lat, zoom):
    return 156_543.03392 * math.cos(math.radians(lat)) / 2 ** zoom


def cover(lat, lng, zoom, width, height):
    """Los cuadros que llenan una ventana de `width` × `height` centrada ahí: [(x, y, izquierda, arriba)]. `x` da la vuelta al
    mundo; no hay cuadros más allá de los polos."""
    cx, cy = project(lat, lng, zoom)
    left, top, count = cx - width / 2, cy - height / 2, 2 ** zoom
    out = []
    for ty in range(max(math.floor(top / SIDE), 0), min(math.floor((top + height) / SIDE), count - 1) + 1):
        for tx in range(math.floor(left / SIDE), math.floor((left + width) / SIDE) + 1):
            out.append((tx % count, ty, tx * SIDE - left, ty * SIDE - top))
    return out


def fit(points, width, height, margin=90, most=16):
    """(latitud, longitud, acercamiento) para que se vean todos los `points` [(lat, lng)]."""
    if not points:
        return 23.6, -102.5, 4  # sin nadie todavía: el país
    for zoom in range(most, MIN_ZOOM - 1, -1):
        xs, ys = zip(*(project(lat, lng, zoom) for lat, lng in points))
        if max(xs) - min(xs) <= max(width - 2 * margin, 40) and max(ys) - min(ys) <= max(height - 2 * margin, 40):
            break
    lat, lng = unproject((min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2, zoom)
    return lat, lng, zoom


# ---------------------------------------------------------------- los cuadros

def _fetch(url):
    request = urllib.request.Request(url, headers={"User-Agent": AGENT})
    with urllib.request.urlopen(request, timeout=TIMEOUT) as response:
        return response.read()


class TileStore:
    def __init__(self, folder, ready, fetch=_fetch, clock=time.time):
        """`ready(z, x, y, bytes)`: llega un cuadro (desde un hilo); `fetch(url)`: lo baja (las pruebas lo cambian)."""
        self._folder, self._ready, self._fetch, self._clock = Path(folder), ready, fetch, clock
        self._queue = queue.LifoQueue()  # lo último que se pidió es lo que se está mirando
        self._asked, self._lock, self._started = set(), threading.Lock(), False

    def path(self, z, x, y):
        return self._folder / str(z) / str(x) / f"{y}.png"

    def ask(self, z, x, y):
        """Pide un cuadro: llega por `ready` (al momento si estaba en el disco)."""
        with self._lock:
            if (z, x, y) in self._asked:
                return
            self._asked.add((z, x, y))
            if not self._started:
                self._started = True
                for _ in range(WORKERS):
                    threading.Thread(target=self._work, daemon=True, name="kyora-tiles").start()
        self._queue.put((z, x, y))

    def _work(self):
        while True:
            self.load(*self._queue.get())

    def load(self, z, x, y):
        """Un cuadro, del disco o de la red."""
        path = self.path(z, x, y)
        data, fresh = None, False
        try:
            fresh = self._clock() - path.stat().st_mtime < FRESH_S
            data = path.read_bytes()
        except OSError:
            pass
        if data is None or not fresh:
            try:
                data = self._fetch(URL.format(z=z, x=x, y=y))
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(data)
            except (urllib.error.URLError, TimeoutError, OSError) as err:
                if data is None:
                    log.info("Mapa: %s", err)
        with self._lock:
            self._asked.discard((z, x, y))
        if data is not None:
            self._ready(z, x, y, data)
