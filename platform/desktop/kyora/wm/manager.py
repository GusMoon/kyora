"""Gestor de ventanas de Kyora: ventanas libres en escritorios virtuales.

Las ventanas se manejan como en Windows: se mueven, se redimensionan, se maximizan (también arrastrándolas arriba) y
se minimizan con el ratón, con Win+flechas o con los atajos de Kyora (maximizar, minimizar, cerrar, pasar a otra). Kyora
nunca las coloca. No hay límite de ventanas ni ventanas en espera. Cada escritorio tiene las suyas: al cambiar se ocultan las de uno y se muestran las del otro, cada una como estaba (su sitio, maximizada
o minimizada).

No conoce Win32: habla con un objeto `system` (ver kyora/system/win32.py), lo que permite probarlo con un sistema
falso. Todo el estado vive bajo un único bloqueo.
"""
import threading
import time
from dataclasses import dataclass, field

from kyora.core.actions import ActionError
from kyora.core.layout import Rect, neighbor, slide_offset

MAX_THUMBNAILS = 12  # capturas de ventanas guardadas para el panel de ventanas (cada una ocupa MB: pocas)
THUMB_FRESH_SECONDS = 5.0  # una captura más reciente que esto se reutiliza al ocultar la ventana
SHOW_GRACE_SECONDS = 1.0  # tras mostrar una ventana no se la da por desaparecida enseguida
DIRECTIONS = ("left", "right", "up", "down")


@dataclass
class Desktop:
    name: str
    windows: list = field(default_factory=list)  # en el orden en que llegaron
    recent: list = field(default_factory=list)  # las mismas, la usada más recientemente primero
    last_focus: int = 0


