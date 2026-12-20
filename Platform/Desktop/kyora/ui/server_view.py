"""El Server en el escritorio (ver Docs/DISEÑO.md, «Server»): tus archivos entre la PC y el móvil. Vive en el detalle del nivel
de almacenamiento de la torre (desk_scene.py): el nivel MED-02 es su pieza principal arriba a la izquierda, con las
categorías (Imágenes, Audio, Videos, Documentos) como textos en su esquina. Esta capa abarca dos zonas, que le pone la escena
con `set_embedded` (el resto de su rectángulo es transparente al ratón: es de la escena) y siempre va detrás de las ventanas,
como el resto del escritorio:

- **Debajo del panel grande**: los nombres de los archivos de la categoría elegida, del más nuevo al más antiguo.
- **A la derecha**: arriba, la conexión, lo que ocupa la nube (de 1 GB) y Limpiar, Carpeta, Pegar y Enviar; debajo, el
  contenido del archivo elegido (imagen, video, audio, PDF o texto) y lo que se puede hacer con él: abrirlo, enseñarlo en su
  carpeta, copiarlo, quitarlo de la nube (se queda en la PC) o borrarlo de las dos partes (estas dos piden una segunda
  pulsación).
- «Limpiar» quita de la nube lo que ya está guardado en esta PC (de la categoría elegida o de todo), para liberar
  espacio; también pide una segunda pulsación.

Para mandar: suelta archivos o carpetas sobre el nivel o la lista, o pulsa «Enviar» o «Pegar» (también capturas). Con el
escritorio al frente valen además las teclas: Ctrl+V, +, ↑/↓, Enter, Supr y Esc.

Los datos vienen del servicio (`kyora/chat/service.py`): `call("chat.…")` para pedir y `on_event(evento)` para lo que
llega solo.
"""
import logging
import tempfile
import threading
from datetime import datetime
from pathlib import Path

from PySide6.QtCore import (
    QMimeData,
    QPointF,
    QRectF,
    Qt,
    QTimer,
    QUrl,
    Signal,
)
from PySide6.QtGui import (
    QColor,
    QFontMetrics,
    QImage,
    QKeySequence,
    QPainter,
    QPen,
    QRegion,
)
from PySide6.QtWidgets import QApplication, QFileDialog, QLayout, QWidget

from kyora.chat.categories import CATEGORIES, category_of, clean_plan, items, summary
from kyora.search.folders import human_size
from kyora.ui import fonts, glass, glyphs, hud
from kyora.ui.explorer.preview import PreviewPane, kind_of
from kyora.ui.explorer.style import stylesheet
from kyora.ui.trace import LayerTrace

log = logging.getLogger("kyora.ui")

HEAD_H = 128  # la cabecera: estado, espacio, botones y dos líneas de aviso
PAD = 18  # el aire dentro del panel
LIST_HEAD = 30  # el rótulo de la lista
ROW_H = 32
BUTTON_H = 28
ACT_H = 2 * BUTTON_H + 6  # los botones bajo el contenido (en dos filas si no caben en una)
NOTE_MS = 9000  # lo que se queda un aviso
CATALOG = 100_000  # «todo» lo guardado
USAGE_WARN = 0.8
LOST = 2  # attachments.kept: ya no se puede conseguir
KEPT = 1
MONTHS = ("ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sep", "oct", "nov", "dic")
DEVICES = {"pc": "PC", "movil": "Móvil"}
STATES = {
    "unconfigured": ("Sin configurar", "rellena Server/supabase/.env", "warn"),
    "connecting": ("Conectando…", "", "dim"),
    "paused": ("Apagado", "enciéndelo en Configuración", "dim"),
    "online": ("En línea", "", "holo"),
    "offline": ("Sin conexión", "los archivos saldrán al volver", "warn"),
    "auth_error": ("No se pudo entrar", "correo o contraseña mal en Server/supabase/.env", "warn"),
}
NO_NETWORK = "Sin conexión con Supabase"  # el detalle de siempre sin red: no añade nada al «Sin conexión»
AUTH_HELP = "Corrige CHAT_EMAIL y CHAT_PASSWORD en Server/supabase/.env y vuelve a abrir el Server (Ctrl+Shift+C)."
OPEN_MS, SHUT_MS = 380, 200  # lo que tardan el marco y lo de dentro en trazarse y en recogerse
TOOLS = (("clean", "Limpiar"), ("folder", "Carpeta"), ("paste", "Pegar"), ("send", "+ Enviar"))
ACTIONS = (("open", "Abrir"), ("reveal", "Carpeta"), ("copy", "Copiar"), ("cloud", "Quitar de la nube"),
           ("delete", "Borrar"))
CONFIRM = {"cloud": "¿Quitar?", "delete": "¿Borrar?"}  # lo que dicen al esperar la segunda pulsación


# ---------------------------------------------------------------- utilidades puras

def parse_time(stamp):
    """La hora local de un instante ISO ("2026-10-30T10:00:00.120Z"), o None si no se entiende."""
    try:
        return datetime.fromisoformat(str(stamp)).astimezone()
    except (ValueError, TypeError):
        return None


def when_text(stamp, today=None):
    """«hoy 18:42», «ayer 09:10» o «30 nov 18:42» (con el año si no es el actual)."""
    moment = parse_time(stamp)
    if moment is None:
        return ""
    today = today or datetime.now().astimezone().date()
    gap = (today - moment.date()).days
    clock = moment.strftime("%H:%M")
    if gap == 0:
        return f"hoy {clock}"
    if gap == 1:
        return f"ayer {clock}"
    day = f"{moment.day} {MONTHS[moment.month - 1]}"
    return f"{day} {clock}" if moment.year == today.year else f"{day} {moment.year}"


