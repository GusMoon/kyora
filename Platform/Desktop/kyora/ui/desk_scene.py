"""El escritorio con sus tres modelos (ver Docs/DISEÑO.md, «El escritorio»): una capa del propio fondo, como el Server,
que nunca queda encima de las ventanas.

- El árbol de Navidad, grande bajo la hora, gira despacio (una vuelta cada 20 s). Solo se repinta su recuadro y se
  para cuando nadie lo ve: con las ventanas tapando el escritorio (`awake()`) o con un panel abierto encima. Un clic
  abre el calendario.
- La PC, arriba a la derecha, abre tus carpetas en un panel que entra por la izquierda (files_panel.py).
- El servidor, abajo a la derecha, abre el Server (server_view.py): sus módulos salen de él y se despliegan a la
  izquierda, con la información a la derecha. A su lado, el estado: si Supabase está en línea y si el cel está corriendo
  (`chat.devices` -> `device_status()` de puente.sql, cada 30 s en un hilo).

Solo hay un panel abierto a la vez; mientras está, el árbol se apaga. Esc o un clic en vacío lo cierran y
Ctrl+Shift+C abre o cierra el Server.
"""
import threading
import time

from PySide6.QtCore import QEasingCurve, QPointF, QRectF, Qt, QTimer, Signal
from PySide6.QtGui import QColor, QFontMetrics, QPainter
from PySide6.QtWidgets import QWidget

from kyora.ui import desk_models, fonts, hud
from kyora.ui.anim import Tween

PHONE_DEVICE = "movil"
SPIN_MS = 50  # 20 fotogramas por segundo: el giro es lento, no hace falta más
PRESENCE_MS = 30_000
AWAKE_EVERY = 1.0  # cada cuántos segundos se vuelve a preguntar si el escritorio se ve
FADE_MS = 220
CAPTIONS = {"pc": ("PC // ARCHIVOS", "DIR-01"), "server": ("SERVER // SUPABASE", "SRV-01"),
            "tree": ("NAVIDAD // CALENDARIO", "CAL-06")}
SUPABASE = {
    "online": ("En línea", "holo"),
    "connecting": ("Conectando…", "dim"),
    "offline": ("Sin conexión", "warn"),
    "unconfigured": ("Sin configurar", "warn"),
    "auth_error": ("No se pudo entrar", "warn"),
}


# ---------------------------------------------------------------- el estado

def age_text(seconds):
    """«hace 3 min», «hace 2 h», «hace 4 días» (o «ahora»)."""
    seconds = max(int(seconds or 0), 0)
    if seconds < 60:
        return "ahora"
    if seconds < 3600:
        return f"hace {seconds // 60} min"
    if seconds < 86400:
        return f"hace {seconds // 3600} h"
    days = seconds // 86400
    return f"hace {days} día{'s' if days != 1 else ''}"


def phone_entry(result):
    """La fila del cel en lo que devolvió `chat.devices`, o None."""
    if not result or not result.get("ok"):
        return None
    rows = result.get("data") or []
    return next((row for row in rows if (row or {}).get("device") == PHONE_DEVICE), None)


def phone_text(result):
    """(texto, tono) del cel: «En línea · 80 %», «Visto hace 3 h», «Sin datos»…"""
    if result is None:
        return "Buscando…", "dim"
    if not result.get("ok"):
        code = (result.get("error") or {}).get("code")
        return ("Falta puente.sql", "warn") if code == "no_bridge" else ("Sin datos", "dim")
    row = phone_entry(result)
    if row is None:
        return "Sin datos", "dim"
    info = row.get("info") or {}
    extra = f" · {info['battery']} %" if isinstance(info.get("battery"), (int, float)) else ""
    if row.get("online"):
        return f"En línea{extra}", "holo"
    return f"Visto {age_text(row.get('age_seconds'))}", "dim"


def supabase_text(state):
    """(texto, tono) de la conexión con Supabase."""
    return SUPABASE.get(state or "connecting", SUPABASE["connecting"])


def server_online(state):
    """Los LED del servidor: True en línea, False con un problema, None mientras conecta."""
    if state == "online":
        return True
    return None if state in (None, "", "connecting") else False


