"""El escritorio (ver Docs/DISEÑO.md, «La torre»): una capa del propio fondo, que nunca queda encima de las ventanas, y en ella
**solo la torre** (desk_model.py), con la que se interactúa. Cada nivel es una función de Kyora (desk_levels_data.py):

1. **La torre**, abajo a la izquierda: con el cursor encima un nivel se enciende (y dice qué es); un clic lo abre.
2. **Un nivel abierto**: la pantalla se divide (desk_models.split_layout, desk_levels.py). El nivel «se agarra» de la torre y
   pasa a ser la pieza principal del panel grande de la izquierda; debajo van sus tarjetas y a la derecha el detalle de la
   elegida. Arriba a la derecha queda la torre en miniatura (un clic en otro nivel cambia a él) y la ✕. Esc, la ✕ o un clic
   en vacío vuelven a la torre. En el nivel de almacenamiento el detalle de sus tarjetas lo ponen el Server (server_view.py) y
   las carpetas (files_panel.py), que son capas propias colocadas justo encima del panel de detalle.

Solo se mueve la torre y el nivel abierto, y solo mientras alguien ve el escritorio (`awake()`).
"""
import logging
import threading
import time

from PySide6.QtCore import QEasingCurve, QPointF, QRectF, Qt, QTimer, Signal
from PySide6.QtGui import QColor, QFontMetrics, QPainter, QPen
from PySide6.QtWidgets import QWidget

from kyora.chat.categories import summary
from kyora.ui import desk_levels, desk_model, desk_models, fonts, glass, glyphs, hud
from kyora.ui import desk_levels_data as data
from kyora.ui.anim import Tween
from kyora.ui.desk_text import supabase_text
from kyora.ui.server_view import local_paths

log = logging.getLogger(__name__)
PRESENCE_MS = 30_000
AWAKE_EVERY = 1.0  # cada cuántos segundos se vuelve a preguntar si el escritorio se ve
OPEN_MS, CLOSE_MS, SWAP_MS = 460, 320, 240  # abrir un nivel, volver a la torre y cambiar de un nivel a otro
PANELS_AT = 0.45  # a partir de qué punto del viaje salen los paneles (el nivel llega antes que ellos)
STATUS_MS = 6000  # lo que se queda un aviso en el pie
PANEL_OF = {"images": "server", "audio": "server", "video": "server", "docs": "server", "folders": "files"}
TABBED = (2,)  # los niveles cuyas tarjetas son textos en la esquina del panel grande (el resto, una lista debajo)


