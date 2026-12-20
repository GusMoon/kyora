"""El Server (acciones chat.*): tus archivos entre dispositivos (imágenes, videos, documentos, lo que sea), con Supabase.
No hay mensajes de texto.

Todo corre en hilos y las novedades salen por `emit` (la señal chat_event de la interfaz) como diccionarios con `kind`:
- `connection`: {state, detail, missing}; state = unconfigured | connecting | online | offline | auth_error.
- `message`: {message, incoming}: un envío nuevo (propio al hacerlo, o de otro dispositivo al llegar).
- `status`: {id, status, message, error?}: cambió: salió, falló, quedó guardado en la carpeta o ya no está en la nube.
- `history` / `older`: {messages}: lo guardado, del más antiguo al más nuevo.
- `deleted`: {id}. `attachment`: {message_id, attachment_id, path, open}. `usage`: {bytes, limit}. `error`: {error}.

**Todo se queda en esta PC**: cada archivo, enviado o recibido, se guarda en la carpeta del Server
(`Documentos\\Kyora Server`, o `chat.folder` de config.json) sin pisar nunca otro. **Nada se borra solo**, ni aquí ni en
la nube: «Quitar de la nube» conserva la copia de la PC y «Borrar» quita las dos (la de la PC va a la Papelera). Lo que
no se pueda borrar de la nube por falta de red se recuerda y se reintenta.

Un envío se guarda al instante como **en espera** y el hilo de envío lo sube cuando hay conexión (los archivos primero, a
Storage; luego la función `send_message`). Como su `id` lo crea este dispositivo, un reintento nunca lo duplica. Lo que
llega de otros dispositivos entra por Realtime: cada aviso provoca una puesta al día con `list_messages(p_after=…)`, que
también recupera lo perdido tras una desconexión. La primera vez se trae además todo lo que ya hubiera en la nube.
"""
import logging
import mimetypes
import os
import re
import shutil
import subprocess
import threading
import time
import unicodedata
import uuid
from datetime import UTC, datetime
from pathlib import Path

from kyora.chat import env as chat_env
from kyora.chat import projects, puente
from kyora.chat.categories import clean_plan
from kyora.chat.client import ChatError, SupabaseClient
from kyora.chat.realtime import RealtimeClient
from kyora.chat.store import ChatStore
from kyora.core.actions import ActionError

log = logging.getLogger("kyora.chat")
AUTH_CODES = {"invalid_credentials", "email_not_confirmed", "not_authenticated", "28000", "401", "bad_jwt",
              "user_not_found"}
PAGE = 50  # envíos que se enseñan de golpe
CATALOG = 100_000  # «todos»: lo que pide la vista del Server y lo que mira «Limpiar»
SYNC_PAGE = 200  # envíos que se piden de golpe al ponerse al día
MAX_BACKOFF = 60
BEAT_EVERY = 30  # segundos entre cada «sigo aquí» de esta PC (el móvil la da por apagada pasados 90 s sin ninguno)
BEAT_RETRY_MISSING = 600  # si en Supabase falta `puente.sql`, se vuelve a probar cada tanto (no cada 30 s)
BYE_WAIT = 2.0  # lo más que se espera, al cerrar, a que salga el último «me apago»
DEFAULT_MAX_MB = 50  # el límite por archivo del plan gratuito de Supabase
STORAGE_LIMIT = 1_000_000_000  # el espacio de archivos del plan gratuito
FOLDER_NAME = "Kyora Server"
ZIP_LIMIT = 10  # una carpeta que pese más de tantas veces el máximo ni se intenta comprimir
KEPT, PENDING_COPY, LOST = 1, 0, 2
RECONCILE_EVERY = 30  # segundos entre cada repaso completo del servidor (además de cada aviso de Realtime)
UPLOADS = "cloud"  # <usuario>/cloud/: donde las versiones anteriores del móvil dejaban lo que subían (no eran envíos)
GONE_CODES = ("NoSuchKey", "404", "not_found")


def to_confirm(candidates, device):
    """De los envíos sin confirmar ([(id, dispositivo, [kept…])]), los que mandó **otro** dispositivo y cuyos archivos ya
    están todos en esta PC: esos se confirman al servidor como recibidos."""
    return [mid for mid, sender, kept in candidates
            if sender and sender != device and kept and all(k == KEPT for k in kept)]


def now_iso():
    return datetime.now(UTC).isoformat(timespec="milliseconds").replace("+00:00", "Z")


def safe_name(name):
    """Un nombre de archivo apto para las rutas de Storage (letras sin acentos, números, punto, guion y guion bajo),
    conservando la extensión."""
    def clean(text):
        plain = unicodedata.normalize("NFKD", text).encode("ascii", "ignore").decode()
        return re.sub(r"[^A-Za-z0-9._-]+", "_", plain).strip("._")

    path = Path(name)
    stem, suffix = clean(path.stem) or "archivo", clean(path.suffix)
    return (f"{stem[-100:]}.{suffix}" if suffix else stem[-120:])


def local_name(name):
    """El nombre con el que un archivo se guarda en el disco: el suyo, sin lo que Windows no admite."""
    return re.sub(r'[<>:"/\\|?*\x00-\x1f]+', "_", name or "").strip(" .")[-180:] or "archivo"


