"""El Server en el escritorio (ver docs/design/designSystem.md, «Server»): tus archivos entre la PC y el móvil, en la columna de
la izquierda, siempre a la vista.

- Arriba, las cuatro categorías (Imágenes, Audio, Videos y Documentos) con cuántos archivos hay de cada una.
- En medio, los archivos de la elegida, del más nuevo al más antiguo. **Un clic** elige uno: el holograma del reactor pasa a ser
  ese archivo (una foto se ve ella misma; si solo está en la nube, se baja). **Doble clic** lo abre.
- Abajo, lo que ocupa la nube (de 1 GB) y los botones: Enviar, Pegar, Carpeta y Limpiar o, con un archivo elegido, Abrir,
  Carpeta, Copiar, quitarlo de la nube (se queda en la PC) y borrarlo de las dos partes. Lo que quita algo pide una segunda
  pulsación.

Para mandar: suelta archivos o carpetas sobre el panel, o pulsa «Enviar» o «Pegar» (también capturas). Con el escritorio al
frente valen además las teclas: Ctrl+V, +, ↑/↓, Enter, Supr y Esc.

Los datos vienen del servicio (`kyora/chat/service.py`): `call("chat.…")` para pedir y `on_event(evento)` para lo que
llega solo.
"""
import tempfile
import threading
from datetime import datetime
from pathlib import Path

from PySide6.QtCore import QMimeData, QRectF, Qt, QTimer, QUrl, Signal
from PySide6.QtGui import QImage, QKeySequence
from PySide6.QtWidgets import QApplication, QFileDialog

from kyora.chat.categories import CATEGORIES, category_of, clean_plan, items, summary
from kyora.search.folders import human_size
from kyora.ui import glyphs
from kyora.ui.deskCore import Focus
from kyora.ui.hudPanel import HudPanel

ROW_H = 38  # el alto de una fila, a escala 1
NOTE_MS = 9000  # lo que se queda un aviso
CATALOG = 100_000  # «todo» lo guardado
USAGE_WARN = 0.8
NO_NETWORK = "Sin conexión con Supabase"  # lo que dice kyora/chat/client.py sin red: ya se cuenta de otra forma
LOST = 2  # attachments.kept: ya no se puede conseguir
KEPT = 1
MONTHS = ("ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sep", "oct", "nov", "dic")
DEVICES = {"pc": "PC", "movil": "Móvil"}
STATES = {
    "unconfigured": ("Sin configurar", "rellena server/supabase/.env", "warn"),
    "connecting": ("Conectando…", "", "dim"),
    "paused": ("Apagado", "enciéndelo en Configuración", "dim"),
    "online": ("En línea", "", "accent_text"),
    "offline": ("Sin conexión", "los archivos saldrán al volver", "warn"),
    "auth_error": ("No se pudo entrar", "correo o contraseña mal en server/supabase/.env", "warn"),
}
AUTH_HELP = "Corrige CHAT_EMAIL y CHAT_PASSWORD en server/supabase/.env y pulsa Ctrl+Shift+C para volver a entrar."
SHORT = {"images": "Imágenes", "audio": "Audio", "video": "Videos", "docs": "Docs"}  # lo que cabe en su pestaña
TOOLS = (("send", "Enviar", glyphs.plus), ("paste", "Pegar", glyphs.copy), ("folder", "Carpeta", glyphs.folder),
         ("clean", "Limpiar", glyphs.cloud))
ACTIONS = (("open", "Abrir", glyphs.play), ("reveal", "Carpeta", glyphs.folder), ("copy", "Copiar", glyphs.copy),
           ("cloud", "Quitar de la nube", glyphs.cloud), ("delete", "Borrar", glyphs.trash))
CONFIRM = {"cloud": "¿Quitar de la nube?", "delete": "¿Borrar de todas partes?"}  # lo que dicen al esperar la segunda pulsación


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


