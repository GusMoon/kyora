"""La familia en la PC (ver docs/design/designSystem.md, «Familia»): el chat de HERA y dónde están los que lo comparten. Es lo mismo
que hace el móvil (heraChat.dart y locationsController.dart) con la sesión que ya tiene el Server (`ChatService.client_ready`):

- Cada familiar tiene **un hilo** contigo (tabla `hera_messages`, archivos en el bucket `hera-files`, hasta 25 MB).
- `locations` tiene una fila por persona: su última posición, solo si acepta compartirla.

Se entera al instante por Realtime, en una conexión aparte (si falta algo de HERA, el Server sigue) y, por si se corta, relee
cada `EVERY_S` segundos. Nada se guarda en la PC salvo los archivos que se abren.

Responde con `emit(evento)`:

- {"kind": "threads", threads, locations, error}: las personas, con lo que falta por leer y su último mensaje.
- {"kind": "messages", member, messages}: el hilo abierto, del más antiguo al más nuevo.
- {"kind": "incoming", member, username, text}: llegó un mensaje nuevo.
- {"kind": "sent", id, message} o {"kind": "failed", id, error}: cómo acabó un envío.
- {"kind": "file", id, path, open} o {"kind": "file_failed", id, error}: un archivo ya está en la PC.
"""
import logging
import mimetypes
import re
import threading
import uuid
from pathlib import Path

from kyora.chat.client import ChatError
from kyora.chat.realtime import RealtimeClient
from kyora.core.actions import ActionError

log = logging.getLogger("kyora.family")

BUCKET, TABLE = "hera-files", "hera_messages"
MAX_FILE = 25 * 1024 * 1024
EVERY_S = 15
LIMIT = 200  # los mensajes de un hilo que se traen
TOPIC = "realtime:kyora-family"
TABLES = (TABLE, "locations")
MISSING = frozenset({"PGRST205", "PGRST202", "42P01", "42883"})
NO_HERA = "Falta crear el chat familiar: ejecuta docs/data/hera.sql en Supabase."


def safe_name(name):
    """El nombre de archivo que admite Storage: sin barras ni caracteres raros (igual que en el móvil)."""
    clean = re.sub(r"[^A-Za-z0-9._ -]", "_", name).strip()
    return f"archivo{clean}" if not clean or clean.startswith(".") else clean


def explain(err):
    """Lo que se le dice al usuario de un error de Supabase."""
    text = err.message.lower()
    if (err.code in MISSING and ("hera_" in text or "locations" in text)) or "bucket not found" in text:
        return NO_HERA
    return err.message


def preview(message):
    """Un mensaje en una línea."""
    if message.get("body"):
        return " ".join(message["body"].split())
    return "Foto" if (message.get("mime_type") or "").startswith("image/") else (message.get("file_name") or "Archivo")