def device_name(device):
    return DEVICES.get(device or "", device or "Otro")


def local_file(att):
    """La ruta del archivo en esta PC, si está; si no, None."""
    path = att.get("local_path")
    return path if path and att.get("kept") == KEPT and Path(path).is_file() else None


def place_text(message, att, local):
    """Dónde está un archivo: «EN ESPERA», «ERROR», «NUBE + PC», «SOLO NUBE», «SOLO PC» o «PERDIDO»."""
    if message.get("status") == "pending":
        return "ERROR" if message.get("error") else "EN ESPERA"
    cloud = bool(message.get("cloud", 1))
    if att.get("kept") == LOST and not local:
        return "PERDIDO"
    if cloud:
        return "NUBE + PC" if local else "SOLO NUBE"
    return "SOLO PC" if local else "PERDIDO"


def place_tag(message, att, local):
    """La etiqueta de la fila: dónde está el archivo y, si llegó de otro dispositivo, de dónde («NUBE + PC · DESDE MÓVIL»)."""
    place = place_text(message, att, local)
    device = message.get("device") or "pc"
    if device == "pc" or place in ("ERROR", "EN ESPERA"):
        return place
    return f"{place} · DESDE {device_name(device).upper()}"


def decimal_size(n):
    """Bytes en MB o GB como los cuenta Supabase (1 GB = 1000 MB): «312 MB», «1,2 GB», «1 GB»."""
    if n >= 1e9:
        text = f"{n / 1e9:.1f}".replace(".", ",").removesuffix(",0")
        return f"{text} GB"
    return f"{n / 1e6:.0f} MB" if n >= 1e6 else f"{n / 1e3:.0f} KB"


def usage_text(used, limit):
    """«312 MB / 1 GB», o vacío si aún no se sabe."""
    if used is None:
        return ""
    return f"{decimal_size(used)} / {decimal_size(limit)}"


def local_paths(source):
    """Los archivos y carpetas del disco que trae un portapapeles o un arrastre."""
    if source is None or not source.hasUrls():
        return []
    paths = [Path(url.toLocalFile()) for url in source.urls() if url.isLocalFile()]
    return [str(p) for p in paths if p.exists()]


def modal_open():
    """True si hay un diálogo modal abierto: lo emergente no debe cerrarse por perder el foco."""
    return QApplication.activeModalWidget() is not None


def zones(detail, files):
    """Dónde va cada parte del Server, en coordenadas de la propia capa. `detail`: el panel de la derecha (arriba, la
    conexión, el espacio y los botones; debajo, el contenido del archivo elegido y, abajo, lo que se puede hacer con él).
    `files`: el sitio de la lista, debajo del panel grande del nivel (su rótulo arriba y los nombres de los archivos)."""
    box = QRectF(detail)
    inner = box.adjusted(PAD, PAD, -PAD, -PAD)
    head = QRectF(inner.left(), inner.top(), inner.width(), HEAD_H)
    actions = QRectF(inner.left(), max(inner.bottom() - ACT_H, head.bottom() + 60), inner.width(), ACT_H)
    top = head.bottom() + 8
    preview = QRectF(inner.left(), top, inner.width(), max(actions.top() - 10 - top, 40))
    list_frame = QRectF(files)
    inside = list_frame.adjusted(PAD - 6, 10, -(PAD - 6), -10)
    title = QRectF(inside.left(), inside.top(), inside.width(), min(LIST_HEAD, max(inside.height(), 0)))
    rows = QRectF(inside.left(), title.bottom(), inside.width(), max(inside.bottom() - title.bottom(), 0))
    return {"head": head, "frame": box, "preview": preview, "actions": actions, "title": title, "files": rows,
            "list_frame": list_frame}


def paint_holo_button(p, rect, text, theme, state="idle"):
    """Un botón del Server: el mismo que el resto de la app (`hud.paint_button`, en ángulo). `state`: idle, hover,
    active, danger o disabled."""
    glass.paint_button(p, rect, text, theme, state)


def paint_frame(p, rect, theme, drawn=1.0):
    """Un marco sin cabecera (el de la lista, el del contenido): contorno fino recto y sin fondo, trazado según `drawn`
    (ver glass.py)."""
    glass.paint_glass_frame(p, rect, theme, drawn)


# ---------------------------------------------------------------- la lista de archivos