class ServerView(HudPanel):
    BOX = "server"
    TITLE = "Servidor"
    DROPS = True
    notify = Signal(str)  # un aviso corto (archivo nuevo o error sin el escritorio a la vista)
    changed = Signal()  # cambió lo guardado
    _answered = Signal(object, str)  # (respuesta de chat.send, qué se mandó)

    def __init__(self, theme, parent, call, in_sight=lambda: False, step_back=lambda: None):
        """`call(acción, **datos)`: el núcleo, devuelve {ok, data|error}; `in_sight()`: ¿está el escritorio delante de las
        ventanas?; `step_back()`: lo devuelve detrás antes de abrir un diálogo (si no, lo taparía)."""
        super().__init__(theme, parent)
        self.setAcceptDrops(True)
        self._call, self._in_sight, self._step_back = call, in_sight, step_back
        self.messages = []
        self.device, self.state, self.detail = "pc", "connecting", ""
        self.usage, self.limit, self.folder = None, 1_000_000_000, ""
        self.category = "images"
        self.selected = ""  # id del adjunto elegido ("" ninguno)
        self._armed = None  # (acción, id) que espera la segunda pulsación
        self._note, self._warn = "", False
        self._dragging = False
        self._copy_after = set()
        self._forget = QTimer(self)  # el aviso se va solo
        self._forget.setSingleShot(True)
        self._forget.timeout.connect(self._clear_note)
        self._answered.connect(self._sent)

    # ---------- lo guardado ----------

    def wake(self):
        """Ctrl+Shift+C: se trae lo guardado y se repasa el servidor (y el .env, si no se pudo entrar)."""
        self.refresh_data()
        self._call("chat.refresh")
        if self.state in ("auth_error", "unconfigured"):
            self._call("chat.reload")  # quizá ya se corrigió el .env: se vuelve a leer y a entrar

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
        self.reload()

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
            if event.get("incoming") and not self._in_sight():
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
            self.say(event["error"], warn=True)
            if not self._in_sight():
                self.notify.emit(event["error"])
            return
        else:
            return
        self.reload()

    def _upsert(self, message, refresh=True):
        index = next((i for i, m in enumerate(self.messages) if m["id"] == message["id"]), None)
        if index is None:
            self.messages.append(message)
        else:
            self.messages[index] = message
        if refresh:
            self.reload()

    def _attachment_saved(self, event):
        for message in self.messages:
            for att in message["attachments"]:
                if att["id"] == event["attachment_id"]:
                    att.update(local_path=event["path"], kept=KEPT)
        if event["attachment_id"] in self._copy_after:
            self._copy_after.discard(event["attachment_id"])
            self._copy_file(event["path"])
        if event["attachment_id"] == self.selected:
            self._look_file()

    # ---------- elegir ----------

    def rows(self):
        return [(m, a) for m, a in items(self.messages) if category_of(a.get("mime_type")) == self.category]

    def reload(self):
        """Los datos cambiaron: si lo elegido ya no está, se suelta, y se repinta."""
        if self.selected and self.current()[1] is None:
            self.selected = ""
            self.look(None)
        self.refresh()
        self.changed.emit()

    def choose_category(self, key):
        """Enseña los archivos de una categoría (y el holograma, la suya)."""
        if key not in dict(CATEGORIES):
            return
        if key != self.category:
            self.category, self.selected, self._armed, self.offset = key, "", None, 0.0
            self._clear_note()
        self.refresh()
        self._look_category()

    def _look_category(self):
        data = summary(self.messages)[self.category]
        count = data["count"]
        self.look(Focus(self.category, dict(CATEGORIES)[self.category],
                        (f"{count} archivo{'s' if count != 1 else ''}", human_size(data["bytes"]) if count else "En el Server")))

    def pinned(self):
        return bool(self.selected)

    def clear_selection(self):
        """Quita el archivo elegido. True si había algo elegido."""
        if not (self.selected or self._armed):
            return False
        self.selected, self._armed = "", None
        self._clear_note()
        self.look(None)
        self.refresh()
        return True

    def choose(self, att_id):
        """Elige un archivo: el holograma pasa a ser él y, si solo está en la nube, se baja."""
        if att_id != self.selected:
            self._armed = None
        self.selected = att_id
        message, att = self.current()
        if att is None:
            return
        self.refresh()
        self._look_file()
        if (local_file(att) is None and message.get("status") == "sent" and message.get("cloud", 1)
                and att.get("kept") != LOST):
            self._call("chat.fetch_attachment", message_id=message["id"], attachment_id=att["id"])

    def _look_file(self):
        message, att = self.current()
        if att is None:
            return
        path, kind = local_file(att), category_of(att.get("mime_type"))
        place = place_text(message, att, path).capitalize().replace("pc", "PC")
        self.look(Focus(kind, att.get("file_name") or "Archivo", (human_size(int(att.get("size_bytes") or 0)), place),
                        path if path and kind == "images" else ""))

    def current(self):
        return next(((m, a) for m in self.messages for a in m["attachments"] if a["id"] == self.selected), (None, None))

    def move_by(self, step):
        """↑/↓: el archivo de antes o el de después."""
        rows = self.rows()
        if not rows:
            return
        at = next((i for i, (_m, a) in enumerate(rows) if a["id"] == self.selected), None)
        at = (0 if step > 0 else len(rows) - 1) if at is None else max(0, min(at + step, len(rows) - 1))
        self.choose(rows[at][1]["id"])
        self.show_row(at, ROW_H * self.k)

    # ---------- acciones ----------

    def use(self, key):
        kind, _, name = key.partition(":")
        if kind == "tab":
            self.choose_category(name)
        elif kind == "row":
            rows = self.rows()
            if int(name) < len(rows):
                self.choose(rows[int(name)][1]["id"])
        elif kind == "tool":
            self.tool(name)
        elif kind == "do":
            self.act(name)

    def use_twice(self, key):
        if key.startswith("row:"):
            self.use(key)
            self.act("open")
        else:
            self.use(key)

    def tip(self, key):
        kind, _, name = key.partition(":")
        if kind == "row":
            rows = self.rows()
            if int(name) < len(rows):
                message, att = rows[int(name)]
                return (f"{att.get('file_name')}\n{device_name(message.get('device'))} · {when_text(message.get('sent_at'))} · "
                        f"{place_text(message, att, local_file(att)).lower()}\nDoble clic para abrirlo")
        return {"tool:clean": "Quita de la nube lo que ya está guardado en esta PC", "tool:folder": "Abre la carpeta del Server",
                "tool:send": "Elegir archivos para mandar (o suéltalos aquí)", "tool:paste": "Manda lo copiado o una captura",
                "do:cloud": "Quitar de la nube: se queda en esta PC", "do:delete": "Borrarlo de la nube y de esta PC",
                "do:open": "Abrir", "do:reveal": "Enseñarlo en su carpeta", "do:copy": "Copiar el archivo"}.get(key, "")

    def act(self, action, att_id=None):
        """Lo que hacen los botones de abajo (y Enter, Supr) con el archivo elegido."""
        if att_id is not None:
            self.choose(att_id)
        message, att = self.current()
        if att is None:
            return
        if action in CONFIRM and self._armed != (action, att["id"]):
            self._armed = (action, att["id"])
            self.refresh()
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
            self._do("chat.delete", id=message["id"])
        self.refresh()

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
                self.category, self.offset = category_of(att.get("mime_type")), 0.0
                self.choose(att["id"])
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
        self.refresh()

    def _clear_note(self):
        self._forget.stop()
        self._note, self._warn = "", False
        if self._armed and self._armed[0] == "clean":
            self._armed = None
        self.refresh()

    # ---------- teclado y soltar ----------

    def handle_key(self, event):
        """Las teclas del Server (con el escritorio al frente). True si la usó."""
        key, mods = event.key(), event.modifiers()
        if not self.on:
            return False
        if key == Qt.Key_Escape:
            return self.clear_selection()  # sin archivo elegido, Esc es del escritorio
        if event.matches(QKeySequence.Paste):
            self.paste()
        elif (key == Qt.Key_O and mods & Qt.ControlModifier) or event.text() == "+":
            self.pick_files()
        elif key in (Qt.Key_Up, Qt.Key_Down):
            self.move_by(-1 if key == Qt.Key_Up else 1)
        elif key == Qt.Key_Tab:
            keys = [name for name, _label in CATEGORIES]
            self.choose_category(keys[(keys.index(self.category) + 1) % len(keys)])
        elif key in (Qt.Key_Return, Qt.Key_Enter) and self.selected:
            self.act("open")
        elif key == Qt.Key_Delete and self.selected:
            self.act("delete")
        else:
            return False
        return True

    def _set_dragging(self, on):
        if on != self._dragging:
            self._dragging = on
            self.refresh()

    def dragEnterEvent(self, event):
        if event.mimeData().hasUrls():
            event.acceptProposedAction()
            self._set_dragging(True)

    def dragMoveEvent(self, event):
        event.acceptProposedAction() if event.mimeData().hasUrls() else event.ignore()

    def dragLeaveEvent(self, _):
        self._set_dragging(False)

    def dropEvent(self, event):
        self._set_dragging(False)
        paths = local_paths(event.mimeData())
        if paths:
            event.acceptProposedAction()
            self.send(paths)
        else:
            event.ignore()

    # ---------- pintura ----------

    def status(self):
        """(texto, tono) de la línea de aviso: el aviso del momento o, sin él, lo que le pasa a la conexión."""
        if self._note:
            return self._note, "warn" if self._warn else "accent_text"
        _name, hint, tone = STATES.get(self.state, STATES["connecting"])
        if self.state == "auth_error":
            return AUTH_HELP, "warn"
        if self.detail and (self.state == "unconfigured" or (self.state == "offline" and self.detail != NO_NETWORK)):
            hint = self.detail  # qué falta, o por qué no se conecta (no siempre es la red)
        return hint[:1].upper() + hint[1:], tone

    def draw(self, kit):
        k = kit.k
        name, _hint, tone = STATES.get(self.state, STATES["connecting"])
        room = kit.frame(QRectF(self.rect()), "Servidor", name, tone)
        self._draw_tabs(kit, QRectF(room.x(), room.y(), room.width(), 44 * k))
        foot = QRectF(room.x(), room.bottom() - 30 * k, room.width(), 30 * k)
        self._draw_buttons(kit, foot)
        meter = QRectF(room.x(), foot.y() - 24 * k, room.width(), 18 * k)
        text, text_tone = self.status()
        if text:  # el aviso, encima de la barra de la nube, en las líneas que pida (como mucho tres)
            most = kit.width(text, 11.5) / room.width()
            high = 15 * k * min(int(most * 1.1) + 1, 3) + 3 * k
            kit.paragraph(QRectF(room.x(), meter.y() - high, room.width(), high), text, 11.5, text_tone)
            meter_top = meter.y() - high
        else:
            meter_top = meter.y()
        self._draw_meter(kit, meter)
        area = QRectF(room.x(), room.y() + 50 * k, room.width(), meter_top - room.y() - 56 * k)
        rows = self.rows()
        if rows:
            self.draw_rows(kit, area, len(rows), ROW_H * k, lambda i, rect, state: self._draw_file(kit, rect, rows[i], state))
        else:
            kit.text(QRectF(area.x(), area.y() + 10 * k, area.width(), 20 * k), "Aquí no hay archivos todavía", 13, "blue_pale",
                     Qt.AlignCenter)
            kit.text(QRectF(area.x(), area.y() + 30 * k, area.width(), 18 * k), "Suelta uno aquí o pulsa Enviar", 11.5, "dim",
                     Qt.AlignCenter)
        if self._dragging:
            kit.fill("gold", 44)
            kit.p.drawRect(area)
            kit.p.setPen(kit.color("gold"))
            kit.p.setBrush(Qt.NoBrush)
            kit.p.drawRect(area)
            kit.text(area, "Suelta para enviar", 16, "ink", Qt.AlignCenter, bold=True)

    def _draw_tabs(self, kit, area):
        k, data = kit.k, summary(self.messages)
        wide = (area.width() - 3 * 5 * k) / 4
        for i, (key, _label) in enumerate(CATEGORIES):
            box = QRectF(area.x() + i * (wide + 5 * k), area.y(), wide, area.height())
            state = self.hit(box, f"tab:{key}")
            if key == self.category:
                state = "on"
            kit.p.setBrush(kit.color("gold", {"on": 76, "hover": 40}.get(state, 8)))
            kit.p.setPen(kit.color("gold", 255 if state else 110))
            kit.p.drawPolygon(kit.cut(box))
            side = 17 * k
            left = box.x() + 7 * k
            kit.glyph(lambda q, b, key=key: glyphs.category(q, b, key), QRectF(left, box.y() + 5 * k, side, side),
                      "ink" if state else "gold")
            kit.text(QRectF(left + side, box.y() + 3 * k, box.right() - left - side - 6 * k, 21 * k), str(data[key]["count"]), 15,
                     "ink" if state else "blue_pale", Qt.AlignRight | Qt.AlignVCenter, bold=True)
            kit.text(QRectF(left, box.y() + 24 * k, box.width() - 10 * k, 17 * k), SHORT[key], 10.5, "ink" if state else "accent_text")

    def _draw_file(self, kit, rect, row, state):
        k, (message, att) = kit.k, row
        path = local_file(att)
        place = place_text(message, att, path)
        if att["id"] == self.selected:
            state = "on"
        kit.row(rect.adjusted(0, 1 * k, 0, -1 * k), state)
        side = 18 * k
        kit.glyph(lambda q, b: glyphs.category(q, b, category_of(att.get("mime_type"))),
                  QRectF(rect.x() + 8 * k, rect.center().y() - side / 2, side, side), "ink" if state else "gold")
        x = rect.x() + 34 * k
        tag = place  # de qué dispositivo llegó va en la segunda línea
        warn = place in ("ERROR", "PERDIDO")
        room = kit.width(tag, 9.5, mono=True) + 6 * k
        kit.text(QRectF(rect.right() - room - 4 * k, rect.y(), room, rect.height()), tag, 9.5, "warn" if warn else "accent_text",
                 Qt.AlignRight | Qt.AlignVCenter, mono=True)
        wide = rect.right() - room - 8 * k - x
        kit.text(QRectF(x, rect.y() + 4 * k, wide, 17 * k), att.get("file_name") or "", 13, "ink", elide=Qt.ElideMiddle)
        info = " · ".join(t for t in (human_size(int(att.get("size_bytes") or 0)), device_name(message.get("device")),
                                      when_text(message.get("sent_at"))) if t)
        kit.text(QRectF(x, rect.y() + 20 * k, wide, 14 * k), info, 10.5, "dim")
        kit.fill("blue_mid", 90)
        kit.p.drawRect(QRectF(rect.x(), rect.bottom() - 0.8 * k, rect.width(), 0.8 * k))

    def _draw_meter(self, kit, rect):
        k = kit.k
        used = self.usage
        share = 0 if not used or not self.limit else 100 * used / self.limit
        warn = share >= USAGE_WARN * 100
        text = usage_text(used, self.limit) if used is not None else "Nube"
        room = kit.width(text, 11) + 4 * k
        kit.text(QRectF(rect.right() - room, rect.y(), room, rect.height()), text, 11, "warn" if warn else "blue_pale",
                 Qt.AlignRight | Qt.AlignVCenter)
        side = 15 * k
        kit.glyph(glyphs.cloud, QRectF(rect.x(), rect.center().y() - side / 2, side, side), "gold")
        kit.bar(QRectF(rect.x() + 22 * k, rect.center().y() - 4 * k, rect.width() - room - 32 * k, 8 * k), share, warn)

    def _draw_buttons(self, kit, rect):
        k = kit.k
        if self._armed and self._armed[0] in CONFIRM:  # esperando la segunda pulsación: el botón lo ocupa todo
            action = self._armed[0]
            half = rect.width() * 0.68
            box = QRectF(rect.x(), rect.y(), half - 5 * k, rect.height())
            self.hit(box, f"do:{action}")
            kit.button(box, CONFIRM[action], "armed")
            box = QRectF(rect.x() + half, rect.y(), rect.width() - half, rect.height())
            kit.button(box, "No", self.hit(box, "do:cancel"))
            return
        chosen = bool(self.selected)
        buttons = [(f"do:{key}", label if key == "open" else "", glyph) for key, label, glyph in ACTIONS] if chosen else [
            (f"tool:{key}", label, glyph) for key, label, glyph in TOOLS]
        gap = 5 * k
        if chosen:
            small = rect.height() * 1.25
            first = rect.width() - 4 * (small + gap)
            widths = [first, small, small, small, small]
        else:
            widths = [(rect.width() - 3 * gap) / 4] * 4
        x = rect.x()
        for (key, label, glyph), wide in zip(buttons, widths):
            box = QRectF(x, rect.y(), wide, rect.height())
            state = self.hit(box, key)
            armed = key == "tool:clean" and self._armed and self._armed[0] == "clean"
            fits = kit.width(label, 11.5) + 34 * k <= wide
            kit.button(box, label, "armed" if armed else state, glyph if fits or not label else None)
            x += wide + gap