class DeskScene(QWidget):
    shown_changed = Signal(bool)
    changed = Signal(int)  # el nivel abierto (-1: ninguno, se ve la torre)
    section_changed = Signal(str, bool)  # una sección que se encendió o se apagó
    _presence_ready = Signal(object)  # lo que devolvió `chat.devices` (llega de un hilo)
    _claude_ready = Signal(object)  # lo que devolvió `claude.projects`

    def __init__(self, theme, parent, call, files=None, server=None, act=lambda key: None, awake=lambda: True, run=None,
                 clock=time.monotonic):
        """`call(acción, **datos)`: el núcleo; `files` y `server`: los paneles que van en el detalle del nivel de
        almacenamiento; `act(clave)`: lo que hacen los botones del detalle («open:music», «action:wifi»…); `awake()`: ¿se ve
        el escritorio? (si no, nada se mueve); `run(job)`: dónde va lo que usa la red (un hilo; las pruebas lo hacen al
        momento); `clock()`: los segundos del latido (las pruebas lo fijan)."""
        super().__init__(parent)
        self.setMouseTracking(True)
        self.setAcceptDrops(True)
        self.theme, self._call, self._act, self._awake, self._clock = theme, call, act, awake, clock
        self._run = run or (lambda job: threading.Thread(target=job, daemon=True, name="kyora-desk").start())
        self.panels = {"files": files, "server": server}
        if server is not None:
            server.category_changed.connect(self._follow_category)
        self.shown = True
        self.level = -1  # el nivel abierto (-1: la torre)
        self.cards = [0] * len(data.LEVELS)  # la tarjeta elegida de cada nivel
        self.progress = 0.0  # 0: la torre; 1: la pantalla dividida del todo
        self.swap = 1.0  # al cambiar de nivel, de 0 a 1: el nuevo aparece
        self.hover_level = -1  # en la torre: el nivel bajo el cursor
        self.hover = ""  # en la pantalla dividida: la zona bajo el cursor ("card:2", "toggle:music", "close", "tower:1"…)
        self.model, self.mini = desk_model.DeskModel(), desk_model.DeskModel(mini=True)
        self.facts = {"state": "connecting"}  # lo que sabe el escritorio de la PC y del móvil (ver set_fact)
        self.sections = {}  # {sección: encendida}; lo que no está, encendido
        self.status = ""  # el aviso del pie (si no, la conexión)
        self._closing = False
        self._dropping = False
        self._hits = []  # las zonas del detalle que responden al ratón
        self._pressed = ""
        self._start = clock()
        self._marked = 0.0  # desde cuándo está marcada la pieza de la tarjeta elegida
        self.now = 0.0  # el segundo del latido que se pinta
        self._awake_at, self._awake_seen = -AWAKE_EVERY, True
        self._presence_ready.connect(self.set_presence)
        self._claude_ready.connect(self.set_claude)
        self._fly = Tween(self, self._set_progress, self._flown, frame_ms=16)
        self._swap = Tween(self, self._set_swap, frame_ms=16)
        self._forget = QTimer(self)
        self._forget.setSingleShot(True)
        self._forget.timeout.connect(self._clear_status)
        self._pulse = QTimer(self)
        self._pulse.setInterval(max(1000 // max(theme.model_fps, 1), 16))
        self._pulse.setTimerType(Qt.PreciseTimer)  # para que el ventilador gire sin tirones
        self._pulse.timeout.connect(self.pulse)
        self._pulse.start()
        self._poll = QTimer(self)
        self._poll.setInterval(PRESENCE_MS)
        self._poll.timeout.connect(self.refresh_presence)
        self._poll.start()

    # ---------- sitio ----------

    def tower_plan(self):
        """Dónde va la torre cuando está sola."""
        return desk_model.model_plan(desk_models.model_area(self.width(), self.height(), self.theme))

    def layout(self):
        return desk_models.split_layout(self.width(), self.height(), self.level in TABBED)

    def hero_plan(self, level=None):
        """Dónde va el nivel (`level`, o el abierto) en el panel grande."""
        return desk_model.level_plan(self.layout().stage, self.level if level is None else level)

    def mini_plan(self):
        return desk_model.mini_plan(self.layout().tower)

    def card_rects(self, level=None):
        """Dónde está cada tarjeta del nivel: los textos de la esquina del panel grande o la lista de debajo."""
        level = self.level if level is None else level
        count = len(data.CARDS[level])
        if level in TABBED:
            return desk_models.tab_rects(self.layout().hero, count)
        return desk_models.card_rects(self.layout().cards, count)

    def _mark_now(self):
        """La pieza marcada se enciende desde ahora."""
        self._marked = self._clock() - self._start

    def card_key(self, level=None):
        level = self.level if level is None else level
        return data.card_key(level, self.cards[level])

    def embedded(self):
        """El panel propio que va en el detalle ahora ("server", "files" o ""): el de la tarjeta elegida del nivel de
        almacenamiento, si su sección está encendida."""
        if self.level != 2:
            return ""
        key = self.card_key()
        card = data.CARDS[2][data.card_index(2, key)]
        which = PANEL_OF.get(key, "")
        if which and self.panels.get(which) is not None and data.section_on(self.sections, card.section):
            return which
        return ""

    def resizeEvent(self, event):
        super().resizeEvent(event)
        self._place_panels()

    # ---------- lo que sabe ----------

    def set_fact(self, key, value):
        """Un dato nuevo (`devices`, `weather`, `now`, `playing`, `notes`, `roots`, `wifi`, `claude`…): se repinta."""
        if self.facts.get(key) == value:
            return
        self.facts[key] = value
        self._repaint()

    def set_sections(self, sections):
        """Las secciones encendidas y apagadas ({clave: bool}; lo que falta, encendido)."""
        self.sections = {str(k): bool(v) for k, v in (sections or {}).items()}
        self._place_panels()
        self._repaint()

    def facts_view(self):
        """Los datos de las tarjetas: lo que llegó más lo que ya sabe el Server (cuántos archivos de cada tipo)."""
        facts = dict(self.facts)
        facts["claude"] = {"projects": facts.get("claude_projects"), "control": data.section_on(self.sections, "control")}
        server = self.panels.get("server")
        if server is not None:
            facts["summary"] = summary(server.mine())
        return facts

    def on_event(self, event):
        kind = event.get("kind")
        if kind == "connection":
            self.set_fact("state", event.get("state") or self.facts.get("state"))
        elif kind == "usage":
            self.set_fact("usage", (event.get("bytes") or 0, event.get("limit") or 0))
        self._repaint()

    def load_state(self):
        """La conexión de ahora (sin red: lo que sabe el servicio) y las secciones encendidas."""
        result = self._call("chat.history", limit=1)
        if result.get("ok") and result.get("data"):
            info = result["data"]
            self.set_fact("state", info.get("state") or self.facts.get("state"))
            if info.get("limit"):
                self.set_fact("usage", (info.get("usage") or 0, info["limit"]))
        sections = self._call("config.sections")
        if sections.get("ok") and isinstance(sections.get("data"), dict):
            self.set_sections(sections["data"])

    def load_counts(self):
        """Cuántas notas y carpetas hay y lo guardado en el Server (todo local y rápido)."""
        notes = self._call("notes.list")
        if notes.get("ok") and isinstance(notes.get("data"), list):
            self.set_fact("notes", len(notes["data"]))
        roots = self._call("files.roots")
        if roots.get("ok") and isinstance(roots.get("data"), dict):
            self.set_fact("roots", len(roots["data"].get("roots") or []))
        server = self.panels.get("server")
        if server is not None and not server.shown:
            server.refresh_data()

    def refresh_presence(self):
        if self.isVisible():
            def job():
                self._presence_ready.emit(self._call("chat.devices"))
                self._claude_ready.emit(self._call("claude.projects"))

            self._run(job)

    def set_presence(self, result):
        self.set_fact("presence", result)

    def set_claude(self, result):
        """Los proyectos de Claude Code que se ven desde el móvil (lo que devolvió `claude.projects`)."""
        info = (result or {}).get("data") if (result or {}).get("ok") else None
        self.set_fact("claude_projects", (info or {}).get("projects"))

    def showEvent(self, event):
        super().showEvent(event)
        self.refresh_presence()
        self.load_counts()

    def say(self, text):
        """Un aviso en el pie (se va solo)."""
        self.status = text
        self._forget.start(STATUS_MS)
        self._repaint()

    def _clear_status(self):
        self.status = ""
        self._repaint()

    def _repaint(self):
        if self.level >= 0:
            self.update(self.layout().area.toAlignedRect())

    # ---------- lo que se mueve ----------

    def awake(self):
        """¿Se ve el escritorio? Se pregunta como mucho una vez por segundo."""
        now = time.monotonic()
        if now - self._awake_at >= AWAKE_EVERY:
            self._awake_at = now
            try:
                self._awake_seen = bool(self._awake())
            except Exception:  # noqa: BLE001 - si no se sabe, que se mueva
                self._awake_seen = True
        return self._awake_seen

    def animating(self):
        return self.isVisible() and self.awake()

    def pulse(self):
        """Un latido (lo llama el temporizador): solo si alguien lo ve, y solo se repinta lo que se mueve."""
        if not self.animating():
            return False
        self.now = self._clock() - self._start
        if self._fly.running():
            return True  # el viaje ya repinta
        if self.level < 0:
            self.update(self.tower_plan().area.toAlignedRect().adjusted(-4, -4, 4, 4))
        else:
            self.update(self.layout().stage.toAlignedRect().adjusted(-4, -4, 4, 4))
        return True

    # ---------- abrir y cerrar ----------

    def open_level(self, level, card=None):
        """Abre el nivel `level` (0 el de abajo); con `card` (su clave), con esa tarjeta elegida. Si ya hay otro abierto,
        cambia a él."""
        if not 0 <= level < len(data.LEVELS):
            return
        if card is not None:
            self.cards[level] = data.card_index(level, card)
        if self.level == level and not self._closing:
            self._place_panels()
            self.update()
            return
        was_open = self.level >= 0 and not self._closing
        self.level, self._closing = level, False
        self._mark_now()
        self.hover_level, self.hover, self._pressed = -1, "", ""
        self.setCursor(Qt.ArrowCursor)
        self._place_panels()
        if was_open:
            self.swap = 0.0
            self._swap.start(0.0, 1.0, SWAP_MS, QEasingCurve.OutCubic)
        else:
            self.swap = 1.0
            self._fly.start(self.progress, 1.0, OPEN_MS, QEasingCurve.InOutCubic)
        self.changed.emit(level)

    def close_level(self):
        """Vuelve a la torre (True si había un nivel abierto)."""
        if self.level < 0 or self._closing:
            return False
        self._closing = True
        self._place_panels()
        self._fly.start(self.progress, 0.0, CLOSE_MS, QEasingCurve.InOutCubic)
        self.changed.emit(-1)
        return True

    def toggle(self, level=2, card=None):
        """El atajo de un nivel: lo abre, o lo cierra si ya estaba abierto."""
        if self.level == level and not self._closing:
            self.close_level()
        else:
            self.open_level(level, card)

    def select_card(self, index):
        if self.level < 0:
            return
        index = max(0, min(index, len(data.CARDS[self.level]) - 1))
        if index != self.cards[self.level]:
            self.cards[self.level] = index
            self._mark_now()
            self._place_panels()
            self.update(self.layout().area.toAlignedRect())

    def _follow_category(self, key):
        """El Server pasó a otra categoría (al mandar un archivo): la tarjeta la sigue."""
        if self.level == 2 and key in {card.key for card in data.CARDS[2]}:
            self.select_card(data.card_index(2, key))

    def _set_progress(self, value):
        self.progress = float(value)
        self._place_panels()
        self.update()

    def _flown(self):
        if self._closing and self.progress <= 0.0:
            self.level, self._closing = -1, False
        self._place_panels()
        self.update()

    def _set_swap(self, value):
        self.swap = float(value)
        self.update(self.layout().stage.toAlignedRect())

    def _place_panels(self):
        """El Server o las carpetas, en el detalle si les toca (con el nivel ya casi en su sitio); el otro, escondido."""
        which = self.embedded() if self.level >= 0 and not self._closing and self.progress >= PANELS_AT else ""
        layout = self.layout()
        for name, panel in self.panels.items():
            if panel is None:
                continue
            if name == "server":  # el Server ocupa el detalle y, debajo del panel grande, la lista de archivos
                panel.set_embedded(layout.detail if name == which else None, layout.cards)
            else:
                panel.set_embedded(layout.detail if name == which else None)
            if name == which == "server":
                panel.choose_category(self.card_key())

    # ---------- las teclas y los clics en vacío ----------

    def handle_key(self, event):
        """Las teclas del escritorio: 1 a 4 abren un nivel; con uno abierto, ↑↓←→ y Tab cambian de tarjeta y Esc vuelve."""
        key = event.key()
        if self.level < 0:
            if Qt.Key_1 <= key <= Qt.Key_4:
                self.open_level(key - Qt.Key_1)
                return True
            return False
        if key == Qt.Key_Escape:
            self.close_level()
        elif key in (Qt.Key_Up, Qt.Key_Left, Qt.Key_Backtab):
            self.select_card(self.cards[self.level] - 1)
        elif key in (Qt.Key_Down, Qt.Key_Right, Qt.Key_Tab):
            self.select_card(self.cards[self.level] + 1)
        else:
            return False
        return True

    def clear_selection(self):
        """Un clic en vacío: quita lo elegido en el panel propio o, si no había nada, vuelve a la torre."""
        panel = self.panels.get(self.embedded())
        if panel is not None and panel.clear_selection():
            return True
        return self.close_level()

    def paint_shade(self, _p, _screen):
        pass  # el fondo HUD ya es oscuro

    def set_shown(self, shown):
        if shown != self.shown:
            self.shown = shown
            self.setVisible(shown)
            self.shown_changed.emit(shown)

    def retheme(self, theme):
        self.theme = theme
        self.update()

    # ---------- el detalle: lo que pasa al pulsar ----------

    def activate(self, key):
        """Una zona del detalle: un interruptor de sección o un botón (abrir una página, un acceso del equipo)."""
        kind, _, name = key.partition(":")
        if kind == "toggle":
            self.set_section(name, not data.section_on(self.sections, name))
        else:
            self._act(key)

    def set_section(self, name, on):
        """Enciende o apaga una sección de Kyora (se guarda en config.json)."""
        result = self._call("config.set_section", key=name, on=bool(on))
        if result.get("ok"):
            self.sections[name] = bool(on)
            self.say(f"{data.SECTION_NAMES.get(name, name)}: {'encendida' if on else 'apagada'}")
            self.section_changed.emit(name, bool(on))
        else:
            self.say((result.get("error") or {}).get("message") or "No se pudo cambiar")
        self._place_panels()
        self._repaint()

    # ---------- ratón ----------

    def _docked(self):
        return self.level >= 0 and self.progress >= 1.0 and not self._closing and not self._fly.running()

    def _inside(self, pos):
        layout, point = self.layout(), QPointF(pos)
        return any(r.contains(point) for r in (layout.hero, layout.cards, layout.detail, layout.tower, layout.close))

    def _zone(self, pos):
        """La zona de la pantalla dividida bajo `pos`: "close", "tower:N", "card:N", la del detalle ("toggle:…", "open:…",
        "action:…") o ""."""
        layout, point = self.layout(), QPointF(pos)
        if layout.close.contains(point):
            return "close"
        if layout.tower.contains(point):
            level = desk_model.level_at(self.mini_plan(), point)
            return f"tower:{level}" if level >= 0 else ""
        for i, rect in enumerate(self.card_rects()):
            if rect.contains(point):
                return f"card:{i}"
        return desk_levels.hit_at(self._hits, point)

    def mouseMoveEvent(self, event):
        pos = event.position()
        if self.level < 0:
            level = desk_model.level_at(self.tower_plan(), pos)
            if level != self.hover_level:
                self.hover_level = level
                self.setCursor(Qt.PointingHandCursor if level >= 0 else Qt.ArrowCursor)
                self.update(self.tower_plan().area.toAlignedRect().adjusted(-4, -4, 420, 4))
            event.accept() if level >= 0 else event.ignore()
            return
        if not self._docked():
            event.accept()
            return
        zone = self._zone(pos)
        if zone != self.hover:
            self.hover = zone
            self.setCursor(Qt.PointingHandCursor if zone else Qt.ArrowCursor)
            self.update(self.layout().area.toAlignedRect())
        event.accept() if self._inside(pos) else event.ignore()

    def leaveEvent(self, _):
        if self.hover_level >= 0 or self.hover:
            self.hover_level, self.hover = -1, ""
            self.update()

    def mousePressEvent(self, event):
        pos = event.position()
        pressed = ""
        if event.button() == Qt.LeftButton:
            if self.level < 0:
                level = desk_model.level_at(self.tower_plan(), pos)
                pressed = f"level:{level}" if level >= 0 else ""
            elif self._docked():
                pressed = self._zone(pos)
        self._pressed = pressed
        if not pressed and not (self.level >= 0 and self._inside(pos)):
            event.ignore()  # un clic en vacío es del escritorio

    def mouseReleaseEvent(self, event):
        pressed, self._pressed = self._pressed, ""
        pos = event.position()
        if not pressed:
            if not (self.level >= 0 and self._inside(pos)):
                event.ignore()
            return
        kind, _, name = pressed.partition(":")
        if kind == "level":
            if desk_model.level_at(self.tower_plan(), pos) == int(name):
                self.open_level(int(name))
        elif self._zone(pos) == pressed:
            if kind == "close":
                self.close_level()
            elif kind == "tower":
                self.open_level(int(name))
            elif kind == "card":
                self.select_card(int(name))
            else:
                self.activate(pressed)

    def mouseDoubleClickEvent(self, event):
        self._pressed = ""
        pos = event.position()
        over = desk_model.level_at(self.tower_plan(), pos) >= 0 if self.level < 0 else self._inside(pos)
        if not over:
            event.ignore()

    # ---------- soltar archivos sobre el nivel de almacenamiento ----------

    def _drop_here(self, pos):
        return self.embedded() == "server" and self._docked() and self.layout().hero.contains(QPointF(pos))

    def _set_dropping(self, on):
        if on != self._dropping:
            self._dropping = on
            self.update(self.layout().hero.toAlignedRect().adjusted(-4, -4, 4, 4))

    def dragEnterEvent(self, event):
        if event.mimeData().hasUrls() and self._drop_here(event.position()):
            event.acceptProposedAction()
            self._set_dropping(True)
        else:
            event.ignore()

    def dragMoveEvent(self, event):
        here = event.mimeData().hasUrls() and self._drop_here(event.position())
        self._set_dropping(here)
        event.acceptProposedAction() if here else event.ignore()

    def dragLeaveEvent(self, _):
        self._set_dropping(False)

    def dropEvent(self, event):
        self._set_dropping(False)
        paths = local_paths(event.mimeData())
        if paths and self._drop_here(event.position()):
            event.acceptProposedAction()
            self.panels["server"].send(paths)
        else:
            event.ignore()

    # ---------- pintura ----------

    def paintEvent(self, event):
        t = self.theme
        p = QPainter(self)
        p.setRenderHint(QPainter.Antialiasing)
        p.setRenderHint(QPainter.TextAntialiasing)
        dpr, e = self.devicePixelRatioF(), self.progress
        if e < 1.0:
            plan = self.tower_plan()
            lit = self.hover_level if e <= 0.0 else -1
            self.model.paint(p, plan, t.holo, self.now, dpr, 1.0 - e, lit)
            if lit >= 0:
                self._paint_label(p, plan, lit)
        if e > 0.0 and self.level >= 0:
            self._paint_split(p, e, dpr)
        p.end()

    def _paint_label(self, p, plan, level):
        """Junto al nivel encendido: su código, su nombre y qué hay en él."""
        t, info = self.theme, data.LEVELS[level]
        rect = desk_model.level_path(plan, level).boundingRect()
        start = QPointF(rect.right() + 4, rect.center().y())
        end = QPointF(rect.right() + 34, rect.center().y())
        p.save()
        p.setPen(QPen(QColor(t.gold_line), 1))
        p.drawLine(start, end)
        p.setPen(Qt.NoPen)
        p.setBrush(QColor(t.gold))
        p.drawEllipse(start, 2.5, 2.5)
        hud.paint_tag(p, QRectF(end.x() + 8, end.y() - 32, 0, 17), info.code, t, fill=t.gold)
        p.setFont(fonts.text(t, 18, bold=True))
        p.setPen(QColor(t.ink))
        p.drawText(QRectF(end.x() + 8, end.y() - 12, 360, 26), Qt.AlignLeft | Qt.AlignVCenter, info.title)
        font = fonts.text(t, 12)
        p.setFont(font)
        p.setPen(QColor(t.dim))
        text = QFontMetrics(font).elidedText(info.subtitle, Qt.ElideRight, 360)
        p.drawText(QRectF(end.x() + 8, end.y() + 14, 360, 18), Qt.AlignLeft | Qt.AlignVCenter, text)
        p.restore()

    def _paint_split(self, p, e, dpr):
        """La pantalla dividida con el avance `e` (0 a 1) del viaje: el nivel vuela de la torre al panel grande y, cuando va
        a medio camino, salen los paneles."""
        t, layout, level = self.theme, self.layout(), self.level
        share = max((e - PANELS_AT) / (1.0 - PANELS_AT), 0.0)
        plan, docked = self.hero_plan(), e >= 1.0 and not self._fly.running()
        p.save()
        p.setOpacity(share)
        desk_levels.paint_head(p, layout.head, t, level)
        key = self.card_key()
        card = data.CARDS[level][data.card_index(level, key)]
        sub = data.card_view(level, key, self.facts_view(), self.sections)[0]
        desk_levels.paint_hero(p, layout.hero, t, "" if level in TABBED else "Toca una tarjeta", f"{card.title} · {sub}")
        if self._dropping:
            self._paint_drop(p, layout.hero)
        p.restore()
        if docked:
            p.save()
            p.setOpacity(self.swap)
            self.model.paint_level(p, plan, level, t.holo, self.now, dpr, 1.0, moving=True, mark=key, warm=t.warm,
                                   since=self._marked)
            p.restore()
        else:
            self.model.paint_level_flying(p, plan, level, t.holo, dpr, min(0.35 + e * 0.65, 1.0), self.tower_plan(), e)
        if share <= 0.0:
            return
        p.save()
        p.setOpacity(share)
        facts = self.facts_view()
        hover_card = int(self.hover[5:]) if self.hover.startswith("card:") else -1
        if level in TABBED:
            desk_levels.paint_tabs(p, self.card_rects(), t, level, self.cards[level], hover_card)
            if docked:
                anchor = desk_model.mark_anchor(plan, level, key)
                desk_levels.paint_callout(p, layout.hero, t, anchor, card.title)
            if self.embedded() != "server":  # la lista de archivos de debajo la pinta el Server; si no, una nota
                desk_levels.paint_note(p, layout.cards, t, *self._list_note(key, facts))
        else:
            views = [data.card_view(level, c.key, facts, self.sections) for c in data.CARDS[level]]
            desk_levels.paint_cards(p, self.card_rects(), t, level, views, self.cards[level], hover_card)
            if docked:
                desk_levels.paint_callout(p, layout.hero, t, desk_model.mark_anchor(plan, level, key), card.title)
        if self.embedded():
            self._hits = []  # el detalle lo pinta su propio panel
        else:
            self._hits = desk_levels.paint_detail(p, layout.detail, t, level, key, facts, self.sections, self.hover)
        desk_levels.paint_foot(p, layout.foot, t, self.status or self._connection_line(), "Esc · volver a la torre")
        self._paint_close(p, layout.close)
        over = int(self.hover[6:]) if self.hover.startswith("tower:") else level
        self.mini.paint(p, self.mini_plan(), t.holo, self.now, dpr, 1.0, over)
        p.restore()

    def _list_note(self, key, facts):
        """(título, texto) de la caja de debajo del panel grande cuando no hay lista de archivos."""
        card = data.CARDS[self.level][data.card_index(self.level, key)]
        if card.section and not data.section_on(self.sections, card.section):
            return card.title, "Apagada en Configuración."
        roots = facts.get("roots")
        count = "" if roots is None else f"{roots} carpetas y unidades. "
        return card.title, f"{count}Ábrelas en el panel de la derecha: doble clic en una carpeta para entrar."

    def _paint_drop(self, p, rect):
        t = self.theme
        area = QRectF(rect).adjusted(4, 4, -4, -4)
        p.fillRect(area, hud.tint(t.gold, 20))
        p.setBrush(Qt.NoBrush)
        p.setPen(QPen(QColor(t.gold), 1, Qt.DashLine))
        p.drawRect(area)

    def _paint_close(self, p, rect):
        t = self.theme
        over = self.hover == "close"
        if over:
            glass.paint_box(p, rect, t, hover=True)
        p.save()
        p.setPen(glyphs.pen(QColor(t.ink if over else t.dim), 1.4))
        glyphs.cross(p, rect.adjusted(8, 8, -8, -8))
        p.restore()

    def _connection_line(self):
        state, _tone = supabase_text(self.facts.get("state"))
        return f"Server · {state}"