class WindowManager:
    def __init__(self, system, config, notify=None, clock=time.monotonic):
        self.sys = system
        self.cfg = config
        self.notify = notify or (lambda: None)
        self.clock = clock
        self.lock = threading.RLock()
        self.desktops = [Desktop("1")]
        self.active = 0
        self._hidden = set()  # ventanas que ocultó Kyora; las que se ocultan solas no cuentan
        self._shown_at = {}
        self._thumb_at = {}  # hwnd -> cuándo se tomó su captura
        self._thumbs = {}  # hwnd -> (ancho, alto, bytes BGRX) de la última vez que se vio antes de ocultarse
        self._booting = False  # al arrancar, los cambios de escritorio no se animan

    # ---------- utilidades internas ----------

    def _current(self):
        return self.desktops[self.active]

    def _tracked(self):
        return {h for d in self.desktops for h in d.windows}

    def _area(self):
        """Pantalla donde viven las ventanas (menos los márgenes `insets` si los hay: sin marco son cero)."""
        a = self.sys.work_area()
        left, top, right, bottom = self.cfg.get("insets", (0, 0, 0, 0))
        return Rect(a.left + left, a.top + top, a.right - right, a.bottom - bottom)

    def _add(self, desktop, hwnd):
        if hwnd not in desktop.windows:
            desktop.windows.append(hwnd)
            desktop.recent.insert(0, hwnd)

    def _forget(self, desktop, hwnd):
        """Saca una ventana de un escritorio (sin tocar la ventana)."""
        for group in (desktop.windows, desktop.recent):
            if hwnd in group:
                group.remove(hwnd)

    def _used(self, desktop, hwnd):
        """`hwnd` acaba de usarse: es la última enfocada y la primera de las recientes."""
        desktop.last_focus = hwnd
        if desktop.recent[:1] != [hwnd] and hwnd in desktop.recent:
            desktop.recent.remove(hwnd)
            desktop.recent.insert(0, hwnd)

    def _on_screen(self, desktop):
        """Las ventanas que se ven en la pantalla: las no minimizadas."""
        return [h for h in desktop.windows if not self.sys.is_minimized(h)]

    def _by_recency(self, desktop):
        """Las ventanas del escritorio, la enfocada primero y luego por uso; las minimizadas, al final."""
        focused = self._focused()
        order = ([focused] if focused else []) + [h for h in desktop.recent if h != focused]
        return sorted(order, key=lambda h: bool(self.sys.is_minimized(h)))  # el orden se mantiene dentro de cada grupo

    def _focused(self):
        """La ventana que tiene el foco de verdad, si es una del escritorio actual; si no, 0. Los atajos de ventanas
        solo actúan sobre ella (nunca sobre otra «por aproximación»)."""
        cur = self._current()
        fg = self.sys.foreground()
        if fg in cur.windows and not self.sys.is_minimized(fg):
            self._used(cur, fg)
            return fg
        return 0

    def _signature(self):
        cur = self._current()
        return (
            self.active,
            tuple((d.name, tuple(d.windows)) for d in self.desktops),
            tuple(h for h in cur.windows if self.sys.is_minimized(h)),
        )

    def _apply(self):
        """Deja a la vista las ventanas del escritorio actual y oculta las de los demás, sin moverlas ni cambiar su
        estado. Se muestra antes de ocultar para que, al cambiar de escritorio, no se vea el fondo entre medias."""
        cur = self._current()
        for hwnd in cur.windows:
            if not self.sys.is_shown(hwnd):
                self._shown_at[hwnd] = self.clock()
                self.sys.show(hwnd)
            self._hidden.discard(hwnd)
        for i, desktop in enumerate(self.desktops):
            if i == self.active:
                continue
            for hwnd in desktop.windows:
                if self.sys.is_shown(hwnd):
                    self._remember(hwnd)  # la captura se toma mientras todavía se ve
                    self.sys.hide(hwnd)
                self._hidden.add(hwnd)
        flush = getattr(self.sys, "flush", None)
        if flush:
            flush()  # el registro de ventanas ocultas se guarda una vez por pasada

    def _remember(self, hwnd):
        """Guarda una captura de la ventana (para el panel de ventanas y los cambios de escritorio) si el sistema sabe."""
        capture = getattr(self.sys, "capture", None)
        now = self.clock()
        if hwnd in self._thumbs and now - self._thumb_at.get(hwnd, -1e9) < THUMB_FRESH_SECONDS:
            return  # PrintWindow cuesta decenas de ms por ventana: con una captura reciente no se repite
        shot = capture(hwnd) if capture and not self.sys.is_minimized(hwnd) else None
        if shot:
            self._thumbs.pop(hwnd, None)
            self._thumbs[hwnd] = shot
            self._thumb_at[hwnd] = now
            while len(self._thumbs) > MAX_THUMBNAILS:
                self._thumbs.pop(next(iter(self._thumbs)))

    def capture_visible(self):
        """Toma capturas de las ventanas a la vista (para el panel de ventanas)."""
        with self.lock:
            for hwnd in self._on_screen(self._current()):
                self._remember(hwnd)

    def thumbnail(self, hwnd):
        """Última captura de una ventana, o None."""
        with self.lock:
            return self._thumbs.get(hwnd)

    def _changed(self):
        self._apply()
        self.notify()

    # ---------- sincronización con Windows ----------

    def sync(self):
        """Reconcilia el estado con las ventanas reales (nuevas, cerradas, minimizadas)."""
        with self.lock:
            before = getattr(self, "_seen", None)
            now = self.clock()

            for desktop in self.desktops:
                for hwnd in [h for h in desktop.windows if not self.sys.is_alive(h)]:
                    self._forget(desktop, hwnd)
            tracked = self._tracked()
            self._hidden &= tracked
            self._thumbs = {h: s for h, s in self._thumbs.items() if h in tracked}

            cur = self._current()
            for hwnd in list(cur.windows):  # la que se oculta sola (a la bandeja…) deja de contar
                if hwnd in self._hidden or self.sys.is_minimized(hwnd) or self.sys.is_manageable(hwnd):
                    continue
                if now - self._shown_at.get(hwnd, -1e9) > SHOW_GRACE_SECONDS:
                    self._forget(cur, hwnd)

            tracked = self._tracked()
            border = getattr(self.sys, "borderless", None)
            for hwnd in self.sys.list_windows():
                if hwnd not in tracked:
                    self._add(cur, hwnd)
                    if border:
                        border(hwnd)  # el contorno lo ponen las escuadras de Kyora

            self._focused()
            self._apply()
            self._seen = self._signature()
            if self._seen != before:
                self.notify()

    def adopt_existing(self):
        self._booting = True
        try:
            self.sync()
        finally:
            self._booting = False

    def _card(self, hwnd, rect, visible):
        app, _title = self.sys.describe(hwnd)
        return {"hwnd": hwnd, "rect": (rect.left, rect.top, rect.right, rect.bottom), "visible": visible,
                "name": app, "exe": self.sys.exe_path(hwnd), "shot": self._thumbs.get(hwnd)}

    # ---------- foco ----------

    def focus_dir(self, dir):
        """Pasa el foco a la ventana que queda hacia ese lado de la enfocada."""
        self._check_direction(dir)
        with self.lock:
            cur = self._current()
            hwnd = self._focused()
            seen = self._on_screen(cur)
            if not hwnd or hwnd not in seen:
                return
            target = neighbor([self.sys.frame_rect(h) for h in seen], seen.index(hwnd), dir)
            if target is not None:
                self._used(cur, seen[target])
                self.sys.focus(seen[target])

    def focus_next(self):
        """Pasa el foco a la siguiente ventana a la vista (después de la última, vuelve a la primera)."""
        with self.lock:
            cur = self._current()
            order = self._on_screen(cur)
            if not order:
                return
            hwnd = self._focused()
            target = order[(order.index(hwnd) + 1) % len(order)] if hwnd in order else order[0]
            if target != hwnd:
                self._used(cur, target)
                self.sys.focus(target)

    def refocus(self):
        """Devuelve el foco a la última ventana usada (al cerrar la búsqueda)."""
        with self.lock:
            cur = self._current()
            seen = self._on_screen(cur)
            hwnd = cur.last_focus if cur.last_focus in seen else next((h for h in cur.recent if h in seen), 0)
            if hwnd:
                self.sys.focus(hwnd)

    # ---------- maximizar, minimizar y cerrar ----------

    def maximize_toggle(self):
        """La ventana enfocada pasa a ocupar toda la pantalla; otra vez, vuelve a su sitio."""
        with self.lock:
            hwnd = self._focused()
            if not hwnd:
                return
            if self.sys.is_maximized(hwnd):
                self.sys.restore(hwnd)
            else:
                self.sys.maximize(hwnd)
            self.sys.focus(hwnd)

    def minimize_focused(self):
        with self.lock:
            hwnd = self._focused()
            if hwnd:
                self._remember(hwnd)  # minimizada ya no se puede capturar
                self.sys.minimize(hwnd)
                self.notify()

    def close_focused(self):
        with self.lock:
            hwnd = self._focused()
            if hwnd:
                self.sys.close(hwnd)

    def close_window(self, hwnd):
        """Cierra una ventana concreta (por ejemplo desde el panel de ventanas)."""
        with self.lock:
            if hwnd not in self._tracked():
                raise ActionError("unknown_window", "Esa ventana ya no existe")
            self.sys.close(hwnd)

    def _desktop_of(self, hwnd):
        index = next((i for i, d in enumerate(self.desktops) if hwnd in d.windows), None)
        if index is None:
            raise ActionError("unknown_window", "Esa ventana ya no existe")
        return index

    def minimize_window(self, hwnd):
        """Minimiza una ventana concreta, esté en el escritorio que esté (el Control del móvil)."""
        with self.lock:
            self._desktop_of(hwnd)
            if not self.sys.is_minimized(hwnd):
                self._remember(hwnd)
                self.sys.minimize(hwnd)
                self.notify()

    def move_window(self, hwnd, index):
        """Pasa una ventana concreta a otro escritorio (uno más que los que hay = uno nuevo). Si sale del escritorio a
        la vista, se oculta; si entra en él, aparece."""
        with self.lock:
            source = self._desktop_of(hwnd)
            if index == source:
                return
            if index == len(self.desktops):
                self._new_desktop()
            self._check_index(index)
            self._forget(self.desktops[source], hwnd)
            self._add(self.desktops[index], hwnd)
            self._changed()

    def place_window(self, hwnd, where):
        """Coloca una ventana: mitad izquierda, mitad derecha o maximizada (`left`, `right`, `max`)."""
        if where not in ("left", "right", "max"):
            raise ActionError("bad_place", f"Sitio no válido: {where}")
        with self.lock:
            self._desktop_of(hwnd)
            if where == "max":
                self.sys.maximize(hwnd)
            else:
                area = self._area()
                middle = area.left + area.width // 2
                rect = Rect(area.left, area.top, middle, area.bottom) if where == "left" else \
                    Rect(middle, area.top, area.right, area.bottom)
                if self.sys.is_maximized(hwnd) or self.sys.is_minimized(hwnd):
                    self.sys.restore(hwnd)
                self.sys.place(hwnd, rect)
            self.notify()

    def work_rect(self):
        """El área de trabajo (izquierda, arriba, derecha, abajo) en píxeles físicos: donde caen las cuadrículas."""
        with self.lock:
            a = self._area()
            return a.left, a.top, a.right, a.bottom

    def place_rect(self, hwnd, x, y, w, h):
        """Coloca una ventana en un rectángulo dado en fracciones (0 a 1) del área de trabajo: la cuadrícula del Control del
        móvil (`x`, `y` la esquina de arriba a la izquierda; `w`, `h` el ancho y el alto)."""
        x, y, w, h = (float(v) for v in (x, y, w, h))
        if not (0.0 <= x < 1.0 and 0.0 <= y < 1.0 and 0.0 < w <= 1.0 and 0.0 < h <= 1.0 and x + w <= 1.0001
                and y + h <= 1.0001):
            raise ActionError("bad_place", "Ese sitio no cabe en la pantalla")
        with self.lock:
            self._desktop_of(hwnd)
            area = self._area()
            left, top = area.left + round(area.width * x), area.top + round(area.height * y)
            right = area.left + round(area.width * min(x + w, 1.0))
            bottom = area.top + round(area.height * min(y + h, 1.0))
            if self.sys.is_maximized(hwnd) or self.sys.is_minimized(hwnd):
                self.sys.restore(hwnd)
            self.sys.place(hwnd, Rect(left, top, max(right, left + 1), max(bottom, top + 1)))
            self.notify()

    def desktop_windows(self, timeout=0.5):
        """Las ventanas de cada escritorio para el Control del móvil (visibles, minimizadas y las de los demás
        escritorios). None si el gestor está ocupado más de `timeout` segundos."""
        if not self.lock.acquire(timeout=timeout):
            return None
        try:
            focused = self._focused()
            return [
                {"index": i, "name": d.name, "active": i == self.active,
                 "windows": [{**self._info(h), "minimized": bool(self.sys.is_minimized(h)), "focused": h == focused}
                             for h in d.windows]}
                for i, d in enumerate(self.desktops)
            ]
        finally:
            self.lock.release()

    def close_all(self):
        """Pide cerrarse a todas las ventanas de todos los escritorios. Es un cierre amable (la app puede preguntar si
        guardar)."""
        with self.lock:
            targets = [h for h in self._tracked() if self.sys.is_alive(h)]
            for hwnd in targets:
                self.sys.close(hwnd)
            return len(targets)

    def activate(self, hwnd):
        """Lleva al frente cualquier ventana de Kyora, cambiando de escritorio o restaurándola si hace falta."""
        with self.lock:
            index = next((i for i, d in enumerate(self.desktops) if hwnd in d.windows), None)
            if index is None:
                raise ActionError("unknown_window", "Kyora no gestiona esa ventana")
            if index != self.active:
                self.desktop_switch(index)
            if self.sys.is_minimized(hwnd):
                self.sys.restore(hwnd)
            self._used(self._current(), hwnd)
            self.sys.focus(hwnd)
            self.notify()

    def switcher_rect(self):
        """Dónde abrir el panel de ventanas: en el centro de la pantalla, de la mitad de ancha y casi toda de alta."""
        with self.lock:
            area = self._area()
            width, height = area.width // 2, area.height * 4 // 5
            left, top = area.left + (area.width - width) // 2, area.top + (area.height - height) // 2
            return Rect(left, top, left + width, top + height)

    # ---------- lo que se ve ----------

    def focused_window(self, keep_last=False):
        """Ventana del escritorio que tiene el foco ahora, o 0 (para marcar su contorno).

        Con `keep_last` también cuenta la última enfocada aunque el foco esté en otra parte (la tarjeta del buscador).
        """
        with self.lock:
            hwnd = self._focused()
            if hwnd:
                return hwnd
            cur = self._current()
            return cur.last_focus if keep_last and cur.last_focus in self._on_screen(cur) else 0

    def visible_windows(self):
        """Ventanas a la vista en este escritorio, de la de más arriba a la de más abajo."""
        with self.lock:
            seen = self._on_screen(self._current())
            order = getattr(self.sys, "z_order", None)
            return order(seen) if order else seen

    # ---------- escritorios ----------

    def _slide(self, target, direction):
        """Si el sistema sabe enseñarlo, desliza todo el contenido al escritorio `target` (ver ui/transition.py).
        True si se hizo; después hay que avisar con `transition_done`."""
        slide = getattr(self.sys, "slide", None)
        if not slide or self._booting or self.cfg.get("light_mode", True) or not self.cfg.get("animate_windows", True):
            return False
        cur, dest = self._current(), self.desktops[target]
        for hwnd in cur.windows:
            self._remember(hwnd)  # lo que sale: la captura se guarda para cuando se vuelva
        old = self._cards(self._on_screen(cur))
        new = self._cards(self._on_screen(dest))
        return bool(slide({"old": old, "new": new, "offset": slide_offset(direction, self._area()),
                           "area": (*self._area().center,)}))

    def _cards(self, hwnds):
        return [self._card(h, self.sys.frame_rect(h), True) for h in hwnds]

    def _finish_slide(self, started):
        done = getattr(self.sys, "transition_done", None)
        if started and done:
            done()

    def desktop_switch(self, index):
        with self.lock:
            if index == len(self.desktops):
                return self.desktop_create()
            self._check_index(index)
            if index == self.active:
                return
            self._focused()  # se recuerda la que tenía el foco en el que se deja
            started = self._slide(index, 1 if index > self.active else -1)
            self.active = index
            self._changed()
            self._finish_slide(started)
            self.refocus()

    def desktop_step(self, delta):
        """Va al escritorio anterior (-1) o siguiente (+1); en los extremos no hace nada (no da la vuelta)."""
        with self.lock:
            target = self.active + delta
            if 0 <= target < len(self.desktops):
                self.desktop_switch(target)

    def _new_desktop(self):
        names = {d.name for d in self.desktops}
        number = next(n for n in range(1, len(names) + 2) if str(n) not in names)
        desktop = Desktop(str(number))
        self.desktops.append(desktop)
        return desktop

    def desktop_create(self):
        with self.lock:
            self._new_desktop()
            started = self._slide(len(self.desktops) - 1, 1)
            self.active = len(self.desktops) - 1
            self._changed()
            self._finish_slide(started)

    def desktop_rename(self, index, name):
        with self.lock:
            self._check_index(index)
            name = (name or "").strip()[:20]
            if not name:
                raise ActionError("empty_name", "El nombre no puede estar vacío")
            self.desktops[index].name = name
            self.notify()

    def desktop_close(self, index):
        with self.lock:
            self._check_index(index)
            if len(self.desktops) == 1:
                raise ActionError("last_desktop", "No se puede cerrar el único escritorio")
            closed = self.desktops.pop(index)
            dest_index = max(index - 1, 0)
            for hwnd in closed.windows:
                self._add(self.desktops[dest_index], hwnd)
            if self.active == index:
                self.active = dest_index
            elif self.active > index:
                self.active -= 1
            self._changed()

    def send_to_desktop(self, index):
        with self.lock:
            hwnd = self._focused()
            if not hwnd or index == self.active:
                return
            if index == len(self.desktops):
                self._new_desktop()
            self._check_index(index)
            self._forget(self._current(), hwnd)
            self._add(self.desktops[index], hwnd)
            self._changed()

    # ---------- salida ----------

    def release_all(self):
        """Vuelve a mostrar todas las ventanas ocultas por Kyora (cierre o emergencia)."""
        with self.lock:
            count = 0
            for hwnd in self._tracked():
                if self.sys.is_alive(hwnd) and not self.sys.is_shown(hwnd):
                    self.sys.show(hwnd)
                    count += 1
            self._hidden.clear()
            return count

    def _info(self, hwnd):
        app, title = self.sys.describe(hwnd)
        return {"hwnd": hwnd, "app": app, "title": title, "exe": self.sys.exe_path(hwnd)}

    def snapshot(self):
        with self.lock:
            cur = self._current()
            seen = self._on_screen(cur)
            return {
                "desktops": [
                    {"index": i, "name": d.name, "count": len(d.windows), "active": i == self.active}
                    for i, d in enumerate(self.desktops)
                ],
                "visible": [self._info(h) for h in seen],
                "minimized": [self._info(h) for h in cur.windows if h not in seen],
                "active": self.active,
            }

    def other_windows(self):
        """Las ventanas de este escritorio menos la enfocada, por uso reciente y con las minimizadas al final (el panel
        de ventanas)."""
        with self.lock:
            focused = self._focused()
            return [{**self._info(h), "minimized": bool(self.sys.is_minimized(h))}
                    for h in self._by_recency(self._current()) if h != focused]

    def window_list(self, blocking=True):
        """Las ventanas de todos los escritorios. Con `blocking=False`, si el gestor está ocupado (acomodando ventanas)
        devuelve None en vez de esperar: la interfaz no se queda parada."""
        if not self.lock.acquire(blocking):
            return None
        try:
            return [{**self._info(hwnd), "desktop": desktop.name, "index": i}
                    for i, desktop in enumerate(self.desktops) for hwnd in desktop.windows]
        finally:
            self.lock.release()

    # ---------- validaciones ----------

    @staticmethod
    def _check_direction(direction):
        if direction not in DIRECTIONS:
            raise ActionError("bad_direction", f"Dirección no válida: {direction}")

    def _check_index(self, index):
        if not isinstance(index, int) or not 0 <= index < len(self.desktops):
            raise ActionError("no_desktop", f"No existe el escritorio {index}")