class FileList(QWidget):
    """Los archivos de la categoría elegida: sus nombres en lista, una fila por archivo, pintada a mano."""

    chosen = Signal(str)  # el id del adjunto elegido
    activated = Signal(str)  # doble clic: abrirlo

    def __init__(self, theme, parent=None):
        super().__init__(parent)
        self.theme = theme
        self.rows = []  # [(mensaje, adjunto)]
        self.selected = ""
        self.scroll = 0.0
        self._hover = -1
        self.setMouseTracking(True)

    def set_rows(self, rows, selected=""):
        self.rows = list(rows)
        self.selected = selected
        self._clamp()
        self.follow()
        self.update()

    def index(self):
        return next((i for i, (_m, a) in enumerate(self.rows) if a["id"] == self.selected), -1)

    def move_by(self, step):
        if not self.rows:
            return
        i = min(max(self.index() + step, 0), len(self.rows) - 1) if self.index() >= 0 else 0
        self.selected = self.rows[i][1]["id"]
        self.follow()
        self.update()
        self.chosen.emit(self.selected)

    def follow(self):
        i = self.index()
        if i < 0:
            return
        top, bottom = i * ROW_H, (i + 1) * ROW_H
        if top < self.scroll:
            self.scroll = top
        elif bottom > self.scroll + self.height():
            self.scroll = bottom - self.height()
        self._clamp()

    def _clamp(self):
        self.scroll = min(max(self.scroll, 0.0), max(len(self.rows) * ROW_H - self.height(), 0))

    def _row_at(self, pos):
        i = int((pos.y() + self.scroll) // ROW_H)
        return i if 0 <= i < len(self.rows) else -1

    def wheelEvent(self, event):
        self.scroll -= event.angleDelta().y() / 120 * ROW_H * 2
        self._clamp()
        self.update()

    def mouseMoveEvent(self, event):
        i = self._row_at(event.position())
        if i != self._hover:
            self._hover = i
            self.setCursor(Qt.PointingHandCursor if i >= 0 else Qt.ArrowCursor)
            self.update()

    def leaveEvent(self, _):
        self._hover = -1
        self.update()

    def mousePressEvent(self, event):
        event.accept()  # un clic en la lista no es un clic en el escritorio

    def mouseReleaseEvent(self, event):
        i = self._row_at(event.position())
        if event.button() == Qt.LeftButton and i >= 0:
            self.selected = self.rows[i][1]["id"]
            self.update()
            self.chosen.emit(self.selected)

    def mouseDoubleClickEvent(self, event):
        i = self._row_at(event.position())
        if i >= 0:
            self.activated.emit(self.rows[i][1]["id"])

    def resizeEvent(self, event):
        self._clamp()
        super().resizeEvent(event)

    def paintEvent(self, _):
        t = self.theme
        p = QPainter(self)
        p.setRenderHint(QPainter.Antialiasing)
        p.setRenderHint(QPainter.TextAntialiasing)
        if not self.rows:
            p.setFont(fonts.label(t))
            p.setPen(hud.tint(t.ink, 190))
            p.drawText(QRectF(self.rect()), Qt.AlignCenter,
                       "NADA AQUÍ TODAVÍA · SUELTA ARCHIVOS SOBRE EL NIVEL PARA ENVIARLOS")
            return
        first = int(self.scroll // ROW_H)
        for i in range(first, min(len(self.rows), first + self.height() // ROW_H + 2)):
            message, att = self.rows[i]
            rect = QRectF(0, i * ROW_H - self.scroll, self.width(), ROW_H)
            self._paint_row(p, rect, message, att, att["id"] == self.selected, i == self._hover)

    def _paint_row(self, p, rect, message, att, selected, hover):
        t = self.theme
        hud.paint_row(p, rect, t, selected=selected, hover=hover, flat=True)
        p.fillRect(QRectF(rect.left(), rect.bottom() - 1, rect.width(), 1), hud.tint(t.gold, 30))
        icon = QRectF(rect.left() + 12, rect.center().y() - 8, 16, 16)
        p.setPen(glyphs.pen(QColor(t.gold), 1.3))
        glyphs.category(p, icon, category_of(att.get("mime_type")))
        p.setBrush(Qt.NoBrush)
        local = local_file(att)
        place = place_text(message, att, local)
        small = fonts.label(t)
        metrics = QFontMetrics(small)
        p.setFont(small)
        right = rect.right() - 10
        if rect.width() >= 420 or place in ("ERROR", "PERDIDO", "EN ESPERA"):  # en una lista estrecha, solo si avisa
            tag = place_tag(message, att, local) if rect.width() >= 760 else place  # el origen, si cabe
            tag_w = max(metrics.horizontalAdvance("SOLO NUBE"), metrics.horizontalAdvance(tag)) + 8
            p.setPen(QColor(t.warn) if place in ("ERROR", "PERDIDO") else
                     QColor(t.gold) if place == "NUBE + PC" else hud.tint(t.ink, 170))
            p.drawText(QRectF(right - tag_w, rect.top(), tag_w, rect.height()), Qt.AlignRight | Qt.AlignVCenter,
                       tag)
            right -= tag_w + 14
        p.setPen(hud.tint(t.ink, 215))
        p.drawText(QRectF(right - 76, rect.top(), 76, rect.height()), Qt.AlignRight | Qt.AlignVCenter,
                   human_size(int(att.get("size_bytes") or 0)))
        right -= 90
        if rect.width() >= 760:  # con sitio, de dónde vino y cuándo
            meta = f"{device_name(message.get('device'))} · {when_text(message.get('sent_at'))}"
            p.setPen(hud.tint(t.ink, 160))
            p.drawText(QRectF(right - 170, rect.top(), 170, rect.height()), Qt.AlignRight | Qt.AlignVCenter,
                       fonts.upper(meta))
            right -= 184
        left = icon.right() + 12
        room = max(right - left, 40)
        p.setFont(fonts.text(t, bold=selected))
        p.setPen(QColor(t.ink))
        name = QFontMetrics(p.font()).elidedText(att.get("file_name") or "", Qt.ElideMiddle, int(room))
        p.drawText(QRectF(left, rect.top(), room, rect.height()), Qt.AlignLeft | Qt.AlignVCenter, name)


# ---------------------------------------------------------------- la capa del escritorio

class ServerView(QWidget):
    notify = Signal(str)  # un aviso corto (archivo nuevo o error sin el escritorio a la vista)
    shown_changed = Signal(bool)
    category_changed = Signal(str)  # lo que se enseña pasó a otra categoría (al mandar un archivo): que lo siga la tarjeta
    HINT = "ELIGE UNA CATEGORÍA ARRIBA A LA IZQUIERDA"
    TOOLS = TOOLS
    _answered = Signal(object, str)  # (respuesta de chat.send, qué se mandó)

    def __init__(self, theme, parent, call, shown=True, in_sight=lambda: False, step_back=lambda: None):
        """Una capa del escritorio (`parent`). `call(acción, **datos)`: el núcleo, devuelve {ok, data|error}; `shown`:
        si empieza a la vista; `in_sight()`: ¿está el escritorio delante de las ventanas?; `step_back()`: lo devuelve
        detrás antes de abrir un diálogo (si no, lo taparía)."""
        super().__init__(parent)
        self.setFocusPolicy(Qt.StrongFocus)
        self.setAcceptDrops(True)
        self.setMouseTracking(True)
        self.theme, self._call, self._in_sight, self._step_back = theme, call, in_sight, step_back
        self._detail, self._files = QRectF(), QRectF()  # el panel de la derecha y la lista, en coordenadas de la capa
        self.shown = False
        self.messages = []
        self.device, self.state, self.detail = "pc", "connecting", ""
        self.usage, self.limit, self.folder = None, 1_000_000_000, ""
        self.category = ""  # la que enseña ("" ninguna: no hay lista)
        self.selected = ""  # id del adjunto elegido ("" ninguno: no hay contenido)
        self._armed = None  # (acción, id) que espera la segunda pulsación
        self._hover = None
        self._note, self._warn = "", False
        self._dragging = False
        self._copy_after = set()
        self._shown_key = None
        self._forget = QTimer(self)  # el aviso se va solo
        self._forget.setSingleShot(True)
        self._forget.timeout.connect(self._clear_note)
        self.list = FileList(theme, self)
        self.list.chosen.connect(self.choose)
        self.list.activated.connect(lambda att_id: self.act("open", att_id))
        self.preview = PreviewPane(theme, native_video=False)
        self.preview.setParent(self)
        self.preview.layout().setSizeConstraint(QLayout.SetNoConstraint)
        self.list.hide()
        self.preview.hide()
        self._answered.connect(self._sent)
        self.trace = LayerTrace(self, enter_ms=OPEN_MS, leave_ms=SHUT_MS, on_drawn=lambda _d: self.update())
        self.retheme(theme)
        self.hide()
        if shown:
            self.set_shown(True, remember=False)

    # ---------- sitio ----------

    def rects(self):
        """Las zonas (`zones`) de esta capa: su panel de la derecha y el sitio de la lista (en coordenadas de la capa)."""
        return zones(self._detail, self._files)

    def tool_rects(self):
        """Los botones de la cabecera: en una fila, repartiéndose el ancho."""
        head = self.rects()["head"]
        n = len(self.TOOLS)
        width = (head.width() - 6 * (n - 1)) / n
        return {key: QRectF(head.left() + i * (width + 6), head.top() + 60, width, BUTTON_H)
                for i, (key, _label) in enumerate(self.TOOLS)}

    def action_rects(self):
        """Los botones bajo el contenido, en las filas que hagan falta; cada fila ocupa todo el ancho."""
        area = self.rects()["actions"]
        font = fonts.label(self.theme)
        rows, row, used = [], [], 0.0
        for key, label in ACTIONS:
            width = QFontMetrics(font).horizontalAdvance(fonts.upper(label)) + 20
            if row and used + 6 + width > area.width():
                rows.append(row)
                row, used = [], 0.0
            used += width + (6 if row else 0)
            row.append((key, width))
        rows.append(row)
        out = {}
        for i, line in enumerate(rows):
            spare = (area.width() - sum(w for _k, w in line) - 6 * (len(line) - 1)) / len(line)
            x = area.left()
            for key, width in line:
                out[key] = QRectF(x, area.top() + i * (BUTTON_H + 6), width + spare, BUTTON_H)
                x += width + spare + 6
        return out

    def list_rect(self):
        """Los nombres de los archivos ocupan todo el sitio de la lista, debajo de su rótulo."""
        return self.rects()["files"]

    def _arrange(self):
        r = self.rects()
        self.list.setGeometry(self.list_rect().toAlignedRect())
        self.preview.setGeometry(r["preview"].adjusted(2, 2, -2, -2).toAlignedRect())

    def resizeEvent(self, event):
        self._arrange()
        super().resizeEvent(event)

    # ---------- mostrar y ocultar ----------

    def set_embedded(self, rect, files=None):
        """La escena lo pone en `rect` (el panel de detalle, en la pantalla) con la lista en `files` (debajo del panel grande
        del nivel) o, con None, lo quita. La capa abarca las dos zonas, pero solo ellas existen para el ratón: lo que queda
        entre medias (el panel grande) es de la escena."""
        if rect is None:
            self.set_shown(False)
            return
        detail = QRectF(rect).toAlignedRect()
        place = QRectF(files).toAlignedRect() if files is not None else QRectF().toAlignedRect()
        box = detail.united(place) if files is not None else detail
        if box != self.geometry():
            self.setGeometry(box)
        self._detail = QRectF(detail.translated(-box.topLeft()))
        self._files = QRectF(place.translated(-box.topLeft())) if files is not None else QRectF()
        region = QRegion(self._detail.toAlignedRect())
        if files is not None:
            region = region.united(QRegion(self._files.toAlignedRect()))
        self.setMask(region)
        self._arrange()
        self.set_shown(True)

    def toggle(self):
        self.set_shown(not self.shown)

    def set_shown(self, shown, remember=False):
        """Pone o quita el Server (`remember` queda por compatibilidad). Al abrirse se trae lo guardado y el marco se
        traza; al cerrarse se recoge."""
        if shown == self.shown:
            return
        self.shown = shown
        if shown:
            self.refresh_data()
            self._call("chat.refresh")  # y que se repase el servidor ya: lo que cambió llega en un momento
            if self.state in ("auth_error", "unconfigured"):
                self._call("chat.reload")  # quizá ya se corrigió el .env: se vuelve a leer y a entrar
            self._arrange()
            self.show()
            self.raise_()
            self.trace.enter()
        else:
            self.preview.stop()
            self.selected = ""
            self._armed = None
            self._clear_note()
            self.refresh()
            self.trace.leave(self._gone)
        self.shown_changed.emit(shown)

    def _gone(self):
        if not self.shown:
            self.hide()

    def refresh_data(self):
        """Todo lo guardado en esta PC (rápido, sin red), con la conexión y el espacio usado."""
        result = self._call("chat.history", limit=CATALOG)
        if result.get("ok") and result.get("data"):
            self.load(result["data"])

    def load(self, data):
        state, detail = data.get("state") or "connecting", data.get("detail", "")
        if state == "unconfigured" and not detail:  # el servicio aún no ha leído el .env
            state = "connecting"
        self.device, self.state, self.detail = data.get("device", "pc"), state, detail
        self.usage, self.limit = data.get("usage"), data.get("limit") or self.limit
        self.folder = data.get("folder", "")
        self.messages = list(data.get("messages") or [])
        self.refresh()

    # ---------- lo que llega del servicio ----------

    def on_event(self, event):
        kind = event.get("kind")
        if kind == "connection":
            self.state, self.detail = event["state"], event.get("detail", "")
            if self.state == "online":
                self.refresh_data()
                return
        elif kind == "message":
            self._upsert(event["message"])
            if event.get("incoming") and not (self.shown and self._in_sight()):
                names = ", ".join(a["file_name"] for a in event["message"]["attachments"])
                self.notify.emit(f"Server · {device_name(event['message'].get('device'))}: 📎 {names[:80]}")
        elif kind == "status" and event.get("message"):
            self._upsert(event["message"])
        elif kind == "deleted":
            self.messages = [m for m in self.messages if m["id"] != event["id"]]
        elif kind in ("history", "older"):
            for message in event["messages"]:
                self._upsert(message, refresh=False)
        elif kind == "attachment":
            self._attachment_saved(event)
        elif kind == "usage":
            self.usage, self.limit = event["bytes"], event["limit"]
        elif kind == "error":
            if self.shown:
                self.say(event["error"], warn=True)
            if not (self.shown and self._in_sight()):
                self.notify.emit(event["error"])
            return
        else:
            return
        self.refresh()

    def _upsert(self, message, refresh=True):
        index = next((i for i, m in enumerate(self.messages) if m["id"] == message["id"]), None)
        if index is None:
            self.messages.append(message)
        else:
            self.messages[index] = message
        if refresh:
            self.refresh()

    def _attachment_saved(self, event):
        for message in self.messages:
            for att in message["attachments"]:
                if att["id"] == event["attachment_id"]:
                    att.update(local_path=event["path"], kept=KEPT)
        if event["attachment_id"] in self._copy_after:
            self._copy_after.discard(event["attachment_id"])
            self._copy_file(event["path"])
        if event["attachment_id"] == self.selected:
            self._show_preview(force=True)

    # ---------- elegir ----------

    def mine(self):
        """Los mensajes que enseña esta vista (el Server, todos; el cel, los que vienen del móvil)."""
        return self.messages

    def rows(self):
        return [(m, a) for m, a in items(self.mine()) if category_of(a.get("mime_type")) == self.category]

    def refresh(self):
        """Rehace la lista y el contenido con los datos de ahora."""
        rows = self.rows()
        if not any(a["id"] == self.selected for _m, a in rows):
            self.selected = ""
        self._arrange()
        self.list.set_rows(rows, self.selected)
        self.list.setGeometry(self.list_rect().toAlignedRect())
        self.list.follow()
        self.list.setVisible(bool(self.category))
        self._show_preview()
        self.update()

    def choose_category(self, key):
        """La escena elige la categoría (la tarjeta de la torre): se enseñan sus archivos."""
        if key != self.category and key in dict(CATEGORIES):
            self.category, self.selected, self._armed = key, "", None
            self._clear_note()
            self.refresh()

    def clear_selection(self):
        """Quita el archivo elegido (y su contenido). True si había algo elegido."""
        if not (self.selected or self._armed):
            return False
        self.selected = ""
        self._armed = None
        self._clear_note()
        self.refresh()
        return True

    def choose(self, att_id):
        if att_id != self.selected:
            self._armed = None
        self.selected = att_id
        self.list.selected = att_id
        self.list.update()
        self._show_preview()
        self.update()

    def current(self):
        return next(((m, a) for m in self.messages for a in m["attachments"] if a["id"] == self.selected), (None, None))

    def _show_preview(self, force=False):
        message, att = self.current()
        key = (att or {}).get("id"), local_file(att or {})
        if key == self._shown_key and not force:
            return
        self._shown_key = key
        if att is None:
            self.preview.stop()
            self.preview.hide()
            return
        self.preview.show()
        path = local_file(att)
        info = " · ".join(x for x in (human_size(int(att.get("size_bytes") or 0)), device_name(message.get("device")),
                                      when_text(message.get("sent_at")), place_text(message, att, path).lower()) if x)
        if path is None:
            self.preview.stop()
            self.preview.title.setText(att.get("file_name") or "")
            self.preview.info.setText(info)
            if message.get("status") == "sent" and message.get("cloud", 1) and att.get("kept") != LOST:
                self.preview._say("Está en la nube: bajándolo a esta PC…")
                self._call("chat.fetch_attachment", message_id=message["id"], attachment_id=att["id"])
            else:
                self.preview._say("Este archivo ya no está en esta PC")
            return
        try:
            self.preview.show_path(path, info)
            if kind_of(path) in ("audio", "video"):
                self.preview.media().player.pause()  # se reproduce cuando lo pidas
        except Exception:
            log.exception("La vista previa de %s falló", path)

    # ---------- acciones ----------

    def act(self, action, att_id=None):
        """Lo que hacen los botones bajo el contenido (y Enter, Supr) con el archivo elegido."""
        if att_id is not None:
            self.choose(att_id)
        message, att = self.current()
        if att is None:
            return
        if action in CONFIRM and self._armed != (action, att["id"]):
            self._armed = (action, att["id"])
            self.update()
            return
        self._armed = None
        if action == "open":
            self._call("chat.fetch_attachment", message_id=message["id"], attachment_id=att["id"], open=True)
        elif action == "reveal":
            self._call("chat.reveal", message_id=message["id"], attachment_id=att["id"])
        elif action == "copy":
            path = local_file(att)
            if path:
                self._copy_file(path)
            else:
                self._copy_after.add(att["id"])
                self._call("chat.fetch_attachment", message_id=message["id"], attachment_id=att["id"])
                self.say("Bajando el archivo para copiarlo…")
        elif action == "cloud":
            self._do("chat.remove_cloud", id=message["id"])
        elif action == "delete":
            self.preview.stop()
            self._do("chat.delete", id=message["id"])
        self.update()

    def tool(self, key):
        if key == "folder":
            self._do("chat.open_folder")
        elif key == "send":
            self.pick_files()
        elif key == "paste":
            self.paste()
        elif key == "clean":
            self.clean()

    def clean(self):
        """«Limpiar»: la primera pulsación dice cuánto se quitaría de la nube (de la categoría elegida o de todo) y la
        segunda lo hace."""
        scope = self.category or None
        chosen, size = clean_plan(self.messages, scope)
        name = dict(CATEGORIES).get(scope, "Todo")
        if not chosen:
            self._armed = None
            self.say(f"{name}: nada que limpiar (solo se quita de la nube lo que ya está guardado en esta PC)")
            return
        if self._armed != ("clean", scope):
            self._armed = ("clean", scope)
            files = f"{len(chosen)} archivo{'s' if len(chosen) != 1 else ''}"
            self.say(f"{name}: se quitan de la nube {files} ({human_size(size)}); tus copias en la PC se quedan. "
                     "Pulsa Limpiar otra vez.", warn=True)
            return
        self._armed = None
        self._clean(scope)

    def _clean(self, scope):
        result = self._call("chat.clean", category=scope)
        if result.get("ok"):
            data = result["data"]
            self.say(f"Quitados de la nube {data['count']} archivos: se liberan {human_size(data['bytes'])}")
        else:
            self.say(result["error"]["message"], warn=True)

    def _do(self, action, **data):
        result = self._call(action, **data)
        if not result.get("ok"):
            self.say(result["error"]["message"], warn=True)
        return result

    def _copy_file(self, path):
        mime = QMimeData()
        mime.setUrls([QUrl.fromLocalFile(path)])  # se pega en el Explorador como un archivo
        QApplication.clipboard().setMimeData(mime)
        self.say("Archivo copiado")

    # ---------- mandar ----------

    def send(self, paths):
        """Manda archivos o carpetas al momento (lo que copia o comprime va en un hilo)."""
        paths = [str(p) for p in paths]
        if not paths:
            return
        what = Path(paths[0]).name if len(paths) == 1 else f"{len(paths)} archivos"
        self.say(f"Preparando {what}…")
        self._run(lambda: self._answered.emit(self._call("chat.send", paths=paths), what))

    def _run(self, job):
        """Lo que copia o comprime archivos va en un hilo: la interfaz no se para (las pruebas lo cambian)."""
        threading.Thread(target=job, daemon=True, name="kyora-server-send").start()

    def _sent(self, result, what):
        if result.get("ok"):
            self.say(f"Enviando: {what}")
            sent = result.get("data") or []
            if sent and sent[-1].get("attachments"):  # lo enviado se ve al momento, en su categoría
                att = sent[-1]["attachments"][0]
                self._upsert(sent[-1], refresh=False)
                self.category = category_of(att.get("mime_type"))
                self.selected = att["id"]
                self.refresh()
                self.category_changed.emit(self.category)
        else:
            self.say(result["error"]["message"], warn=True)

    def paste(self):
        """Ctrl+V o «Pegar»: archivos copiados en el Explorador o una captura del portapapeles."""
        source = QApplication.clipboard().mimeData()
        paths = local_paths(source)
        if paths:
            self.send(paths)
        elif source is not None and source.hasImage():
            image = source.imageData()
            if isinstance(image, QImage) and not image.isNull():
                folder = Path(tempfile.gettempdir()) / "KyoraServer"
                folder.mkdir(parents=True, exist_ok=True)
                path = folder / f"captura-{datetime.now():%Y%m%d-%H%M%S}.png"
                if image.save(str(path), "PNG"):
                    self.send([str(path)])
        else:
            self.say("Aquí solo se envían archivos e imágenes: copia uno y pulsa Pegar", warn=True)

    def pick_files(self):
        self._step_back()
        paths, _ = QFileDialog.getOpenFileNames(None, "Enviar al Server", str(Path.home()))
        if paths:
            self.send(paths)

    def say(self, text, warn=False):
        self._note, self._warn = text, warn
        self._forget.start(NOTE_MS)
        self.update()

    def _clear_note(self):
        self._forget.stop()
        self._note, self._warn = "", False
        if self._armed and self._armed[0] == "clean":
            self._armed = None
        self.update()

    # ---------- teclado, soltar y ratón ----------

    def handle_key(self, event):
        """Las teclas del Server (con el escritorio al frente). True si la usó."""
        key, mods = event.key(), event.modifiers()
        if key == Qt.Key_Escape:
            return self.clear_selection()  # sin archivo elegido, Esc es de la escena (vuelve a la torre)
        if event.matches(QKeySequence.Paste):
            self.paste()
        elif (key == Qt.Key_O and mods & Qt.ControlModifier) or event.text() == "+":
            self.pick_files()
        elif key in (Qt.Key_Up, Qt.Key_Down) and self.category and self.list.rows:
            self.list.move_by(-1 if key == Qt.Key_Up else 1)
        elif key in (Qt.Key_Return, Qt.Key_Enter) and self.selected:
            self.act("open")
        elif key == Qt.Key_Delete and self.selected:
            self.act("delete")
        elif key == Qt.Key_Space and self.selected:
            return self.preview.play_pause()
        else:
            return False
        return True

    def keyPressEvent(self, event):
        if not self.handle_key(event):
            event.ignore()  # Esc sin nada elegido: es del escritorio

    def focusNextPrevChild(self, _next):
        return False  # Tab cambia de categoría

    def _drop_here(self, _pos):
        """La capa es justo el panel: se manda lo que se suelta en él (soltar en otra parte del escritorio no sube
        nada sin querer). Lo que se suelta sobre el nivel lo recoge la escena y llama a `send`."""
        return True

    def _set_dragging(self, on):
        if on != self._dragging:
            self._dragging = on
            self.update()

    def dragEnterEvent(self, event):
        if event.mimeData().hasUrls():
            event.acceptProposedAction()
            self._set_dragging(self._drop_here(QPointF(event.position())))

    def dragMoveEvent(self, event):
        here = event.mimeData().hasUrls() and self._drop_here(QPointF(event.position()))
        self._set_dragging(here)
        event.acceptProposedAction() if here else event.ignore()

    def dragLeaveEvent(self, _):
        self._set_dragging(False)

    def dropEvent(self, event):
        self._set_dragging(False)
        paths = local_paths(event.mimeData())
        if paths and self._drop_here(QPointF(event.position())):
            event.acceptProposedAction()
            self.send(paths)
        else:
            event.ignore()

    def _hit(self, pos):
        for key, rect in self.tool_rects().items():
            if rect.contains(pos):
                return ("tool", key)
        if self.selected:
            for key, rect in self.action_rects().items():
                if rect.contains(pos):
                    return ("action", key)
        return None

    def _occupied(self, pos):
        """¿Hay algo del Server bajo `pos`? Si no, el clic es del escritorio."""
        r = self.rects()
        return r["frame"].contains(pos) or r["list_frame"].contains(pos)

    def mouseMoveEvent(self, event):
        hit = self._hit(event.position())
        if hit != self._hover:
            self._hover = hit
            self.setCursor(Qt.PointingHandCursor if hit else Qt.ArrowCursor)
            self.update()

    def leaveEvent(self, _):
        self._hover = None
        self.update()

    def mousePressEvent(self, event):
        if not self._occupied(event.position()):
            event.ignore()

    def mouseReleaseEvent(self, event):
        hit = self._hit(event.position()) if event.button() == Qt.LeftButton else None
        if hit is None:
            if not self._occupied(event.position()):
                event.ignore()
            return
        kind, key = hit
        if kind == "tool":
            self.tool(key)
        else:
            self.act(key)

    # ---------- pintura ----------

    def retheme(self, theme):
        self.theme = theme
        self.preview.setStyleSheet(stylesheet(theme, flat_style=True) +
                                   "#Preview { background: transparent; border: 0; }")
        self.update()

    def status(self):
        """(texto, tono) de la conexión."""
        label, hint, tone = STATES.get(self.state, STATES["connecting"])
        if self.detail and (self.state == "unconfigured" or (self.state == "offline" and self.detail != NO_NETWORK)):
            hint = self.detail  # qué falta, o por qué no se conecta (no siempre es la red)
        return label + (f" · {hint}" if hint else ""), tone

    def paint_shade(self, _p, _screen):
        pass  # el fondo HUD ya es oscuro

    def paintEvent(self, _):
        t = self.theme
        p = QPainter(self)
        p.setRenderHint(QPainter.Antialiasing)
        p.setRenderHint(QPainter.TextAntialiasing)
        p.setOpacity(self.trace.opacity())
        drawn = self.trace.drawn
        r = self.rects()
        paint_frame(p, r["frame"], t, drawn)
        self._paint_head(p, r["head"])
        hud.paint_sweep(p, r["frame"], t, drawn)
        paint_frame(p, r["list_frame"], t, drawn)
        if self.category:
            self._paint_list_head(p, r["title"], self.list_rect())
        else:
            p.setFont(fonts.label(t))
            hud.paint_lead(p, r["title"], self.HINT, hud.tint(t.ink, 185), marker=t.gold)
            p.fillRect(QRectF(r["title"].left(), r["title"].bottom() - 1, r["title"].width(), 1), QColor(t.line))
        self._paint_content(p, r["preview"])
        if self._dragging:
            self._paint_drop(p, r)
        p.end()

    def _paint_drop(self, p, r):
        """Dónde se puede soltar: un contorno de rayas alrededor del panel y su rótulo."""
        t = self.theme
        area = r["frame"].adjusted(4, 4, -4, -4)
        p.fillRect(area, hud.tint(t.gold, 20))
        p.setBrush(Qt.NoBrush)
        p.setPen(QPen(QColor(t.gold), 1, Qt.DashLine))
        p.drawRect(area)
        text = "SUELTA PARA ENVIAR AL SERVER"
        width = QFontMetrics(fonts.label(t, bold=True)).horizontalAdvance(text) + 10
        corner = QPointF(area.center().x() - width / 2, area.top() - 1)
        glass.paint_tag(p, QRectF(corner.x(), max(corner.y(), 0), 0, 18), text, t)

    def _paint_head(self, p, head):
        t = self.theme
        text, tone = self.status()
        color = QColor({"warn": t.warn, "holo": t.gold}.get(tone, t.dim))
        p.fillRect(QRectF(head.left(), head.top() + 5, 6, 6), color)
        p.setFont(fonts.label(t))
        p.setPen(color)
        shown = QFontMetrics(p.font()).elidedText(fonts.upper(text), Qt.ElideRight, int(head.width() - 16))
        p.drawText(QRectF(head.left() + 14, head.top(), head.width() - 14, 16), Qt.AlignLeft | Qt.AlignVCenter, shown)
        self._paint_meter(p, head)
        for key, label in self.TOOLS:
            state = "hover" if self._hover == ("tool", key) else ("active" if key == "send" else "idle")
            if key == "clean" and self._armed and self._armed[0] == "clean":
                state = "danger"
            paint_holo_button(p, self.tool_rects()[key], label, t, state)
        note = self._note or (AUTH_HELP if self.state == "auth_error" else "")
        if note:
            p.setFont(fonts.label(t))
            p.setPen(QColor(t.warn) if self._warn or not self._note else hud.tint(t.ink, 220))
            p.drawText(QRectF(head.left(), head.top() + 96, head.width(), HEAD_H - 96),
                       Qt.AlignLeft | Qt.AlignTop | Qt.TextWordWrap, note)

    def _paint_meter(self, p, head):
        """La línea bajo el estado: lo que ocupa la nube, con su barra."""
        t = self.theme
        row = QRectF(head.left(), head.top() + 22, head.width(), 18)
        p.setFont(fonts.label(t))
        p.setPen(hud.tint(t.ink, 190))
        p.drawText(row, Qt.AlignLeft | Qt.AlignVCenter, "NUBE")
        warn = self.usage is not None and self.usage >= self.limit * USAGE_WARN
        p.setFont(fonts.mono(t, bold=True))
        p.setPen(QColor(t.warn if warn else t.ink))
        p.drawText(row, Qt.AlignRight | Qt.AlignVCenter, usage_text(self.usage, self.limit) or "—")
        share = min(self.usage / self.limit, 1.0) if self.usage is not None and self.limit else 0.0
        hud.paint_segments(p, QRectF(head.left(), row.bottom() + 3, head.width(), 5), share * 100 if share else None,
                           t, segments=32, warn=warn)

    def _paint_list_head(self, p, title, files):
        """El rótulo de la lista en su marco: la categoría, cuántos archivos y cuánto ocupan."""
        t = self.theme
        stats = summary(self.mine())[self.category]
        count = stats["count"]
        hud.paint_section(p, title.adjusted(0, 2, 0, 0), dict(CATEGORIES)[self.category], t,
                          count=f"{count} {'ARCHIVO' if count == 1 else 'ARCHIVOS'} · {human_size(stats['bytes'])}")

    def _paint_content(self, p, rect):
        """El marco del contenido y los botones del archivo (sin archivo elegido, solo una indicación)."""
        t = self.theme
        paint_frame(p, rect, t, self.trace.drawn)
        if not self.selected:
            p.setFont(fonts.label(t))
            p.setPen(hud.tint(t.ink, 150))
            p.drawText(rect, Qt.AlignCenter, "ELIGE UN ARCHIVO PARA VER SU CONTENIDO")
            return
        message, att = self.current()
        local = local_file(att or {})
        for key, area in self.action_rects().items():
            label = dict(ACTIONS)[key]
            state = "hover" if self._hover == ("action", key) else "idle"
            if self._armed is not None and self._armed[0] == key:
                state, label = "danger", CONFIRM[key]
            elif key == "cloud" and not (message and message.get("cloud", 1) and message.get("status") == "sent"
                                         and local):  # solo se quita de la nube lo que ya está guardado aquí
                state = "disabled"
            paint_holo_button(p, area, label, t, state)
