"""El contexto del Control: qué hay en la ventana de delante de la PC y qué puede hacer el móvil con ello.

El `Watcher` mira la ventana en primer plano (programa y título), elige el perfil que la entiende (profiles/) y, si
hay accesibilidad (uia.py), la lee: pestañas, resultados, botones… Lo que lee viaja al móvil como un dict:

    {app, exe, kind, title, editable, scroll, items: [{id, label, sub, group}], actions: [{id, label, type}], common: [{id, label, type}]}

`kind` dice qué perfil lo leyó («browser», «browser_profiles», «code»…) o «generic» si ninguno. `actions` son los botones
del programa (sus atajos; `type`: después se escribe) y `common` los de cualquier programa (copiar, pegar…). `editable` es que el teclado de
la PC está en una caja de texto (el móvil abre su teclado). El móvil elige un elemento con `pick(id)` y hace una
acción con `action(id)`.

Solo trabaja mientras alguien lo pregunta (`current()` lo despierta durante unos segundos): sin móvil conectado no
gasta nada. Todo lo de COM ocurre en su propio hilo: `pick` le manda el trabajo y espera la respuesta.
"""
import queue
import threading
import time

from kyora.control import profiles as profile_module
from kyora.control.profiles import COMMON
from kyora.control.uia import Reader

INTERVAL = 0.5  # segundos entre lecturas
AWAKE = 4.0  # sigue leyendo este tiempo después de la última pregunta
PICK_WAIT = 2.0  # lo que espera `pick` a que el hilo termine


class Watcher:
    def __init__(self, system, typer, reader=None, profiles=None, interval=INTERVAL, clock=time.monotonic):
        self._system = system
        self._typer = typer
        self._reader = reader  # se crea en el hilo de lectura (COM es por hilo)
        self._profiles = profiles
        self._interval = interval
        self._clock = clock
        self._lock = threading.Lock()
        self._jobs = queue.Queue()
        self._wake = threading.Event()
        self._stop = threading.Event()
        self._thread = None
        self._last_asked = 0.0
        self._items = {}  # id -> Item de la última lectura
        self._reading = None  # el Reading de la última lectura
        self._profile = None
        self._data = self._generic("", "", "")
        self._by_id = {a.id: a for a in COMMON}  # las acciones del contexto de ahora (las del perfil y las comunes)

    # ---------- lo que usa el protocolo ----------

    def current(self):
        """El contexto de la última lectura (un dict nuevo cada vez); despierta el hilo si dormía."""
        self._last_asked = self._clock()
        self._ensure_thread()
        with self._lock:
            return dict(self._data)

    def pick(self, item_id):
        """Elige uno de los elementos del contexto (una pestaña, un resultado, un perfil). True si se pudo."""
        return self._run(lambda: self._pick(item_id))

    def action(self, action_id):
        """Hace una acción del perfil actual (sus teclas). True si existe."""
        with self._lock:
            action = self._by_id.get(action_id)
        if action is None:
            return False
        for key, mods in action.keys:
            self._typer.key(key, mods)
        self._wake.set()  # leer otra vez enseguida: casi siempre la acción cambia lo que se ve
        return True

    def stop(self):
        self._stop.set()
        self._wake.set()
        thread = self._thread
        if thread is not None and thread.is_alive() and thread is not threading.current_thread():
            thread.join(timeout=2)

    # ---------- el hilo ----------

    def _ensure_thread(self):
        if self._thread is not None and self._thread.is_alive():
            return
        if self._stop.is_set():
            return
        self._thread = threading.Thread(target=self._loop, name="control-context", daemon=True)
        self._thread.start()

    def _loop(self):
        self._reader = self._reader or Reader()
        self._profiles = self._profiles if self._profiles is not None else profile_module.registry()
        while not self._stop.is_set():
            self._drain_jobs()
            if self._clock() - self._last_asked <= AWAKE:
                try:
                    self.refresh()
                except Exception:  # noqa: BLE001, S110 - una ventana que se cierra a media lectura no debe parar el vigilante
                    pass
            self._wake.wait(self._interval)
            self._wake.clear()

    def _drain_jobs(self):
        while True:
            try:
                job = self._jobs.get_nowait()
            except queue.Empty:
                return
            job()

    def _run(self, fn):
        """Ejecuta `fn` en el hilo de lectura y espera su resultado (False si tarda demasiado)."""
        self._ensure_thread()
        done = threading.Event()
        box = []

        def job():
            try:
                box.append(fn())
            except Exception:  # noqa: BLE001 - COM falla de mil maneras: se ignora y se sigue
                box.append(False)
            done.set()

        self._jobs.put(job)
        self._wake.set()
        return bool(done.wait(PICK_WAIT) and box and box[0])

    # ---------- lectura ----------

    def refresh(self):
        """Lee la ventana de delante y deja el contexto listo. Se llama desde el hilo (o desde las pruebas)."""
        hwnd = self._system.foreground()
        if not hwnd or self._system.is_own(hwnd):
            return self._store(self._generic("", "", ""), None, None, {}, [])
        app, title = self._system.describe(hwnd)
        exe = _exe_name(self._system, hwnd)
        profile = next((p for p in (self._profiles or ()) if p.matches(exe)), None)
        reading, items = None, {}
        needs_tree = profile is not None and bool(getattr(profile, "kinds", None))
        if needs_tree and self._reader is not None and self._reader.available:
            tree = self._reader.snapshot(hwnd, kinds=getattr(profile, "kinds", None))
            if tree is not None:
                reading = profile.read(title, tree)
                items = {item.id: item for item in reading.items}
        if reading is None:
            data = self._generic(app, exe, title)
            if profile is not None:  # lo reconocemos aunque no se pueda leer: los atajos del perfil siguen valiendo
                data["kind"] = profile.kind
                data["actions"] = _actions(profile.actions)
            return self._store(data, profile, None, {}, profile.actions if profile else [])
        data = {
            "app": app, "exe": exe, "kind": reading.kind, "title": title, "editable": bool(reading.editable),
            "scroll": True,
            "items": [{"id": i.id, "label": i.label, "sub": i.sub, "group": i.group} for i in reading.items],
            "actions": _actions(reading.actions), "common": _actions(COMMON),
        }
        return self._store(data, profile, reading, items, reading.actions)

    def _store(self, data, profile, reading, items, actions):
        with self._lock:
            self._data = data
            self._profile = profile
            self._reading = reading
            self._by_id = {a.id: a for a in [*COMMON, *actions]}
            self._items = items
        return data

    def _pick(self, item_id):
        item = self._items.get(item_id)
        if item is None or item.node is None or self._reader is None:
            return False
        done = self._reader.activate(item.node)
        self.refresh()
        return done

    @staticmethod
    def _generic(app, exe, title):
        return {"app": app, "exe": exe, "kind": "generic", "title": title, "editable": False, "scroll": True,
                "items": [], "actions": [], "common": _actions(COMMON)}


def _actions(actions):
    return [{"id": a.id, "label": a.label, "type": bool(a.type)} for a in actions]


def _exe_name(system, hwnd):
    path = system.exe_path(hwnd) or ""
    return path.replace("\\", "/").rsplit("/", 1)[-1].lower()