# ---------------------------------------------------------------- la capa

class DeskScene(QWidget):
    shown_changed = Signal(bool)
    picked = Signal(str)  # clic en un modelo: "tree", "pc" o "server"
    changed = Signal(str)  # el panel abierto ("" ninguno)
    _presence_ready = Signal(object)  # lo que devolvió `chat.devices` (llega de un hilo)

    def __init__(self, theme, parent, call, files=None, server=None, open_calendar=lambda: None,
                 awake=lambda: True, run=None):
        """`call(acción, **datos)`: el núcleo; `files` y `server`: los paneles que abre (el de carpetas y el Server);
        `awake()`: ¿se ve el escritorio? (si no, el árbol no gira); `run(job)`: dónde va lo que usa la red (un hilo; las
        pruebas lo hacen al momento)."""
        super().__init__(parent)
        self.setMouseTracking(True)
        self.theme, self._call, self._awake = theme, call, awake
        self._run = run or (lambda job: threading.Thread(target=job, daemon=True, name="kyora-desk").start())
        self.panels = {"files": files, "server": server}
        self.open_calendar = open_calendar
        self.shown = True
        self.current = ""  # el panel abierto ("" ninguno)
        self.yaw = 0.0
        self.tree_opacity = 1.0
        self.hover = ""
        self._pressed = ""
        self.state = "connecting"  # la conexión con Supabase (llega con los eventos del Server)
        self.presence = None  # lo último que se supo del cel (None: aún no se preguntó)
        self._plan = None
        self._awake_at, self._awake_seen = -AWAKE_EVERY, True
        self._presence_ready.connect(self.set_presence)
        self._fade = Tween(self, self._set_tree_opacity, frame_ms=16)
        self._spin = QTimer(self)
        self._spin.setInterval(SPIN_MS)
        self._spin.timeout.connect(self.spin)
        self._spin.start()
        self._poll = QTimer(self)
        self._poll.setInterval(PRESENCE_MS)
        self._poll.timeout.connect(self.refresh_presence)
        self._poll.start()
        for name, panel in self.panels.items():
            if panel is not None:
                panel.back.connect(lambda name=name: self._closed_by_panel(name))

    # ---------- sitio ----------

    def plan(self):
        size = (self.width(), self.height())
        if self._plan is None or self._plan[0] != size:
            self._plan = (size, desk_models.desk_layout(*size, self.theme))
        return self._plan[1]

    def resizeEvent(self, event):
        self._plan = None
        super().resizeEvent(event)

    def server_source(self):
        """De dónde salen los módulos al abrir el Server: el servidor pequeño."""
        return QRectF(self.plan().server)

    def pick(self, pos):
        """El modelo bajo `pos` ("tree", "pc", "server") o ""."""
        pos = QPointF(pos)
        plan = self.plan()
        if self._hull("pc").containsPoint(pos, Qt.OddEvenFill) or plan.pc_caption.contains(pos):
            return "pc"
        if (self._hull("server").containsPoint(pos, Qt.OddEvenFill) or plan.server_caption.contains(pos)
                or plan.status.contains(pos)):
            return "server"
        if not self.current and self.tree_opacity > 0.5 and self._tree_box().contains(pos):
            return "tree"
        return ""

    def _hull(self, key):
        plan = self.plan()
        if key == "pc":
            return desk_models.model_hull(desk_models.pc_parts(), plan.pc)
        return desk_models.model_hull(desk_models.server_parts(), plan.server)

    def _tree_box(self):
        """Lo que ocupa el árbol dentro de su columna (para tocarlo): el centro, sin los lados vacíos."""
        left = self.plan().left
        scale, origin = desk_models.tree_fit(left)
        half = 1.8 * scale
        return QRectF(origin.x() - half, left.top(), 2 * half, left.height())

    # ---------- el giro del árbol ----------

    def awake(self):
        """¿Se ve el escritorio? Se pregunta como mucho una vez por segundo."""
        now = time.monotonic()
        if now - self._awake_at >= AWAKE_EVERY:
            self._awake_at = now
            try:
                self._awake_seen = bool(self._awake())
            except Exception:  # noqa: BLE001 - si no se sabe, que gire
                self._awake_seen = True
        return self._awake_seen

    def spinning(self):
        return self.isVisible() and self.tree_opacity > 0.01 and self.awake()

    def spin(self):
        """Un paso del giro (lo llama el temporizador): solo si alguien lo ve, y solo se repinta el árbol."""
        if not self.spinning():
            return False
        self.yaw = (self.yaw + desk_models.SPIN_STEP) % 360.0
        self.update(self.plan().left.toAlignedRect())
        return True

    def _set_tree_opacity(self, value):
        self.tree_opacity = float(value)
        self.update(self.plan().left.toAlignedRect())

    def _fade_tree(self, visible):
        self._fade.start(self.tree_opacity, 1.0 if visible else 0.0, FADE_MS, QEasingCurve.OutCubic)

    # ---------- los paneles ----------

    def open(self, name):
        """Abre el panel `name` ("files" o "server"); si ya estaba abierto, lo cierra. Solo uno a la vez."""
        panel = self.panels.get(name)
        if panel is None:
            return
        if self.current == name:
            self.close()
            return
        if self.current:
            self._hide_panel(self.current)
        self.current = name
        if name == "server":
            panel.set_source(self.server_source())
            panel.set_shown(True, remember=False)
        else:
            panel.open()
        self._fade_tree(False)
        self.changed.emit(name)

    def close(self):
        """Cierra el panel abierto (True si había uno) y el árbol vuelve."""
        if not self.current:
            return False
        name, self.current = self.current, ""
        self._hide_panel(name)
        self._fade_tree(True)
        self.changed.emit("")
        return True

    def toggle(self, name="server"):
        self.open(name)

    def _hide_panel(self, name):
        panel = self.panels[name]
        if name == "server":
            panel.set_shown(False, remember=False)
        else:
            panel.close()

    def _closed_by_panel(self, name):
        """El panel se cerró solo (su ✕ o Esc)."""
        if self.current == name:
            self.close()

    def clear_selection(self):
        """Un clic en vacío: quita lo elegido en el panel abierto o, si no había nada, lo cierra."""
        panel = self.panels.get(self.current)
        if panel is not None and panel.clear_selection():
            return True
        return self.close()

    # ---------- el estado de Supabase y del cel ----------

    def on_event(self, event):
        if event.get("kind") == "connection":
            self.state = event.get("state") or self.state
            self._repaint_status()

    def load_state(self):
        """La conexión de ahora (sin red: lo que sabe el servicio)."""
        result = self._call("chat.history", limit=1)
        if result.get("ok") and result.get("data"):
            self.state = result["data"].get("state") or self.state
            self._repaint_status()

    def refresh_presence(self):
        if self.isVisible():
            self._run(lambda: self._presence_ready.emit(self._call("chat.devices")))

    def set_presence(self, result):
        self.presence = result
        self._repaint_status()

    def _repaint_status(self):
        plan = self.plan()
        self.update(plan.status.united(plan.server).united(plan.server_caption).toAlignedRect().adjusted(-4, -4, 4, 4))

    def showEvent(self, event):
        super().showEvent(event)
        self.refresh_presence()

    # ---------- lo que le pide el escritorio ----------

    def handle_key(self, _event):
        return False  # las teclas son de los paneles

    def paint_shade(self, _p, _screen):
        pass  # el fondo HUD ya es oscuro

    def set_shown(self, shown):
        if shown != self.shown:
            self.shown = shown
            self.setVisible(shown)
            self.shown_changed.emit(shown)

    def retheme(self, theme):
        self.theme = theme
        self._plan = None
        self.update()

    # ---------- ratón ----------

    def _set_hover(self, key):
        if key == self.hover:
            return
        self.hover = key
        self.setCursor(Qt.PointingHandCursor if key else Qt.ArrowCursor)
        self.update()

    def mouseMoveEvent(self, event):
        self._set_hover(self.pick(event.position()))
        event.ignore()

    def leaveEvent(self, _):
        self._set_hover("")

    def mousePressEvent(self, event):
        self._pressed = self.pick(event.position()) if event.button() == Qt.LeftButton else ""
        if not self._pressed:
            event.ignore()  # un clic en vacío es del escritorio

    def mouseReleaseEvent(self, event):
        pressed, self._pressed = self._pressed, ""
        if pressed and self.pick(event.position()) == pressed:
            self.choose(pressed)
        elif not pressed:
            event.ignore()

    def mouseDoubleClickEvent(self, event):
        self._pressed = ""
        if not self.pick(event.position()):
            event.ignore()

    def choose(self, key):
        """Lo que hace un clic en un modelo."""
        self.picked.emit(key)
        if key == "pc":
            self.open("files")
        elif key == "server":
            self.open("server")
        elif key == "tree":
            self.open_calendar()

    # ---------- pintura ----------

    def paintEvent(self, event):
        t = self.theme
        p = QPainter(self)
        p.setRenderHint(QPainter.Antialiasing)
        p.setRenderHint(QPainter.TextAntialiasing)
        plan = self.plan()
        area = QRectF(event.rect())
        if area.intersects(plan.left) and self.tree_opacity > 0.01:
            desk_models.paint_tree(p, plan.left, self.yaw, t, self.tree_opacity)
            if self.hover == "tree":
                box = self._tree_box()
                hud.paint_caption(p, QRectF(box.left(), plan.left.bottom() - 30, box.width(), 30),
                                  *CAPTIONS["tree"], t, lit=True)
        if area.intersects(plan.pc.united(plan.pc_caption)):
            lit = self.hover == "pc" or self.current == "files"
            desk_models.paint_model(p, desk_models.pc_parts(), plan.pc, t.holo, 1.25 if lit else 0.85)
            hud.paint_caption(p, plan.pc_caption, *CAPTIONS["pc"], t, lit=lit)
        if area.intersects(plan.server.united(plan.server_caption).united(plan.status)):
            lit = self.hover == "server" or self.current == "server"
            desk_models.paint_model(p, desk_models.server_parts(server_online(self.state)), plan.server, t.holo,
                                    1.25 if lit else 0.85)
            hud.paint_caption(p, plan.server_caption, *CAPTIONS["server"], t, lit=lit)
            self._paint_status(p, plan.status)
        p.end()

    def _paint_status(self, p, rect):
        """El estado, a la izquierda del servidor: una línea arriba con sus cuadritos y, debajo, Supabase y el cel con
        su LED."""
        t = self.theme
        accent = QColor(t.gold)
        p.save()
        p.setRenderHint(QPainter.Antialiasing, False)
        p.fillRect(QRectF(rect.left() + 40, rect.top(), rect.width() - 40, 1), hud.tint(accent, 90))
        for i in range(3):
            p.fillRect(QRectF(rect.left() + 40 + i * 8, rect.top() - 1, 5, 3), hud.tint(accent, 200 - i * 60))
        rows = (("SUPABASE", supabase_text(self.state)), ("CEL", phone_text(self.presence)))
        label, bold = fonts.label(t), fonts.label(t, bold=True)
        for i, (name, (text, tone)) in enumerate(rows):
            y = rect.top() + 8 + i * 22
            color = QColor({"warn": t.warn, "holo": t.gold}.get(tone, t.dim))
            row = QRectF(rect.left(), y, rect.width(), 18)
            value = fonts.upper(text)
            value_w = QFontMetrics(label).horizontalAdvance(value)
            p.setFont(label)
            p.setPen(color)
            p.drawText(row, Qt.AlignRight | Qt.AlignVCenter, value)
            p.setFont(bold)
            p.setPen(QColor(t.ink))
            name_w = QFontMetrics(bold).horizontalAdvance(name)
            p.drawText(QRectF(row.right() - value_w - 12 - name_w, y, name_w, 18), Qt.AlignVCenter, name)
            led = QRectF(row.right() - value_w - 12 - name_w - 14, y + 6, 7, 7)
            p.fillRect(led, color)
            if tone == "holo":  # en línea: un halo
                p.fillRect(led.adjusted(-2, -2, 2, 2), hud.tint(color, 50))
        p.restore()
