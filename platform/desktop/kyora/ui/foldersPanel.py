"""Las carpetas de la PC en el escritorio (abajo a la izquierda; ver docs/design/designSystem.md, «Carpetas»): Escritorio,
Documentos, Descargas, Imágenes, Música y Vídeos, las que hayas anclado y las unidades con lo que tienen ocupado. Un clic
abre la carpeta en el Explorador; con el ratón encima, el holograma del reactor la enseña.
"""
import os
import threading

import psutil
from PySide6.QtCore import QRectF, QTimer, Signal

from kyora.ui import glyphs
from kyora.ui.deskCore import Focus
from kyora.ui.hudPanel import HudPanel

SKIP = ("Carpeta personal",)
GLYPHS = {"Escritorio": glyphs.grid, "Documentos": glyphs.copy, "Descargas": glyphs.download, "Imágenes": glyphs.picture,
          "Música": glyphs.music, "Vídeos": glyphs.play}
KINDS = {"Imágenes": "images", "Música": "music", "Vídeos": "video", "Documentos": "docs"}
REFRESH_MS = 60_000
FULL = 90  # a partir de aquí, la unidad se pinta en rojo


def drives():
    """[{name, path, used, total}] de las unidades del equipo."""
    found = []
    for part in psutil.disk_partitions(all=False):
        try:
            usage = psutil.disk_usage(part.mountpoint)
        except OSError:  # un lector vacío
            continue
        found.append({"name": part.device.rstrip("\\"), "path": part.mountpoint, "used": usage.used, "total": usage.total})
    return found


def count_inside(path, most=10_000):
    """Cuántas cosas hay dentro de una carpeta (sin entrar en las de dentro), o None si no se puede leer."""
    try:
        with os.scandir(path) as entries:
            return sum(1 for _entry, _i in zip(entries, range(most)))
    except OSError:
        return None


class FoldersPanel(HudPanel):
    BOX = "folders"
    TITLE = "Carpetas"
    _read = Signal(object)

    def __init__(self, theme, parent, call, launch, run=None, disks=drives):
        """`call(acción)`: el núcleo; `launch(ruta)`: la abre en el Explorador; `run(job)`: un hilo (leer las unidades puede
        tardar); `disks()`: las unidades."""
        super().__init__(theme, parent)
        self._call, self._launch, self._disks = call, launch, disks
        self._run = run or (lambda job: threading.Thread(target=job, daemon=True, name="kyora-folders").start())
        self.places, self.drives = [], []
        self._read.connect(self._loaded)
        self._timer = QTimer(self)
        self._timer.setInterval(REFRESH_MS)
        self._timer.timeout.connect(self.load)
        self._timer.start()

    def load(self):
        def job():
            result = self._call("directory.places")
            data = (result.get("data") or {}) if result.get("ok") else {}
            places = [(name, path) for name, path in data.get("places") or [] if name not in SKIP]
            places += [(os.path.basename(path.rstrip("\\/")) or path, path) for path in data.get("pinned") or []]
            self._read.emit((places, self._disks()))

        self._run(job)

    def _loaded(self, found):
        if found != (self.places, self.drives):
            self.places, self.drives = found
            self.refresh()

    # ---------- lo que hace ----------

    def _target(self, key):
        kind, _, index = key.partition(":")
        if kind == "place":
            return self.places[int(index)]
        if kind == "drive":
            drive = self.drives[int(index)]
            return drive["name"], drive["path"]
        return None

    def use(self, key):
        target = self._target(key)
        if target:
            self._launch(target[1])

    def tip(self, key):
        target = self._target(key)
        return target[1] if target else ""

    def _set_hover(self, key):
        before = self.hover
        super()._set_hover(key)
        if key and key != before:
            name, path = self._target(key)
            if key.startswith("drive"):
                drive = self.drives[int(key[6:])]
                lines = (f"{(drive['total'] - drive['used']) / 1024 ** 3:.0f} GB libres", f"de {drive['total'] / 1024 ** 3:.0f} GB")
                self.look(Focus("server", f"Unidad {name}", lines))
            else:
                count = count_inside(path)
                self.look(Focus(KINDS.get(name, "folder"), name, () if count is None else (f"{count} elementos", "En esta PC")))

    # ---------- pintura ----------

    def draw(self, kit):
        k = kit.k
        room = kit.frame(QRectF(self.rect()), "Carpetas", "Esta PC")
        disks = self.drives[:3]
        low = len(disks) * 25 * k
        area = QRectF(room.x(), room.y(), room.width(), room.height() - low - 4 * k)
        gap = 5 * k
        lines = max(-(-len(self.places) // 2), 1)  # los botones se ajustan para que quepan todos, hasta un mínimo legible
        tall = max(min((area.height() + gap) / lines - gap, 34 * k), 23 * k)
        most = max(int((area.height() + gap + 1) // (tall + gap)), 1) * 2
        wide = (area.width() - gap) / 2
        if not self.places:
            kit.text(QRectF(area.x(), area.y(), area.width(), tall), "Buscando tus carpetas…", 12, "dim")
        for i, (name, _path) in enumerate(self.places[:most]):
            box = QRectF(area.x() + (i % 2) * (wide + gap), area.y() + (i // 2) * (tall + gap), wide, tall)
            state = self.hit(box, f"place:{i}")
            kit.p.setBrush(kit.color("gold", 60 if state else 10))
            kit.p.setPen(kit.color("gold", 255 if state else 110))
            kit.p.drawPolygon(kit.cut(box))
            side = 17 * k
            kit.glyph(GLYPHS.get(name, glyphs.folder), QRectF(box.x() + 9 * k, box.center().y() - side / 2, side, side),
                      "ink" if state else "gold")
            kit.text(QRectF(box.x() + 34 * k, box.y(), box.width() - 38 * k, tall), name, 12.5, "ink")
        for i, drive in enumerate(disks):
            box = QRectF(room.x(), room.bottom() - low + i * 25 * k, room.width(), 23 * k)
            if self.hit(box, f"drive:{i}"):
                kit.row(box, "hover")
            percent = 100 * drive["used"] / drive["total"] if drive["total"] else 0
            kit.text(QRectF(box.x() + 4 * k, box.y(), 28 * k, box.height()), drive["name"], 14, "blue_pale", bold=True)
            free = f"{(drive['total'] - drive['used']) / 1024 ** 3:.0f} GB libres"
            right = kit.width(free, 11) + 6 * k
            kit.text(QRectF(box.right() - right, box.y(), right - 2 * k, box.height()), free, 11,
                     "warn" if percent >= FULL else "accent_text")
            bar = QRectF(box.x() + 34 * k, box.center().y() - 4 * k, box.width() - 40 * k - right, 8 * k)
            kit.bar(bar, percent, percent >= FULL)