class FamilyService:
    def __init__(self, data_dir, client_ready, emit, enabled=lambda: True, realtime=RealtimeClient, spawn=None):
        """`client_ready()`: el SupabaseClient con sesión, o None; `emit(evento)`; `enabled()`: ¿está encendida la sección?;
        `spawn(job)`: dónde corre lo que usa la red (las pruebas lo hacen al momento)."""
        self._folder = Path(data_dir) / "family"
        self._client_ready, self._emit, self._enabled, self._realtime = client_ready, emit, enabled, realtime
        self._spawn = spawn or (lambda job: threading.Thread(target=job, daemon=True, name="kyora-family-job").start())
        self._stop, self._wake = threading.Event(), threading.Event()
        self._lock = threading.Lock()
        self.member = ""  # el hilo abierto en la PC
        self._last = None  # {familiar: id de su último mensaje}: para saber qué es nuevo
        self._sending = {}  # {id: (familiar, texto, ruta)} de lo que aún no llega, para reintentar

    def register(self, r):
        r.register("family.refresh", self.refresh)
        r.register("family.open", self.open)
        r.register("family.close", self.close)
        r.register("family.read", self.read)
        r.register("family.send", self.send)
        r.register("family.retry", self.retry)
        r.register("family.file", self.file)

    # ---------- arrancar y parar ----------

    def start(self):
        for target, name in ((self._loop, "kyora-family"), (self._listen, "kyora-family-live")):
            threading.Thread(target=target, daemon=True, name=name).start()

    def stop(self):
        self._stop.set()
        self._wake.set()

    def _loop(self):
        while not self._stop.is_set():
            if self._enabled():
                self.sync()
            self._wake.wait(EVERY_S if self._client_ready() is not None else 2)
            self._wake.clear()

    def _listen(self):
        """Los avisos al instante. Si no se puede (falta HERA, sin red), queda el repaso de cada pocos segundos."""
        while not self._stop.wait(2):
            client = self._client_ready()
            if client is not None and self._enabled():
                live = self._realtime(client.env, client.ensure_token, topic=TOPIC, tables=TABLES)
                live.run(self._stop, on_change=lambda _data: self._wake.set(), on_state=lambda *_: None,
                         on_joined=self._wake.set)

    # ---------- leer ----------

    def refresh(self):
        self._wake.set()

    def sync(self):
        """Las personas, dónde están y el hilo abierto."""
        client = self._client_ready()
        if client is None:
            return
        try:
            threads = client.rpc("hera_threads") or []
            places = client.select("locations", "select=*")
        except ChatError as err:
            self._emit({"kind": "threads", "threads": None, "locations": {}, "error": explain(err)})
            return
        except Exception:
            log.exception("La familia")
            return
        self._tell_new(threads, client.user_id)
        self._emit({"kind": "threads", "threads": threads, "error": "",
                    "locations": {row["user_id"]: row for row in places or [] if row.get("user_id")}})
        if self.member:
            self._read_thread(client, self.member)

    def _tell_new(self, threads, me):
        """Avisa de lo que llegó desde el repaso anterior (no de lo que ya estaba al arrancar)."""
        last = {t["member_id"]: (t.get("last") or {}).get("id") for t in threads}
        before, self._last = self._last, last
        if before is None:
            return
        for thread in threads:
            message = thread.get("last")
            if message and message["id"] != before.get(thread["member_id"]) and message.get("sender_id") != me:
                self._emit({"kind": "incoming", "member": thread["member_id"], "username": thread.get("username") or "Familiar",
                            "text": preview(message)})

    def _read_thread(self, client, member):
        try:
            rows = client.select(TABLE, f"select=*&member_id=eq.{member}&order=created_at.desc&limit={LIMIT}") or []
        except ChatError as err:
            self._emit({"kind": "messages", "member": member, "messages": None, "error": explain(err)})
            return
        unread = any(m.get("sender_id") != client.user_id and not m.get("read_at") for m in rows)
        self._emit({"kind": "messages", "member": member, "messages": rows[::-1], "unread": unread})

    def read(self, member):
        """Lo que mandó `member` queda leído. Lo pide el panel cuando de verdad se está viendo: la conversación puede seguir
        abierta detrás de las ventanas y nadie la ha leído."""
        member, client = str(uuid.UUID(str(member))), self._client_ready()
        if client is None:
            return

        def job():
            try:
                client.rpc("hera_mark_read", {"p_member": member})
            except ChatError as err:
                log.info("Leídos: %s", err)
                return
            self._wake.set()  # y se actualiza lo que falta por leer

        self._spawn(job)

    def open(self, member):
        """Abre el hilo de un familiar: se relee con cada repaso hasta cerrarlo."""
        self.member = str(uuid.UUID(str(member)))  # va en la dirección de la petición: solo un id de verdad
        client = self._client_ready()
        if client is None:
            raise ActionError("offline", "Sin conexión con Supabase")

        self._spawn(lambda: self._read_thread(client, self.member))

    def close(self):
        self.member = ""

    # ---------- mandar ----------

    def send(self, member, body="", path=""):
        """Manda un texto, un archivo o las dos cosas. Devuelve el mensaje como se verá, con `pending`."""
        member, body = str(uuid.UUID(str(member))), str(body or "").strip()
        source = Path(path) if path else None
        if not body and source is None:
            raise ActionError("empty", "Escribe algo antes de enviar")
        if source is not None:
            if not source.is_file():
                raise ActionError("bad_file", "Solo se pueden mandar archivos")
            if source.stat().st_size > MAX_FILE:
                raise ActionError("too_big", "El archivo pesa más de 25 MB")
        ident = str(uuid.uuid4())
        self._sending[ident] = (member, body, source)
        self._spawn(lambda: self._deliver(ident))
        client = self._client_ready()
        mime = (mimetypes.guess_type(source.name)[0] or "application/octet-stream") if source else None
        return {"id": ident, "member_id": member, "sender_id": client.user_id if client else "", "body": body,
                "file_name": source.name if source else None, "mime_type": mime, "local": str(source) if source else "",
                "size_bytes": source.stat().st_size if source else None, "pending": True}

    def retry(self, id):
        if id in self._sending:
            self._spawn(lambda: self._deliver(id))

    def _deliver(self, ident):
        member, body, source = self._sending[ident]
        client = self._client_ready()
        try:
            if client is None:
                raise ChatError("offline", "Sin conexión con Supabase", retryable=True)
            row = {"id": ident, "member_id": member, "body": body}
            if source is not None:
                data, mime = source.read_bytes(), mimetypes.guess_type(source.name)[0] or "application/octet-stream"
                row.update(file_path=f"{member}/{ident}/{safe_name(source.name)}", file_name=source.name, mime_type=mime,
                           size_bytes=len(data))
                client.upload(row["file_path"], data, mime, bucket=BUCKET)
            message = self._insert(client, row)
        except ChatError as err:
            self._emit({"kind": "failed", "id": ident, "error": explain(err)})
            return
        except OSError as err:
            self._emit({"kind": "failed", "id": ident, "error": f"No se pudo leer el archivo: {err}"})
            return
        self._sending.pop(ident, None)
        self._emit({"kind": "sent", "id": ident, "message": message})
        self._wake.set()

    @staticmethod
    def _insert(client, row):
        try:
            return client.insert(TABLE, row)
        except ChatError as err:
            if err.code != "23505":
                raise
            found = client.select(TABLE, f"select=*&id=eq.{row['id']}")  # ya había llegado en un intento anterior
            return found[0] if found else row

    # ---------- archivos ----------

    def file(self, id, path, name="", open=False):
        """Baja un archivo del hilo (`path`: su ruta en el bucket) si aún no está y avisa de dónde quedó."""
        ident = str(uuid.UUID(str(id)))
        target = self._folder / ident / safe_name(name or Path(path).name)

        def job():
            try:
                if not target.is_file():
                    client = self._client_ready()
                    if client is None:
                        raise ChatError("offline", "Sin conexión con Supabase", retryable=True)
                    data = client.download(path, bucket=BUCKET)
                    with self._lock:
                        target.parent.mkdir(parents=True, exist_ok=True)
                        part = target.with_name(target.name + ".part")
                        part.write_bytes(data)
                        part.replace(target)
            except ChatError as err:
                self._emit({"kind": "file_failed", "id": ident, "error": explain(err)})
            except OSError as err:
                self._emit({"kind": "file_failed", "id": ident, "error": f"No se pudo guardar: {err}"})
            else:
                self._emit({"kind": "file", "id": ident, "path": str(target), "open": bool(open)})

        self._spawn(job)