def documents_folder():
    """La carpeta del Server por omisión: Documentos\\Kyora Server."""
    try:
        from kyora.system import shell

        found = shell.known_folder("documents")
    except Exception:  # noqa: BLE001 - sin Windows (las pruebas)
        found = None
    return (Path(found) if found else Path.home() / "Documents") / FOLDER_NAME


def unique_path(folder, name):
    """`folder/name`, o `folder/name (1).ext`, `(2)`… si ya existe: guardar un archivo nunca pisa otro."""
    target = Path(folder) / name
    stem, suffix, n = target.stem, target.suffix, 1
    while target.exists():
        target = Path(folder) / f"{stem} ({n}){suffix}"
        n += 1
    return target


def _recycle(paths):
    from kyora.system import shell

    shell.recycle(paths)


def _reveal(path):
    subprocess.Popen(["explorer", f"/select,{path}"])  # el Explorador de Windows, con el archivo marcado


class ChatService:
    def __init__(self, data_dir, emit, config=dict, env_loader=None, client_factory=SupabaseClient,
                 realtime_factory=RealtimeClient, opener=None, store=None, folder=None, recycle=None, reveal=None,
                 beat_every=BEAT_EVERY):
        """`config()`: la sección "chat" de config.json. `env_loader()`: devuelve un `ChatEnv` (los tests ponen el suyo).
        `opener(ruta)`: abre con su programa. `folder()`: la carpeta del Server si config.json no dice otra.
        `recycle(rutas)`: a la Papelera. `reveal(ruta)`: la enseña en el Explorador. `beat_every`: cada cuántos segundos
        avisa al móvil de que esta PC sigue encendida."""
        self._dir = Path(data_dir)
        self._default_folder = folder or documents_folder
        self._recycle = recycle or _recycle
        self._reveal = reveal or _reveal
        self._emit = emit
        self._config = config
        self._env_loader = env_loader or (lambda: chat_env.load(self._dir))
        self._client_factory = client_factory
        self._realtime_factory = realtime_factory
        self._opener = opener or os.startfile
        self.store = store or ChatStore(self._dir / "chat.sqlite")
        self.env = chat_env.ChatEnv()
        self.client = None
        self.state, self.detail = "unconfigured", ""
        self.usage = None  # bytes que ocupan los archivos en la nube, si se sabe
        self._conversation = self.store.meta("conversation_id") or ""
        self._stop = threading.Event()
        self.claude_count = None  # los proyectos de Claude Code que se publicaron al móvil la última vez
        self._paused = threading.Event()  # apagado desde Configuración: sin sesión, sin latidos, sin repasos
        self._reload = threading.Event()
        self._session_stop = threading.Event()
        self._wake_send = threading.Event()
        self._wake_keep = threading.Event()
        self._catch_up_wanted = threading.Event()
        self._reconcile_wanted = threading.Event()
        self._reconciled_at = 0.0
        self._ready = threading.Event()  # hay sesión y conversación: se puede enviar
        self._keeping = threading.RLock()  # una sola copia a la carpeta a la vez
        self._beat_every = beat_every
        self._beat_missing = False  # falta `puente.sql` en Supabase: no se insiste
        self.beat_lan = None  # () -> dict | None: dónde encontrar esta PC en la red local (el Control del móvil)
        self._threads = []

    def register(self, registry):
        r = registry
        r.register("chat.history", self.history)
        r.register("chat.older", self.older)
        r.register("chat.send", self.send)
        r.register("chat.retry", self.retry)
        r.register("chat.delete", self.delete)
        r.register("chat.remove_cloud", self.remove_cloud)
        r.register("chat.clean", self.clean)
        r.register("chat.fetch_attachment", self.fetch_attachment)
        r.register("chat.reveal", self.reveal)
        r.register("chat.open_folder", self.open_folder)
        r.register("chat.reload", self.reload)
        r.register("chat.refresh", self.refresh)
        r.register("chat.devices", self.devices)
        r.register("claude.projects", self.claude_info)

    # ---------- para otros servicios (la música sube sus canciones con esta misma sesión) ----------

    def client_ready(self):
        """El cliente de Supabase si ya hay sesión y conversación; si no, None."""
        return self.client if self._ready.is_set() and self.client is not None else None

    def configured(self):
        """¿Hay credenciales en Server/supabase/.env? Sin ellas el Server (y lo que cuelga de él) no funciona nunca."""
        return self.state != "unconfigured"

    def max_bytes(self):
        return self._max_bytes()

    # ---------- ajustes ----------

    def _max_bytes(self):
        return int((self._config() or {}).get("max_mb") or DEFAULT_MAX_MB) * 1_000_000

    def _page(self):
        return int((self._config() or {}).get("history") or PAGE)

    def folder(self):
        """La carpeta donde esta PC guarda los archivos del Server (se crea si falta)."""
        chosen = (self._config() or {}).get("folder")
        path = Path(os.path.expandvars(chosen)).expanduser() if chosen else Path(self._default_folder())
        path.mkdir(parents=True, exist_ok=True)
        return path

    # ---------- arrancar y parar ----------

    def start(self):
        """Lanza los hilos de sincronización, envío y guardado (paran con `stop`)."""
        for target, name in ((self._sync_loop, "kyora-chat-sync"), (self._send_loop, "kyora-chat-send"),
                             (self._keep_loop, "kyora-chat-keep"), (self._beat_loop, "kyora-chat-beat"),
                             (self._resume_loop, "kyora-chat-resume")):
            thread = threading.Thread(target=target, daemon=True, name=name)
            thread.start()
            self._threads.append(thread)

    def claude_info(self):
        """Lo que sabe el servicio de la sección CLAUDE del móvil (para la tarjeta del nivel de chat del escritorio)."""
        return {"projects": self.claude_count}

    def pause(self):
        """Lo apaga sin cerrar Kyora (la sección está apagada en Configuración): se cierra la sesión y no se vuelve a abrir
        hasta `resume`. Sin sesión tampoco hay latidos: el móvil verá esta PC apagada."""
        self._paused.set()
        self._session_stop.set()
        self._reload.set()

    def resume(self):
        """Lo vuelve a encender: se abre la sesión otra vez."""
        self._paused.clear()
        self._reload.set()

    def stop(self):
        self._stop.set()
        self._session_stop.set()
        self._reload.set()
        self._wake_send.set()
        self._wake_keep.set()
        self._say_goodbye()

    # ---------- «sigo aquí»: para que el móvil sepa si esta PC está encendida ----------

    def _beat(self, state="on"):
        """Un latido: dice en Supabase que esta PC sigue ahí (o, con `bye`, que se apaga). Devuelve si salió."""
        client = self.client_ready()
        if client is None or self._beat_missing:
            return False
        try:
            client.rpc("touch_device", {"p_device": self.env.device or "pc", "p_info": self._beat_info(state)})
            return True
        except ChatError as err:
            if err.code in ("PGRST202", "42883", "404"):  # nunca se ejecutó puente.sql
                self._beat_missing = True
                log.warning("Latido: falta puente.sql en Supabase; el móvil no sabrá si esta PC está encendida")
            else:
                log.debug("Latido: %s", err.message)
        except Exception:
            log.debug("Latido: fallo inesperado", exc_info=True)
        return False

    def _beat_info(self, state):
        info = {"state": state, "app": "kyora"}
        if state != "bye" and self.beat_lan is not None:
            try:
                lan = self.beat_lan()
            except Exception:
                lan = None
                log.debug("Latido: no pude leer la dirección del Control", exc_info=True)
            if lan:
                info["lan"] = lan
        return info

    def _beat_loop(self):
        while not self._stop.is_set():
            sent = self._beat()
            if self._beat_missing:
                wait = BEAT_RETRY_MISSING
            else:
                wait = self._beat_every if sent or self.client_ready() is not None else min(2.0, self._beat_every)
            if self._stop.wait(wait):
                break
            self._beat_missing = False  # tras la espera larga se vuelve a probar

    def _resume_loop(self):
        """Cada pocos segundos, mira si el móvil mandó un prompt a una sesión de Claude Code que nadie espera y la reanuda (ver `puente.Resumer`)."""
        resumer = mine = None
        catalog = projects.Catalog(phone_prefix=puente.FROM_PHONE)
        mine_missing = 0.0  # hasta cuándo no se insiste con los proyectos (falta el apartado 5 de puente.sql)
        while not self._stop.wait(puente.RESUME_POLL if not self._beat_missing else BEAT_RETRY_MISSING):
            client = self.client_ready()
            if client is None:
                continue
            if resumer is None or resumer.client is not client:
                resumer = puente.Resumer(client)
                mine = projects.Projects(client, catalog=catalog)
            try:
                resumer.tick()
            except ChatError as err:
                if err.code in ("PGRST202", "42883", "404"):  # puente.sql sin la función nueva: no se insiste
                    log.warning("Reanudar: falta claude_prompt_orphans en Supabase (vuelve a ejecutar puente.sql)")
                    self._stop.wait(BEAT_RETRY_MISSING)
                else:
                    log.debug("Reanudar: %s", err.message)
            except Exception:
                log.debug("Reanudar: fallo inesperado", exc_info=True)
            if time.monotonic() < mine_missing:
                continue
            # CLAUDE en el móvil: chats nuevos con el modelo elegido, proyectos de la PC y órdenes (elegir carpeta, crear proyecto)
            try:
                resumer.launch()
                mine.tick()
                self.claude_count = mine.count
            except ChatError as err:
                if err.code in ("PGRST202", "42883", "404"):
                    log.warning("Proyectos: faltan funciones de puente.sql en Supabase (vuelve a ejecutarlo)")
                    mine_missing = time.monotonic() + BEAT_RETRY_MISSING
                else:
                    log.debug("Proyectos: %s", err.message)
            except Exception:
                log.debug("Proyectos: fallo inesperado", exc_info=True)

    def _say_goodbye(self):
        """Al cerrar Kyora, un último latido «me apago» para que el móvil lo sepa al momento y no a los 90 s. Si no hay red, no se espera."""
        if self.client_ready() is None:
            return
        thread = threading.Thread(target=self._beat, args=("bye",), name="kyora-chat-bye")
        thread.start()
        thread.join(BYE_WAIT)

    def reload(self):
        """Vuelve a leer el .env (por ejemplo, después de rellenarlo) y se reconecta."""
        self._session_stop.set()
        self._reload.set()

    def refresh(self):
        """Repasa el servidor ya (la vista del Server lo pide al abrirse), sin esperar al repaso periódico."""
        self._reconcile_wanted.set()

    def _set_state(self, state, detail=""):
        if (state, detail) == (self.state, self.detail):
            return
        self.state, self.detail = state, detail
        if state in ("offline", "auth_error"):  # que el motivo quede en kyora.log
            log.warning("Server: %s (%s)", state, detail or "sin detalle")
        self._emit({"kind": "connection", "state": state, "detail": detail, "missing": self.env.missing()})

    def _fail_event(self, text):
        self._emit({"kind": "error", "error": text})

    def _announce(self, message_id, error=None):
        """Avisa de cómo quedó un envío."""
        message = self.store.get(message_id)
        if message is None:
            return
        event = {"kind": "status", "id": message_id, "status": message["status"], "message": message}
        if error:
            event["error"] = error
        self._emit(event)

    # ---------- sincronización: sesión, historial y tiempo real ----------

    def _sync_loop(self):
        backoff = 2
        while not self._stop.is_set():
            if self._paused.is_set():
                self._ready.clear()
                self._set_state("paused", "apagado en Configuración")
                self._reload.wait()
                self._reload.clear()
                continue
            self._reload.clear()
            self._session_stop = threading.Event()
            self.env = self._env_loader()
            self._ready.clear()
            if not self.env.ready:
                self._set_state("unconfigured", "Faltan: " + ", ".join(self.env.missing()))
                self._reload.wait()
                continue
            self.client = self._client_factory(self.env)
            self._set_state("connecting")
            try:
                self._connect_and_listen()
                backoff = 2
            except ChatError as err:
                self._ready.clear()
                if err.code in AUTH_CODES:
                    self._set_state("auth_error", err.message)
                    self._reload.wait()
                    continue
                self._set_state("offline", err.message)
            except Exception as err:
                log.exception("Server: fallo inesperado")
                self._ready.clear()
                self._set_state("offline", str(err) or type(err).__name__)
            if self._stop.is_set():
                break
            if not self._reload.is_set() and self._reload.wait(backoff):
                continue
            backoff = min(backoff * 2, MAX_BACKOFF)

    def _connect_and_listen(self):
        client = self.client
        client.sign_in()
        self._conversation = str(client.rpc("ensure_default_conversation"))
        self.store.set_conversation(self._conversation)
        self._catch_up(first=True)
        self._reconcile_wanted.set()  # y, nada más unirse a Realtime, el repaso completo
        self._ready.set()
        self._wake_send.set()
        self._wake_keep.set()
        self.refresh_usage()
        realtime = self._realtime_factory(self.env, client.ensure_token)
        realtime.run(self._session_stop, self._on_change, self._on_realtime_state, on_joined=self._on_joined,
                     tick=self._tick)

    def _on_realtime_state(self, state, detail):
        self._set_state(state, detail)
        if state == "online":
            self._wake_send.set()
            self._wake_keep.set()

    def _on_joined(self):
        self._catch_up_wanted.set()  # lo que llegó mientras no se estaba unido

    def _on_change(self, data):
        """Cualquier cambio en `messages` o `attachments` (algo nuevo, o algo que otro dispositivo borró): se pide lo nuevo
        y se repasa todo, que es lo que descubre lo que ya no está."""
        self._catch_up_wanted.set()
        self._reconcile_wanted.set()

    def _tick(self):
        if self._catch_up_wanted.is_set():
            self._catch_up_wanted.clear()
            self._catch_up()
        if self._reconcile_wanted.is_set() or time.monotonic() - self._reconciled_at >= RECONCILE_EVERY:
            self._reconcile_wanted.clear()
            self._reconciled_at = time.monotonic()
            try:
                self._reconcile()
            except ChatError as err:
                if err.code in AUTH_CODES:
                    raise
                log.info("Server: el repaso del servidor falló (%s); se reintenta en %s s", err.message, RECONCILE_EVERY)

    # ---------- el repaso completo: esta PC enseña lo que hay de verdad en el servidor ----------

    def _reconcile(self):
        """Compara lo guardado aquí con lo que hay en el servidor: trae lo que falte, adopta lo que el móvil dejó en
        `<usuario>/cloud/` y descubre lo que ya no está (borrado desde otro dispositivo, por la limpieza automática o
        mientras esta PC estaba apagada). De lo que ya no está, lo que tiene copia en esta PC se queda como «solo PC»;
        lo que no, desaparece de la vista (no se podría abrir)."""
        client = self.client
        if client is None or not self._conversation:
            return
        self._adopt_uploads(client)
        candidates = [m for m in self.store.history(CATALOG) if m["status"] == "sent" and m["cloud"]]
        live, fresh, before = set(), [], None
        for _ in range(500):
            remote = self._list(p_before=before, p_limit=SYNC_PAGE)
            for message in remote:
                if self.store.upsert_remote(message, advance=False):
                    fresh.append(message["id"])
                if not message.get("deleted_at") and message.get("attachments"):
                    live.add(message["id"])
            if len(remote) < SYNC_PAGE:
                break
            before = remote[0]["sent_at"]
        prefix = f"{client.user_id}/{self._conversation}/"
        folders = {o["name"] for o in client.list_folder(prefix) if o.get("id") is None}

        def stored(att):
            path = att.get("storage_path") or ""
            if not path.startswith(prefix):
                return True  # una ruta de otra forma: no se puede comprobar así, se da por buena
            return path[len(prefix):].split("/", 1)[0] in folders

        gone = [m for m in candidates if m["id"] not in live or not all(stored(a) for a in m["attachments"])]
        for message in gone:
            self._gone(message)
        for message_id in fresh:
            saved = self.store.get(message_id)
            if saved and saved["attachments"] and not saved["deleted"]:
                self._emit({"kind": "message", "message": saved, "incoming": saved["device"] != self.env.device})
        if fresh or gone:
            self.refresh_usage()
            self._wake_keep.set()

    def _gone(self, message):
        """Un envío que ya no está en el servidor: con copia en esta PC queda como «solo PC»; sin ella, se quita."""
        kept = [a for a in message["attachments"] if a["kept"] == KEPT and Path(a["local_path"] or "").is_file()]
        self.store.set_cloud(message["id"], False)
        if kept:
            log.info("Server: «%s» ya no está en el servidor; queda la copia de esta PC", kept[0]["file_name"])
            self._announce(message["id"])
        else:
            log.info("Server: «%s» ya no está en el servidor", message["attachments"][0]["file_name"])
            self.store.mark_deleted(message["id"])
            self._emit({"kind": "deleted", "id": message["id"]})

    def _adopt_uploads(self, client):
        """Lo que el móvil subió a `<usuario>/cloud/` (sus versiones anteriores no lo mandaban como envío) se convierte
        en un envío normal: se copia a su ruta de envío, se registra con `send_message` y se quita de `cloud/`. El id
        sale del propio archivo, así que si algo se corta a medias, repetirlo no duplica nada."""
        folder = f"{client.user_id}/{UPLOADS}"
        for obj in client.list_folder(folder):
            if obj.get("id") is None:
                continue
            stored_name = obj["name"]
            stamp, dash, name = stored_name.partition("-")
            if not (dash and stamp.isdigit() and name):
                stamp, name = "", stored_name
            meta = obj.get("metadata") or {}
            message_id = str(uuid.uuid5(uuid.NAMESPACE_URL, f"kyora:{folder}/{obj['id']}"))
            source = f"{folder}/{stored_name}"
            target = f"{client.user_id}/{self._conversation}/{message_id}/0_{safe_name(name)}"
            sent_at = (datetime.fromtimestamp(int(stamp) / 1000, UTC).isoformat(timespec="milliseconds")
                       .replace("+00:00", "Z") if stamp else obj.get("created_at") or now_iso())
            try:
                try:
                    client.copy(source, target)
                except ChatError as err:
                    if err.retryable or err.code not in ("409", "Duplicate"):  # 409: ya se copió en un intento anterior
                        raise
                client.rpc("send_message", {
                    "p_id": message_id, "p_conversation_id": self._conversation, "p_body": None, "p_sent_at": sent_at,
                    "p_device": "movil",
                    "p_attachments": [{"storage_path": target, "file_name": name,
                                       "mime_type": meta.get("mimetype") or mimetypes.guess_type(name)[0]
                                       or "application/octet-stream",
                                       "size_bytes": int(meta.get("size") or 0), "width": None, "height": None,
                                       "duration_ms": None, "thumb_path": None}]})
                client.remove([source])
                log.info("Server: «%s», subido desde el móvil, ahora es un envío", name)
            except ChatError as err:
                if err.retryable or err.code in AUTH_CODES:
                    raise
                log.warning("Server: no se pudo traer «%s» de la nube del móvil: %s", name, err.message)

    def _list(self, **range_):
        return self.client.rpc("list_messages", {"p_conversation_id": self._conversation, **range_}) or []

    def _backfill(self):
        """Trae, una sola vez, todo lo que ya había en la nube: esta PC lo guarda todo."""
        if self.store.meta("backfilled"):
            return
        before = None
        for _ in range(500):
            remote = self._list(p_before=before, p_limit=SYNC_PAGE)
            for message in remote:
                self.store.upsert_remote(message, advance=False)
            if len(remote) < SYNC_PAGE:
                break
            before = remote[0]["sent_at"]
        self.store.set_meta("backfilled", "1")

    def _catch_up(self, first=False):
        """Pide al servidor lo que aún no se tiene (todo lo posterior a la última llegada) y lo avisa a la interfaz."""
        for _ in range(20):  # por si se acumularon más de una página
            after = self.store.meta("last_created_at") or None
            page = SYNC_PAGE if after else self._page()  # la primera vez, solo lo último; después, todo lo que falte
            remote = self._list(p_after=after, p_limit=page)
            waiting = {m["id"] for m in self.store.outbox()}  # en espera aquí, pero el servidor ya lo tiene
            fresh = [m for m in remote if self.store.upsert_remote(m)]
            for message in remote:
                if message["id"] in waiting:  # se envió aunque la respuesta se perdió: ahora sí consta como enviado
                    self._announce(message["id"])
            if not first:
                for message in fresh:
                    saved = self.store.get(message["id"])
                    if saved["attachments"] and not saved["deleted"]:
                        self._emit({"kind": "message", "message": saved,
                                    "incoming": saved["device"] != self.env.device})
                if fresh:
                    self.refresh_usage()
            if remote:
                self._wake_keep.set()
            if len(remote) < page:
                break
        if first:
            self._backfill()
            self._emit({"kind": "history", "messages": self.store.history(self._page())})

    def refresh_usage(self):
        """Cuánto ocupan los archivos en la nube (como nada se borra solo, conviene verlo)."""
        client = self.client
        if client is None:
            return
        try:
            stats = client.rpc("server_stats") or {}
        except ChatError as err:
            log.info("Server: no se pudo saber el espacio usado (%s)", err.message)
            return
        if isinstance(stats, dict) and stats.get("storage_bytes") is not None:
            self.usage = int(stats["storage_bytes"])
            self._emit({"kind": "usage", "bytes": self.usage, "limit": STORAGE_LIMIT})

    # ---------- envío ----------

    def _send_loop(self):
        backoff = 2
        while not self._stop.is_set():
            self._wake_send.wait()
            self._wake_send.clear()
            while not self._stop.is_set() and self._ready.is_set():
                pending = self.store.outbox()
                if not pending:
                    break
                result = self._send_one(pending[0])
                if result is None:  # sin conexión o sin sesión: se reintenta más tarde
                    if self._wake_send.wait(backoff):
                        self._wake_send.clear()
                    backoff = min(backoff * 2, MAX_BACKOFF)
                    continue
                backoff = 2

    def _send_one(self, message):
        """Sube los archivos y envía. True: enviado. False: no se puede enviar nunca (queda con su error). None:
        reintentar luego."""
        client = self.client
        conversation = message["conversation_id"] or self._conversation
        if not conversation or client is None:
            return None
        try:
            client.ensure_token()
            payload = [self._upload(client, conversation, message["id"], att) for att in message["attachments"]]
            remote = client.rpc("send_message", {
                "p_id": message["id"], "p_conversation_id": conversation, "p_body": None,
                "p_sent_at": message["sent_at"], "p_device": message["device"] or self.env.device,
                "p_attachments": payload})
        except ChatError as err:
            if err.code in AUTH_CODES:
                self._set_state("auth_error", err.message)
                return None
            if err.retryable:
                self.store.fail(message["id"], err.message, retryable=True)
                self._set_state("offline", err.message)
                return None
            self.store.fail(message["id"], err.message, retryable=False)
            self._announce(message["id"], err.message)
            return False
        if self.store.get(message["id"]) is None:  # se borró mientras subía: se quita también de la nube
            self.store.add_cloud_delete(message["id"], [a["storage_path"] for a in payload])
            self._wake_keep.set()
            return True
        self.store.upsert_remote(remote, advance=False)
        if self.state == "offline":  # si ha salido, hay conexión
            self._set_state("online")
        self._announce(message["id"])
        self.refresh_usage()
        return True

    def _upload(self, client, conversation, message_id, att):
        """Sube un archivo a Storage y devuelve su descripción para `send_message`. La posición en la ruta evita que dos
        archivos con el mismo nombre se pisen."""
        path = att.get("storage_path") or (f"{client.user_id}/{conversation}/{message_id}/"
                                           f"{att.get('position', 0)}_{safe_name(att['file_name'])}")
        source = att.get("local_path")
        if not source or not Path(source).is_file():
            raise ChatError("missing_file", f"No encuentro el archivo «{att['file_name']}»")
        data = Path(source).read_bytes()
        if len(data) > self._max_bytes():
            raise ChatError("too_big", f"«{att['file_name']}» pesa demasiado (máximo {self._max_bytes() // 1_000_000} MB)")
        self.store.set_attachment(att["id"], storage_path=path)
        client.upload(path, data, att["mime_type"])
        return {"storage_path": path, "file_name": att["file_name"], "mime_type": att["mime_type"],
                "size_bytes": len(data), "width": att.get("width"), "height": att.get("height"),
                "duration_ms": att.get("duration_ms"), "thumb_path": att.get("thumb_path")}

    # ---------- guardar en esta PC y borrar de la nube ----------

    def _keep_loop(self):
        backoff = 2
        while not self._stop.is_set():
            self._wake_keep.wait()
            self._wake_keep.clear()
            while not self._stop.is_set() and self._ready.is_set():
                if self._keep_pass():
                    backoff = 2
                    break
                if self._wake_keep.wait(backoff):  # sin conexión: se reintenta más tarde
                    self._wake_keep.clear()
                backoff = min(backoff * 2, MAX_BACKOFF)

    def _keep_pass(self):
        """Borra de la nube lo pendiente y trae a la carpeta lo que falte. False si hay que reintentar (sin red)."""
        removed = False
        for message_id, paths in self.store.cloud_deletes():
            try:
                self.client.remove(paths)
                self.client.delete_message_row(message_id)
            except ChatError as err:
                if err.retryable or err.code in AUTH_CODES:
                    return False
                self._fail_event(f"No se pudo borrar de la nube: {err.message}")
            self.store.done_cloud_delete(message_id)
            removed = True
        if removed:
            self.refresh_usage()
        try:
            for att in self.store.unkept():
                if self._stop.is_set():
                    break
                try:
                    self._keep(att["id"])
                except ChatError as err:
                    if err.retryable or err.code in AUTH_CODES:
                        return False
                    log.warning("Server: «%s» ya no se puede bajar: %s", att["file_name"], err.message)
                    self.store.set_attachment(att["id"], kept=LOST)
                except OSError:
                    log.warning("Server: no se pudo guardar «%s»", att["file_name"], exc_info=True)
                    self._fail_event(f"No se pudo guardar «{att['file_name']}» en la carpeta del Server")
        finally:
            self._confirm_received()
        return True

    def _confirm_received(self):
        """Le dice al servidor qué envíos de otros dispositivos ya están guardados en esta PC (así el móvil sabe que ese
        archivo también está aquí). Sin red se intenta en la siguiente pasada."""
        client = self.client
        if client is None:
            return
        device = self.env.device or "pc"
        ids = to_confirm(self.store.received_candidates(), device)
        if not ids:
            return
        try:
            client.rpc("confirm_messages_received", {"p_ids": ids, "p_device": device})
        except ChatError as err:
            log.info("Server: no se pudo confirmar lo recibido (%s); se reintenta luego", err.message)
            return
        self.store.mark_received_sent(ids)

    def _keep(self, attachment_id):
        """La ruta del archivo en esta PC; si falta, lo copia o lo baja a la carpeta del Server. Lanza ChatError u
        OSError si no se puede."""
        with self._keeping:
            att = self.store.attachment(attachment_id)
            if att is None:
                raise ChatError("missing_file", "Ese archivo ya no está")
            source = att.get("local_path")
            here = bool(source) and Path(source).is_file()
            if here and att["kept"] == KEPT:
                return source
            folder = self.folder()
            if here and Path(source).resolve().parent == folder.resolve():
                target = Path(source)
            else:
                data = None
                if not here:
                    if not att.get("storage_path") or self.client is None:
                        raise ChatError("offline", "El archivo aún no está disponible", retryable=True)
                    try:
                        data = self.client.download(att["storage_path"])
                    except ChatError as err:
                        if err.code not in GONE_CODES:
                            raise
                        self._reconcile_wanted.set()  # el repaso lo quita de la vista (o lo deja como «solo PC»)
                        raise ChatError("gone", f"«{att['file_name']}» ya no está en el servidor") from err
                target = unique_path(folder, local_name(att["file_name"]))
                if data is None:
                    shutil.copy2(source, target)
                else:
                    target.write_bytes(data)
            self.store.set_attachment(attachment_id, local_path=str(target), kept=KEPT)
            self._announce(att["message_id"])
            return str(target)

    # ---------- acciones ----------

    def history(self, limit=None):
        """Lo guardado en este equipo (rápido, sin red) y cómo está la conexión:
        {messages, state, detail, device, missing, usage, limit, folder}. La vista del Server pide todo (`limit`
        grande): son filas pequeñas de SQLite."""
        return {"messages": self.store.history(int(limit or self._page())), "state": self.state, "detail": self.detail,
                "device": self.env.device, "missing": self.env.missing(), "usage": self.usage, "limit": STORAGE_LIMIT,
                "folder": str(self.folder())}

    def send(self, paths=()):
        """Manda archivos o carpetas (comprimidas en .zip): cada uno queda guardado en la carpeta del Server y en espera,
        y sale en cuanto hay conexión."""
        sources = [Path(str(p)) for p in (paths or [])]
        if not sources:
            raise ActionError("empty", "Elige un archivo para enviar")
        limit = self._max_bytes()
        for source in sources:  # primero se comprueba todo: o sale todo o nada
            if source.is_file():
                if source.stat().st_size > limit:
                    raise self._too_big(source.name, source.stat().st_size)
            elif source.is_dir():
                self._check_folder(source, limit)
            else:
                raise ActionError("missing_file", f"No encuentro «{source.name}»")
        sent = []
        for source in sources:
            sent.append(self._queue(source, limit))
        self._wake_send.set()
        return sent

    def _too_big(self, name, size):
        return ActionError("too_big", f"«{name}» pesa {size / 1e6:.0f} MB; el máximo es "
                                      f"{self._max_bytes() // 1_000_000} MB")

    def _check_folder(self, source, limit):
        if self.folder().resolve().is_relative_to(source.resolve()):
            raise ActionError("bad_folder", "Esa carpeta contiene la del Server: elige otra")
        size = 0
        for root, _dirs, files in os.walk(source):
            for name in files:
                try:
                    size += (Path(root) / name).stat().st_size
                except OSError:
                    continue
            if size > limit * ZIP_LIMIT:
                raise self._too_big(source.name, size)

    def _queue(self, source, limit):
        """Copia (o comprime) `source` en la carpeta del Server y deja su envío en espera."""
        folder = self.folder()
        try:
            if source.is_dir():
                target = unique_path(folder, local_name(source.name) + ".zip")
                shutil.make_archive(str(target.with_suffix("")), "zip", root_dir=source.parent, base_dir=source.name)
            elif source.resolve().parent == folder.resolve():
                target = source  # ya está en la carpeta: no se duplica
            else:
                target = unique_path(folder, local_name(source.name))
                shutil.copy2(source, target)
        except OSError as err:
            raise ActionError("copy_failed", f"No se pudo preparar «{source.name}»") from err
        size = target.stat().st_size
        if size > limit:
            if source.is_dir():
                target.unlink(missing_ok=True)
            raise self._too_big(target.name, size)
        mime = mimetypes.guess_type(target.name)[0] or "application/octet-stream"
        saved = self.store.add_pending(
            {"id": str(uuid.uuid4()), "conversation_id": self._conversation, "device": self.env.device,
             "sent_at": now_iso()},
            [{"id": str(uuid.uuid4()), "file_name": target.name, "mime_type": mime, "size_bytes": size,
              "local_path": str(target), "kept": KEPT}])
        self._emit({"kind": "message", "message": saved, "incoming": False})
        return saved

    def retry(self, id):
        """Vuelve a intentar un envío que se quedó con error."""
        self.store.retry(id)
        self._announce(id)
        self._wake_send.set()

    def remove_cloud(self, id):
        """Quita un envío de la nube; su copia en esta PC se conserva."""
        message = self.store.get(id)
        if message is None or not message["cloud"] or message["status"] != "sent":
            return
        for att in message["attachments"]:
            if att["kept"] != KEPT or not Path(att["local_path"] or "").is_file():
                raise ActionError("not_saved", f"«{att['file_name']}» aún no está guardado en esta PC")
        self._drop_from_cloud(message)
        self.store.set_cloud(id, False)
        self._announce(id)
        self._wake_keep.set()

    def clean(self, category=None, dry=False):
        """«Limpiar»: quita de la nube lo que ya está guardado en esta PC (de `category`, o de todo) para liberar
        espacio; las copias de la PC no se tocan. Con `dry` solo dice cuánto sería. Devuelve {count, bytes}."""
        chosen, size = clean_plan(self.store.history(CATALOG), category or None)
        if not dry:
            for message in chosen:
                self._drop_from_cloud(message)
                self.store.set_cloud(message["id"], False)
                self._announce(message["id"])
            if chosen:
                self._wake_keep.set()
        return {"count": len(chosen), "bytes": size}

    def delete(self, id):
        """Borra un envío de todas partes: de la nube y, la copia de esta PC, a la Papelera."""
        message = self.store.get(id)
        if message is None:
            return
        copies = [a["local_path"] for a in message["attachments"]
                  if a["kept"] == KEPT and Path(a["local_path"] or "").is_file()]
        if message["status"] == "pending":
            self.store.forget(id)  # no llegó a salir
        else:
            if message["cloud"]:
                self._drop_from_cloud(message)
            self.store.set_cloud(id, False)
            self.store.mark_deleted(id)
        if copies:
            try:
                self._recycle(copies)
            except OSError:
                self._fail_event("No se pudo mandar la copia a la Papelera")
        self._emit({"kind": "deleted", "id": id})
        self._wake_keep.set()

    def _drop_from_cloud(self, message):
        paths = [p for a in message["attachments"] for p in (a["storage_path"], a["thumb_path"]) if p]
        self.store.add_cloud_delete(message["id"], paths)

    def older(self, before):
        """Envíos anteriores a la hora `before` (para el scroll hacia arriba): primero lo guardado y, si hay conexión, lo
        que falte del servidor."""
        self._spawn(self._older, str(before))

    def _older(self, before):
        try:
            if self._ready.is_set():
                for message in self._list(p_before=before, p_limit=self._page()):
                    self.store.upsert_remote(message, advance=False)
                self._wake_keep.set()
        except ChatError as err:
            self._fail_event(err.message)
        self._emit({"kind": "older", "messages": self.store.history(self._page(), before=before)})

    def devices(self):
        """Cómo está cada dispositivo según Supabase (`device_status()` de puente.sql): [{device, last_seen,
        age_seconds, online, info}]. Va por la red: el escritorio (desk_scene.py) lo pide en un hilo."""
        client = self.client_ready()
        if client is None:
            raise ActionError("offline", "Sin conexión con Supabase")
        try:
            return client.rpc("device_status") or []
        except ChatError as err:
            if err.code in ("PGRST202", "42883", "404"):
                raise ActionError("no_bridge", "Falta ejecutar puente.sql en Supabase") from err
            raise ActionError("devices", err.message) from err

    def fetch_attachment(self, message_id, attachment_id, open=False):
        """Deja un archivo en esta PC (lo baja si hace falta) y avisa de dónde está; con `open`, lo abre además."""
        self._spawn(self._fetch, message_id, attachment_id, bool(open))

    def reveal(self, message_id, attachment_id):
        """Enseña el archivo en su carpeta (lo baja antes si hace falta)."""
        self._spawn(self._fetch, message_id, attachment_id, False, True)

    def open_folder(self):
        """Abre la carpeta del Server en el Explorador."""
        try:
            self._opener(str(self.folder()))
        except OSError as err:
            raise ActionError("no_folder", "No se pudo abrir la carpeta del Server") from err

    def _fetch(self, message_id, attachment_id, open_it, reveal=False):
        """Consigue el archivo y avisa. True si quedó, False si no se pudo."""
        try:
            path = self._keep(attachment_id)
        except ChatError as err:
            self._fail_event(err.message)
            return False
        except OSError:
            self._fail_event("No se pudo guardar el archivo")
            return False
        self._emit({"kind": "attachment", "message_id": message_id, "attachment_id": attachment_id, "path": path,
                    "open": open_it})
        try:
            if open_it:
                self._opener(path)
            if reveal:
                self._reveal(path)
        except OSError:
            self._fail_event("No se pudo abrir el archivo")
        return True

    def _spawn(self, target, *args):
        threading.Thread(target=target, args=args, daemon=True, name="kyora-chat").start()
