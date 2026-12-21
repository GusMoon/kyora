"""El Server: .env, almacén local, cliente HTTP, Realtime y el servicio (con un Supabase falso, como test_music con
yt-dlp)."""
import io
import json
import queue
import sqlite3
import threading
import time
import urllib.error
import zipfile
from pathlib import Path
from typing import ClassVar

import pytest

from kyora.chat import env as chat_env
from kyora.chat import realtime
from kyora.chat.client import ChatError, SupabaseClient
from kyora.chat.service import ChatService, local_name, safe_name, to_confirm
from kyora.chat.store import ChatStore, kind_of
from kyora.core.actions import ActionError

ENV = chat_env.ChatEnv(url="https://abc.supabase.co", anon_key="anon", email="yo@correo.com", password="secreta", device="pc")


def wait_until(check, timeout=3.0):
    end = time.monotonic() + timeout
    while time.monotonic() < end:
        value = check()
        if value:
            return value
        time.sleep(0.01)
    raise AssertionError("no llegó a tiempo")


def wait_for(events, kind, timeout=3.0, **match):
    def find():
        return next((e for e in list(events) if e["kind"] == kind and all(e.get(k) == v for k, v in match.items())), None)

    return wait_until(find, timeout)


# ---------- .env ----------

def test_parse_reads_variables_comments_quotes_and_export():
    text = '# comentario\n\nSUPABASE_URL=https://a.supabase.co/\nCHAT_EMAIL = "yo@x.com"\nexport CHAT_DEVICE=\'pc\'\nVACIA=\nCHAT_PASSWORD=abc # nota\n'
    values = chat_env.parse(text)
    assert values == {"SUPABASE_URL": "https://a.supabase.co/", "CHAT_EMAIL": "yo@x.com", "CHAT_DEVICE": "pc",
                      "VACIA": "", "CHAT_PASSWORD": "abc"}


def test_empty_env_file_is_not_ready_and_names_what_is_missing(tmp_path):
    repo = tmp_path / ".env"
    repo.write_text("SUPABASE_URL=\nSUPABASE_ANON_KEY=\nCHAT_EMAIL=\nCHAT_PASSWORD=\nCHAT_DEVICE=pc\n", encoding="utf-8")
    env = chat_env.load(tmp_path / "datos", repo_path=repo)
    assert not env.ready and env.missing() == list(chat_env.REQUIRED) and env.device == "pc"
    assert not chat_env.load(tmp_path / "no-hay", repo_path=tmp_path / "tampoco").ready       # sin archivo


def test_appdata_env_wins_over_the_repo_one(tmp_path):
    data = tmp_path / "datos"
    data.mkdir()
    full = "SUPABASE_URL=https://a.supabase.co/\nSUPABASE_ANON_KEY=k\nCHAT_EMAIL=a@b.c\nCHAT_PASSWORD=p\nCHAT_DEVICE=laptop\n"
    (data / "chat.env").write_text(full, encoding="utf-8")
    repo = tmp_path / ".env"
    repo.write_text("SUPABASE_URL=https://otro.supabase.co\n", encoding="utf-8")
    env = chat_env.load(data, repo_path=repo)
    assert env.ready and env.url == "https://a.supabase.co" and env.device == "laptop"        # sin la barra final
    (data / "chat.env").write_text("# vacío\n", encoding="utf-8")                              # vacío: sirve el del repo
    assert chat_env.load(data, repo_path=repo).url == "https://otro.supabase.co"


# ---------- almacén ----------

def file_att(name="doc.txt", mid="x", **extra):
    return {"id": f"{mid}-att", "file_name": name, "mime_type": "text/plain", "size_bytes": 3, **extra}


def pending(store, mid, sent_at, name="doc.txt", **extra):
    return store.add_pending({"id": mid, "conversation_id": None, "device": "pc", "sent_at": sent_at},
                             [file_att(name, mid, **extra)])


def test_store_keeps_order_and_the_outbox_and_ignores_old_text_messages():
    store = ChatStore(":memory:")
    pending(store, "b", "2026-10-30T10:00:02Z", "dos.txt")
    pending(store, "a", "2026-10-30T10:00:01Z", "uno.txt")
    store.add_pending({"id": "texto", "device": "pc", "body": "hola", "sent_at": "2026-10-30T10:00:00Z"})
    assert [m["id"] for m in store.history()] == ["a", "b"]              # el texto de antes no se enseña ni se envía
    assert [m["id"] for m in store.outbox()] == ["a", "b"] and store.get("a")["status"] == "pending"
    store.fail("a", "no hay red", retryable=True)
    assert store.get("a")["attempts"] == 1 and store.get("a")["error"] is None and len(store.outbox()) == 2
    store.fail("a", "archivo roto", retryable=False)
    assert [m["id"] for m in store.outbox()] == ["b"]                     # con error sin remedio sale de la bandeja
    store.retry("a")
    assert [m["id"] for m in store.outbox()] == ["a", "b"]


def remote_message(mid, attachments, created="2026-10-30T10:00:01Z", deleted=None):
    return {"id": mid, "conversation_id": "c", "sender_device": "pc", "kind": "file", "body": None,
            "sent_at": "2026-10-30T10:00:00Z", "created_at": created, "deleted_at": deleted, "attachments": attachments}


def test_store_remote_messages_keep_local_files_and_what_was_deleted_here():
    store = ChatStore(":memory:")
    pending(store, "m", "2026-10-30T10:00:00Z", "foto.png", local_path="C:/foto.png", storage_path="u/c/m/0_foto.png",
            kept=1)
    att = {"id": "serv-1", "storage_path": "u/c/m/0_foto.png", "file_name": "foto.png", "mime_type": "image/png",
           "size_bytes": 3}
    remote = remote_message("m", [att])
    assert store.upsert_remote(remote, advance=False) is False                  # ya existía
    saved = store.get("m")
    assert saved["status"] == "sent" and saved["attachments"][0]["id"] == "serv-1"
    assert saved["attachments"][0]["local_path"] == "C:/foto.png" and saved["attachments"][0]["kept"] == 1
    assert store.meta("last_created_at") == ""                                 # lo propio no mueve el punto de partida
    store.mark_deleted("m")
    store.set_cloud("m", False)
    store.upsert_remote(remote)
    assert store.get("m")["deleted"] and not store.get("m")["cloud"]           # no resucita
    assert store.upsert_remote(remote_message("n", [], "2026-10-30T10:00:05Z")) is True
    assert store.meta("last_created_at") == "2026-10-30T10:00:05Z"


def test_store_remembers_what_is_left_to_keep_and_to_delete_from_the_cloud():
    store = ChatStore(":memory:")
    att = {"id": "r1", "storage_path": "u/c/r/0_v.mp4", "file_name": "v.mp4", "mime_type": "video/mp4", "size_bytes": 9}
    store.upsert_remote(remote_message("r", [att]))
    assert [a["id"] for a in store.unkept()] == ["r1"]
    store.set_attachment("r1", local_path="C:/v.mp4", kept=1)
    assert store.unkept() == []
    store.add_cloud_delete("r", ["u/c/r/0_v.mp4"])
    assert store.cloud_deletes() == [("r", ["u/c/r/0_v.mp4"])]
    store.done_cloud_delete("r")
    assert store.cloud_deletes() == []


def test_store_lists_what_to_confirm_as_received_until_it_is_marked():
    store = ChatStore(":memory:")
    att = {"id": "r1", "storage_path": "u/c/r/0_v.mp4", "file_name": "v.mp4", "mime_type": "video/mp4", "size_bytes": 9}
    store.upsert_remote({**remote_message("r", [att]), "sender_device": "movil"})
    pending(store, "p", "2026-10-30T10:00:00Z")                                  # aún sin enviar: no cuenta
    assert store.received_candidates() == [("r", "movil", [0])]
    store.set_attachment("r1", local_path="C:/v.mp4", kept=1)
    assert store.received_candidates() == [("r", "movil", [1])]
    store.mark_received_sent(["r"])
    assert store.received_candidates() == []


def test_only_files_from_other_devices_that_are_all_here_are_confirmed():
    candidates = [("a", "movil", [1, 1]), ("b", "movil", [1, 0]), ("c", "pc", [1]), ("d", "movil", [2]), ("e", "", [1])]
    assert to_confirm(candidates, "pc") == ["a"]
    assert to_confirm(candidates, "movil") == ["c"]


def test_an_older_database_gets_the_new_columns(tmp_path):
    path = tmp_path / "chat.sqlite"
    db = sqlite3.connect(path)
    db.executescript("CREATE TABLE messages (id TEXT PRIMARY KEY, conversation_id TEXT, device TEXT NOT NULL DEFAULT '',"
                     " kind TEXT NOT NULL DEFAULT 'text', body TEXT, status TEXT NOT NULL DEFAULT 'pending',"
                     " sent_at TEXT NOT NULL, created_at TEXT, deleted INTEGER NOT NULL DEFAULT 0, error TEXT,"
                     " attempts INTEGER NOT NULL DEFAULT 0);"
                     "CREATE TABLE attachments (id TEXT PRIMARY KEY, message_id TEXT NOT NULL, file_name TEXT NOT NULL,"
                     " mime_type TEXT NOT NULL DEFAULT '', size_bytes INTEGER NOT NULL DEFAULT 0, width INTEGER,"
                     " height INTEGER, duration_ms INTEGER, storage_path TEXT, thumb_path TEXT, local_path TEXT,"
                     " position INTEGER NOT NULL DEFAULT 0);"
                     "INSERT INTO messages(id, sent_at, status) VALUES('v', '2026-01-01', 'sent');"
                     "INSERT INTO attachments(id, message_id, file_name) VALUES('va', 'v', 'viejo.txt');")
    db.commit()
    db.close()
    store = ChatStore(path)
    saved = store.get("v")
    assert saved["cloud"] == 1 and saved["attachments"][0]["kept"] == 0 and saved.get("received_sent", 0) == 0


def test_store_conversation_fills_the_messages_written_offline_and_survives_restart(tmp_path):
    path = tmp_path / "chat.sqlite"
    store = ChatStore(path)
    pending(store, "a", "2026-10-30T10:00:00Z")
    store.set_conversation("conv-9")
    store.close()
    again = ChatStore(path)
    assert again.get("a")["conversation_id"] == "conv-9" and again.meta("conversation_id") == "conv-9"
    again.mark_deleted("a")
    assert again.history() == []


def test_kind_of_matches_the_sql_rule():
    assert [kind_of(m) for m in ("image/png", "audio/mpeg", "video/mp4", "application/pdf", "", None)] == \
        ["image", "audio", "video", "file", "other", "other"]


def test_safe_name_keeps_extension_and_accented_letters():
    assert safe_name("Mi foto (1).jpg") == "Mi_foto_1.jpg" and safe_name("???") == "archivo"
    assert safe_name("año en México.pdf") == "ano_en_Mexico.pdf" and safe_name("日本.pdf") == "archivo.pdf"
    assert local_name('año: "uno"?.pdf') == "año_ _uno_.pdf" and local_name("...") == "archivo"


# ---------- cliente HTTP ----------

class Reply:
    def __init__(self, data):
        self._data = data if isinstance(data, bytes) else json.dumps(data).encode("utf-8")

    def read(self):
        return self._data

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        return False


class FakeNet:
    def __init__(self, *answers):
        self.answers = list(answers)
        self.requests = []

    def __call__(self, request, timeout):
        self.requests.append(request)
        answer = self.answers.pop(0)
        if isinstance(answer, Exception):
            raise answer
        return Reply(answer)


def http_error(code, body):
    return urllib.error.HTTPError("https://x", code, "x", {}, io.BytesIO(json.dumps(body).encode("utf-8")))


SESSION = {"access_token": "tok1", "refresh_token": "ref1", "expires_in": 3600, "user": {"id": "user-1"}}


def test_client_signs_in_and_calls_functions_with_the_token():
    net = FakeNet(SESSION, {"ok": True})
    client = SupabaseClient(ENV, opener=net)
    assert client.rpc("send_message", {"p_id": "1"}) == {"ok": True} and client.user_id == "user-1"
    login, call = net.requests
    assert login.full_url.endswith("/auth/v1/token?grant_type=password") and json.loads(login.data)["email"] == "yo@correo.com"
    assert call.full_url == "https://abc.supabase.co/rest/v1/rpc/send_message" and json.loads(call.data) == {"p_id": "1"}
    assert call.get_header("Authorization") == "Bearer tok1" and call.get_header("Apikey") == "anon"


def test_client_renews_the_token_before_it_expires():
    now = [1000.0]
    net = FakeNet(SESSION, {"a": 1}, {**SESSION, "access_token": "tok2"}, {"a": 2})
    client = SupabaseClient(ENV, opener=net, clock=lambda: now[0])
    client.rpc("x")
    now[0] += 3600 - 30                                             # faltan 30 s: toca renovar
    client.rpc("x")
    assert "grant_type=refresh_token" in net.requests[2].full_url and net.requests[3].get_header("Authorization") == "Bearer tok2"


def test_client_maps_errors_to_retryable_or_not():
    client = SupabaseClient(ENV, opener=FakeNet(http_error(400, {"code": "invalid_credentials", "message": "Contraseña mala"})))
    with pytest.raises(ChatError) as bad:
        client.sign_in()
    assert bad.value.code == "invalid_credentials" and bad.value.message == "Contraseña mala" and not bad.value.retryable
    # así contesta de verdad la sesión de Supabase: el número en "code" y el nombre en "error_code"
    real = {"code": 400, "error_code": "invalid_credentials", "msg": "Invalid login credentials"}
    client = SupabaseClient(ENV, opener=FakeNet(http_error(400, real)))
    with pytest.raises(ChatError) as wrong:
        client.sign_in()
    assert wrong.value.code == "invalid_credentials" and not wrong.value.retryable
    client = SupabaseClient(ENV, opener=FakeNet(http_error(503, {"message": "caído"})))
    with pytest.raises(ChatError) as down:
        client.sign_in()
    assert down.value.retryable
    client = SupabaseClient(ENV, opener=FakeNet(urllib.error.URLError("sin red")))
    with pytest.raises(ChatError) as offline:
        client.sign_in()
    assert offline.value.code == "offline" and offline.value.retryable


def test_client_uploads_and_downloads_files_by_path():
    net = FakeNet(SESSION, b"", b"BYTES")
    client = SupabaseClient(ENV, opener=net)
    client.upload("user-1/c/m/Mi foto.png", b"PNG", "image/png")
    assert client.download("user-1/c/m/Mi foto.png") == b"BYTES"
    up, down = net.requests[1], net.requests[2]
    assert up.full_url.endswith("/storage/v1/object/chat-files/user-1/c/m/Mi%20foto.png") and up.data == b"PNG"
    assert up.get_header("Content-type") == "image/png" and up.get_header("X-upsert") == "true"
    assert "/object/authenticated/chat-files/" in down.full_url


def test_client_removes_files_and_deletes_the_row():
    net = FakeNet(SESSION, [], b"")
    client = SupabaseClient(ENV, opener=net)
    client.remove(["u/c/m/0_a.txt", ""])
    client.delete_message_row("abc-1")
    remove, row = net.requests[1], net.requests[2]
    assert remove.get_method() == "DELETE" and remove.full_url.endswith("/storage/v1/object/chat-files")
    assert json.loads(remove.data) == {"prefixes": ["u/c/m/0_a.txt"]}
    assert row.get_method() == "DELETE" and row.full_url.endswith("/rest/v1/messages?id=eq.abc-1")


# ---------- Realtime ----------

class FakeWS:
    def __init__(self):
        self.incoming = queue.Queue()
        self.sent = []

    def send(self, text):
        self.sent.append(json.loads(text))

    def recv(self, timeout=None):
        try:
            return self.incoming.get(timeout=min(timeout or 0.01, 0.01))
        except queue.Empty:
            raise TimeoutError from None

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        return False


def test_realtime_url_joins_the_channel_forwards_changes_and_sends_heartbeats():
    ws, stop = FakeWS(), threading.Event()
    now = [0.0]
    seen = {"state": [], "change": [], "joined": 0}
    client = realtime.RealtimeClient(ENV, lambda: "tok", connect=lambda url, **kw: ws, clock=lambda: now[0])
    assert client.url() == "wss://abc.supabase.co/realtime/v1/websocket?apikey=anon&vsn=1.0.0"

    def tick():
        if seen["state"] and seen["change"] and now[0] < 30:
            now[0] += 26                                              # pasa el tiempo del latido
        elif now[0] >= 30:
            stop.set()

    ws.incoming.put(json.dumps({"topic": realtime.TOPIC, "event": "phx_reply", "ref": "1", "payload": {"status": "ok"}}))
    ws.incoming.put(json.dumps({"topic": realtime.TOPIC, "event": "postgres_changes",
                                "payload": {"data": {"type": "INSERT", "table": "messages", "record": {"id": "1"}}}}))
    client.run(stop, seen["change"].append, lambda s, d: seen["state"].append(s),
               on_joined=lambda: seen.__setitem__("joined", seen["joined"] + 1), tick=tick)
    join = ws.sent[0]
    assert join["event"] == "phx_join" and join["payload"]["access_token"] == "tok"
    assert [c["table"] for c in join["payload"]["config"]["postgres_changes"]] == ["messages", "attachments"]
    assert seen["state"][0] == "online" and seen["joined"] == 1 and seen["change"][0]["record"] == {"id": "1"}
    assert any(m["event"] == "heartbeat" and m["topic"] == "phoenix" for m in ws.sent)


def test_realtime_reconnects_after_a_failure_and_reports_offline(monkeypatch):
    monkeypatch.setattr(realtime, "FIRST_BACKOFF", 0.01)
    ws, stop, states = FakeWS(), threading.Event(), []
    attempts = []

    def connect(url, **kw):
        attempts.append(1)
        if len(attempts) == 1:
            raise OSError("sin red")
        return ws

    ws.incoming.put(json.dumps({"topic": realtime.TOPIC, "event": "phx_reply", "ref": "1", "payload": {"status": "ok"}}))
    client = realtime.RealtimeClient(ENV, lambda: "tok", connect=connect)
    client.run(stop, lambda d: None, lambda s, d: (states.append(s), stop.set() if s == "online" else None))
    assert states == ["offline", "online"] and len(attempts) == 2


def test_realtime_join_refused_is_an_error():
    ws = FakeWS()
    ws.incoming.put(json.dumps({"topic": realtime.TOPIC, "event": "phx_reply", "ref": "1",
                                "payload": {"status": "error", "response": {"reason": "token caducado"}}}))
    client = realtime.RealtimeClient(ENV, lambda: "tok", connect=lambda url, **kw: ws)
    with pytest.raises(ConnectionError, match="token caducado"):
        list(client._session(ws, threading.Event(), lambda d: None, lambda: None))


# ---------- servicio ----------

class FakeSupabase:
    """El servidor: guarda envíos y archivos, repite sin duplicar y se puede dejar sin red."""

    def __init__(self, env):
        self.env = env
        self.user_id = "user-1"
        self.offline = False
        self.lose_reply_once = False
        self.remote = {}
        self.uploads = {}
        self.calls = []
        self.downloads = []
        self.removed = []
        self.sign_in_error = None
        self.beats = []
        self.beat_error = None
        self._n = 0

    def sign_in(self):
        if self.sign_in_error:
            raise self.sign_in_error

    def ensure_token(self):
        return "tok"

    def _net(self):
        if self.offline:
            raise ChatError("offline", "Sin conexión con Supabase", retryable=True)

    def upload(self, path, data, mime):
        self._net()
        self.uploads[path] = (data, mime)

    def download(self, path):
        self._net()
        self.downloads.append(path)
        if path not in self.uploads:
            raise ChatError("404", "Object not found")
        return self.uploads[path][0]

    def remove(self, paths):
        self._net()
        self.removed += paths
        for path in paths:
            self.uploads.pop(path, None)

    def delete_message_row(self, message_id):
        self._net()
        self.remote.pop(message_id, None)

    def list_folder(self, prefix):
        self._net()
        prefix = prefix.rstrip("/") + "/"
        found = {}
        for path, (data, mime) in self.uploads.items():
            if path.startswith(prefix):
                rest = path[len(prefix):]
                name, sub, _ = rest.partition("/")
                found[name] = ({"name": name, "id": None} if sub else
                               {"name": name, "id": f"obj-{name}", "created_at": "2026-10-30T09:00:00Z",
                                "metadata": {"size": len(data), "mimetype": mime}})
        return list(found.values())

    def copy(self, source, target):
        self._net()
        if target in self.uploads:
            raise ChatError("409", "The resource already exists")
        self.uploads[target] = self.uploads[source]

    def _stamp(self):
        self._n += 1
        return f"2026-10-30T10:{self._n // 60:02d}:{self._n % 60:02d}Z"

    def add_remote(self, mid, name="foto.jpg", device="phone", data=b"datos", attachments=None):
        if attachments is None:
            path = f"user-1/conv-1/{mid}/0_{name}"
            self.uploads[path] = (data, "application/octet-stream")
            attachments = [{"id": f"att-{mid}", "storage_path": path, "file_name": name,
                            "mime_type": "application/octet-stream", "size_bytes": len(data)}]
        message = {"id": mid, "conversation_id": "conv-1", "owner_id": "user-1", "sender_device": device, "kind": "file",
                   "body": None, "status": "sent", "sent_at": self._stamp(), "created_at": self._stamp(),
                   "deleted_at": None, "attachments": attachments}
        self.remote[mid] = message
        return message

    def rpc(self, name, payload=None):
        payload = payload or {}
        self.calls.append((name, payload))
        if name == "ensure_default_conversation":
            return "conv-1"
        self._net()
        if name == "touch_device":
            if self.beat_error:
                raise self.beat_error
            self.beats.append(payload)
            return None
        if name == "confirm_messages_received":
            marked = [i for i in payload["p_ids"] if i in self.remote and not self.remote[i].get("received_at")
                      and self.remote[i]["sender_device"] != payload["p_device"]]
            for i in marked:
                self.remote[i]["received_at"] = self._stamp()
            return len(marked)
        if name == "server_stats":
            return {"storage_bytes": sum(len(d) for d, _ in self.uploads.values())}
        if name == "send_message":
            assert payload["p_body"] is None and payload["p_attachments"]      # nunca texto
            if payload["p_id"] not in self.remote:
                atts = [{"id": f"att-{payload['p_id']}-{i}", **a} for i, a in enumerate(payload["p_attachments"])]
                message = self.add_remote(payload["p_id"], device=payload["p_device"], attachments=atts)
                message["sent_at"] = payload["p_sent_at"]
            if self.lose_reply_once:
                self.lose_reply_once = False
                raise ChatError("offline", "Se cortó la respuesta", retryable=True)
            return self.remote[payload["p_id"]]
        if name == "list_messages":
            rows = sorted(self.remote.values(), key=lambda m: m["sent_at"])
            if payload.get("p_after"):
                rows = [m for m in rows if m["created_at"] > payload["p_after"]]
            if payload.get("p_before"):
                rows = [m for m in rows if m["sent_at"] < payload["p_before"]]
            return [m for m in rows if not m["deleted_at"]][-payload.get("p_limit", 50):]
        raise AssertionError(name)


class FakeRealtime:
    """Realtime: avisa de que se unió y entrega los cambios que el test le va metiendo."""

    instances: ClassVar[list] = []  # las que se crean en cada prueba (el fixture las vacía)

    def __init__(self, env, token_provider):
        self.changes = queue.Queue()
        FakeRealtime.instances.append(self)

    def run(self, stop, on_change, on_state, on_joined=lambda: None, tick=lambda: None):
        on_state("online", "")
        on_joined()
        while not stop.is_set():
            try:
                on_change(self.changes.get(timeout=0.01))
            except queue.Empty:
                pass
            tick()


def settled(servers):
    """Espera a que la conexión inicial y su puesta al día (la de unirse a Realtime) hayan terminado."""
    wait_until(lambda: servers and sum(1 for n, _ in servers[0].calls if n == "list_messages") >= 3)


@pytest.fixture
def chat(tmp_path):
    FakeRealtime.instances.clear()
    events, servers = [], []

    def make(env=ENV, server_setup=None, **kwargs):
        def factory(e):
            server = FakeSupabase(e)
            if server_setup:
                server_setup(server)
            servers.append(server)
            return server

        opened, recycled, revealed = [], [], []

        def recycle(paths):
            recycled.extend(paths)
            for path in paths:
                Path(path).unlink()

        service = ChatService(tmp_path / "datos", events.append, config=kwargs.pop("config", dict),
                              env_loader=lambda: env, client_factory=factory, realtime_factory=FakeRealtime,
                              opener=opened.append, store=ChatStore(":memory:"), folder=lambda: tmp_path / "Server",
                              recycle=recycle, reveal=revealed.append, beat_every=kwargs.pop("beat_every", 30))
        service.opened, service.recycled, service.revealed = opened, recycled, revealed
        made.append(service)
        return service, events, servers

    made = []
    yield make
    for service in made:
        service.stop()


def source(tmp_path, name="Mi foto.png", data=b"\x89PNG-datos"):
    folder = tmp_path / "origen"
    folder.mkdir(exist_ok=True)
    path = folder / name
    path.write_bytes(data)
    return path


def online(service, events, servers):
    service.start()
    wait_for(events, "connection", state="online")
    settled(servers)


def sent(service, events, path):
    saved = service.send([path])[0]
    wait_until(lambda: service.store.get(saved["id"])["status"] == "sent")
    return saved["id"]


def test_a_file_is_kept_on_this_pc_saved_pending_and_then_sent(chat, tmp_path):
    service, events, servers = chat()
    online(service, events, servers)
    photo = source(tmp_path)
    saved = service.send([photo])[0]
    assert saved["status"] == "pending" and saved["kind"] == "image" and saved["sent_at"].endswith("Z")
    copy = Path(saved["attachments"][0]["local_path"])
    assert copy == tmp_path / "Server" / "Mi foto.png" and copy.read_bytes() == photo.read_bytes()
    wait_until(lambda: service.store.get(saved["id"])["status"] == "sent")
    path = f"user-1/conv-1/{saved['id']}/0_Mi_foto.png"
    assert servers[0].uploads[path] == (b"\x89PNG-datos", "image/png")
    final = service.store.get(saved["id"])
    assert final["attachments"][0]["local_path"] == str(copy) and final["attachments"][0]["kept"] == 1
    assert service.store.outbox() == [] and any(e["kind"] == "usage" for e in events)


def test_same_names_never_overwrite_each_other(chat, tmp_path):
    service, events, servers = chat()
    online(service, events, servers)
    first = sent(service, events, source(tmp_path, "a.txt", b"uno"))
    second = sent(service, events, source(tmp_path, "a.txt", b"dos"))
    names = {service.store.get(i)["attachments"][0]["file_name"] for i in (first, second)}
    assert names == {"a.txt", "a (1).txt"} and len(servers[0].uploads) == 2
    assert (tmp_path / "Server" / "a.txt").read_bytes() == b"uno"


def test_a_folder_travels_as_a_zip(chat, tmp_path):
    service, events, servers = chat()
    online(service, events, servers)
    folder = tmp_path / "origen" / "Viaje"
    folder.mkdir(parents=True)
    (folder / "nota.txt").write_text("hola")
    message = service.store.get(sent(service, events, folder))
    att = message["attachments"][0]
    assert att["file_name"] == "Viaje.zip" and zipfile.ZipFile(att["local_path"]).namelist()[-1] == "Viaje/nota.txt"


def test_send_validates_its_input_all_or_nothing(chat, tmp_path):
    service, _, _ = chat()
    with pytest.raises(ActionError) as empty:
        service.send([])
    assert empty.value.code == "empty"
    good = source(tmp_path, "bien.txt", b"x")
    with pytest.raises(ActionError) as missing:
        service.send([good, tmp_path / "no-existe.txt"])
    assert missing.value.code == "missing_file"
    big = source(tmp_path, "grande.bin", b"x" * 50)
    service._max_bytes = lambda: 10
    with pytest.raises(ActionError) as too_big:
        service.send([good, big])
    assert too_big.value.code == "too_big" and service.store.history() == []
    with pytest.raises(ActionError) as nested:
        service.send([tmp_path])                                          # contiene la carpeta del Server
    assert nested.value.code == "bad_folder"


def test_without_connection_it_stays_pending_and_goes_out_when_it_returns(chat, tmp_path):
    service, events, servers = chat()
    online(service, events, servers)
    servers[0].offline = True                                            # se cae la red después de conectar
    saved = service.send([source(tmp_path)])[0]
    wait_until(lambda: service.store.get(saved["id"])["attempts"] >= 1)
    assert service.store.get(saved["id"])["status"] == "pending" and saved["id"] not in servers[0].remote
    servers[0].offline = False
    service._wake_send.set()                                            # vuelve la red
    wait_until(lambda: service.store.get(saved["id"])["status"] == "sent")


def test_a_retry_after_a_lost_reply_does_not_duplicate(chat, tmp_path):
    service, events, servers = chat()
    online(service, events, servers)
    servers[0].lose_reply_once = True                                    # el servidor lo guardó pero la respuesta se perdió
    saved = service.send([source(tmp_path)])[0]
    wait_until(lambda: service.store.get(saved["id"])["attempts"] >= 1)
    service._wake_send.set()
    wait_until(lambda: service.store.get(saved["id"])["status"] == "sent")
    assert len(servers[0].remote) == 1 and service.store.outbox() == []


def test_a_copy_that_disappears_before_leaving_gets_an_error_and_can_be_retried(chat, tmp_path):
    service, events, _ = chat()
    saved = service.send([source(tmp_path, "doc.txt", b"hola")])[0]      # en espera (aún sin hilos)
    copy = Path(saved["attachments"][0]["local_path"])
    copy.unlink()
    service.start()
    failed = wait_until(lambda: next((e for e in events if e.get("error") and e["kind"] == "status"), None))
    assert "doc.txt" in failed["error"] and service.store.outbox() == []
    copy.write_bytes(b"hola otra vez")
    service.retry(saved["id"])
    wait_until(lambda: service.store.get(saved["id"])["status"] == "sent")


def test_everything_that_arrives_is_saved_to_the_server_folder(chat, tmp_path):
    service, events, servers = chat(server_setup=lambda s: s.add_remote("viejo", "peli.mp4", data=b"VIDEO"))
    online(service, events, servers)
    wait_until(lambda: (tmp_path / "Server" / "peli.mp4").exists())
    servers[0].add_remote("nuevo", "cosas.zip", data=b"ZIP")
    wait_until(lambda: FakeRealtime.instances)
    FakeRealtime.instances[-1].changes.put({"type": "INSERT", "table": "messages", "record": {"id": "nuevo"}})
    arrived = wait_for(events, "message", timeout=3)
    assert arrived["incoming"] is True
    wait_until(lambda: (tmp_path / "Server" / "cosas.zip").exists())
    assert service.store.attachment("att-nuevo")["kept"] == 1
    # le dice al servidor que ya están en esta PC (solo informa: nada se borra) y no lo repite
    wait_until(lambda: servers[0].remote["nuevo"].get("received_at") and servers[0].remote["viejo"].get("received_at"))
    confirmed = [i for n, p in servers[0].calls if n == "confirm_messages_received" for i in p["p_ids"]]
    assert sorted(confirmed) == ["nuevo", "viejo"] and "viejo" in servers[0].remote


def test_the_whole_history_is_brought_once(chat):
    service, events, servers = chat(server_setup=lambda s: [s.add_remote(f"m{n:02d}", f"{n}.txt") for n in range(7)],
                                    config=lambda: {"history": 3})
    online(service, events, servers)
    assert len(service.store.history(50)) == 7 and service.store.meta("backfilled") == "1"


def test_a_file_that_is_gone_from_the_cloud_is_not_asked_for_again(chat):
    service, events, servers = chat(server_setup=lambda s: s.add_remote("m", "x.bin", attachments=[
        {"id": "perdido", "storage_path": "user-1/conv-1/m/0_x.bin", "file_name": "x.bin", "mime_type": "a/b",
         "size_bytes": 1}]))
    online(service, events, servers)
    wait_until(lambda: service.store.attachment("perdido")["kept"] == 2)
    assert service.store.unkept() == []


def test_removing_from_the_cloud_keeps_the_copy_on_this_pc(chat, tmp_path):
    service, events, servers = chat()
    online(service, events, servers)
    message_id = sent(service, events, source(tmp_path))
    path = service.store.get(message_id)["attachments"][0]["storage_path"]
    service.remove_cloud(message_id)
    wait_until(lambda: path in servers[0].removed and message_id not in servers[0].remote)
    saved = service.store.get(message_id)
    assert not saved["cloud"] and not saved["deleted"] and Path(saved["attachments"][0]["local_path"]).is_file()
    assert [m["id"] for m in service.history()["messages"]] == [message_id] and service.recycled == []


def test_it_is_not_removed_from_the_cloud_before_this_pc_has_it(chat):
    service, _, _ = chat(env=chat_env.ChatEnv())
    att = {"id": "r1", "storage_path": "u/c/r/0_v.mp4", "file_name": "v.mp4", "mime_type": "video/mp4", "size_bytes": 9}
    service.store.upsert_remote(remote_message("r", [att]))
    with pytest.raises(ActionError) as early:
        service.remove_cloud("r")
    assert early.value.code == "not_saved" and service.store.get("r")["cloud"]


def test_deleting_removes_it_from_the_cloud_and_recycles_the_copy_even_after_being_offline(chat, tmp_path):
    service, events, servers = chat()
    online(service, events, servers)
    original = source(tmp_path)
    message_id = sent(service, events, original)
    copy = service.store.get(message_id)["attachments"][0]["local_path"]
    servers[0].offline = True
    service.delete(message_id)
    wait_for(events, "deleted", id=message_id)
    assert service.recycled == [copy] and original.exists()               # el original del usuario no se toca
    assert service.history()["messages"] == [] and service.store.cloud_deletes()
    servers[0].offline = False
    service._wake_keep.set()
    wait_until(lambda: message_id not in servers[0].remote and not service.store.cloud_deletes())


def test_deleting_something_pending_just_forgets_it(chat, tmp_path):
    service, events, _ = chat(env=chat_env.ChatEnv())
    local = service.send([source(tmp_path)])[0]
    service.delete(local["id"])
    assert service.store.get(local["id"]) is None and service.store.cloud_deletes() == []
    wait_for(events, "deleted", id=local["id"])


@pytest.mark.parametrize("change", [
    {"type": "DELETE", "table": "messages", "record": {}, "old_record": {"id": "a"}},
    {"type": "UPDATE", "table": "messages", "record": {"id": "a", "deleted_at": "2026-10-30T11:00:00Z"}},
])
def test_deleted_from_another_device_stays_on_this_pc(chat, tmp_path, change):
    service, events, servers = chat(server_setup=lambda s: s.add_remote("a", "uno.txt"))
    online(service, events, servers)
    wait_until(lambda: (tmp_path / "Server" / "uno.txt").exists() and FakeRealtime.instances)
    del servers[0].remote["a"]
    FakeRealtime.instances[-1].changes.put(change)
    wait_until(lambda: not service.store.get("a")["cloud"])
    assert [m["id"] for m in service.history()["messages"]] == ["a"] and (tmp_path / "Server" / "uno.txt").exists()
    assert not [e for e in events if e["kind"] == "deleted"]


def test_start_catches_up_and_a_restart_only_asks_for_what_is_new(chat):
    service, events, servers = chat(server_setup=lambda s: (s.add_remote("a"), s.add_remote("b")))
    service.start()
    history = wait_for(events, "history")
    assert [m["id"] for m in history["messages"]] == ["a", "b"]
    first = next(p for n, p in servers[0].calls if n == "list_messages")
    assert first["p_after"] is None
    service.reload()                                                    # se vuelve a conectar (nuevo "servidor")
    wait_until(lambda: len(servers) == 2 and any(n == "list_messages" for n, _ in servers[1].calls))
    assert next(p for n, p in servers[1].calls if n == "list_messages")["p_after"] == service.store.meta("last_created_at") != ""


def test_without_credentials_it_says_what_is_missing_but_still_keeps_files(chat, tmp_path):
    service, events, _ = chat(env=chat_env.ChatEnv())
    service.start()
    info = wait_for(events, "connection", state="unconfigured")
    assert info["missing"] == list(chat_env.REQUIRED) and "SUPABASE_URL" in info["detail"]
    saved = service.send([source(tmp_path)])[0]
    assert service.history()["state"] == "unconfigured" and service.history()["messages"][0]["id"] == saved["id"]
    assert saved["status"] == "pending" and Path(saved["attachments"][0]["local_path"]).is_file()


def test_wrong_credentials_are_reported_not_retried_forever(chat):
    bad = ChatError("invalid_credentials", "Correo o contraseña incorrectos")
    service, events, servers = chat(server_setup=lambda s: setattr(s, "sign_in_error", bad))
    service.start()
    info = wait_for(events, "connection", state="auth_error")
    assert info["detail"] == "Correo o contraseña incorrectos"
    time.sleep(0.1)
    assert len(servers) == 1                                             # espera a que arregles el .env (chat.reload)


def test_opening_revealing_and_the_folder(chat, tmp_path):
    service, events, servers = chat(server_setup=lambda s: s.add_remote("m", "doc.pdf", data=b"%PDF"))
    online(service, events, servers)
    wait_until(lambda: service.store.attachment("att-m")["kept"] == 1)
    service.fetch_attachment("m", "att-m", open=True)
    got = wait_for(events, "attachment", attachment_id="att-m")
    wait_until(lambda: service.opened == [got["path"]])
    asked = len(servers[0].downloads)
    service.reveal("m", "att-m")
    wait_until(lambda: service.revealed == [got["path"]])
    assert len(servers[0].downloads) == asked                           # ya está en el disco: no se baja otra vez
    service.open_folder()
    assert service.opened[-1] == str(tmp_path / "Server")


def test_older_files_are_requested_with_the_cutoff_time(chat):
    service, events, _ = chat(server_setup=lambda s: [s.add_remote(f"m{n}") for n in range(4)])
    service.start()
    wait_for(events, "history")
    cutoff = service.store.history()[2]["sent_at"]
    service.older(cutoff)
    older = wait_for(events, "older")
    assert [m["id"] for m in older["messages"]] == ["m0", "m1"]


def test_clean_removes_from_the_cloud_only_what_this_pc_keeps_in_the_chosen_category(chat, tmp_path):
    service, events, servers = chat()
    online(service, events, servers)
    photo = sent(service, events, source(tmp_path, "foto.png"))
    doc = sent(service, events, source(tmp_path, "nota.txt", b"hola"))
    preview = service.clean(category="images", dry=True)
    assert preview == {"count": 1, "bytes": len(b"\x89PNG-datos")} and service.store.get(photo)["cloud"]
    assert service.clean(category="images")["count"] == 1
    assert not service.store.get(photo)["cloud"] and service.store.get(doc)["cloud"]
    wait_until(lambda: photo not in servers[0].remote and doc in servers[0].remote)
    assert service.clean()["count"] == 1 and service.clean(dry=True)["count"] == 0
    assert service.recycled == []                                                # las copias de la PC se quedan


# ---------- el latido: el móvil sabe si esta PC está encendida ----------

def test_the_pc_says_it_is_still_here_every_few_seconds(chat):
    service, events, servers = chat(beat_every=0.05)
    online(service, events, servers)
    wait_until(lambda: len(servers[0].beats) >= 3)
    first = servers[0].beats[0]
    assert first == {"p_device": "pc", "p_info": {"state": "on", "app": "kyora"}}


def test_the_beat_says_where_the_phone_finds_the_control(chat):
    service, events, servers = chat(beat_every=60)
    service.beat_lan = lambda: {"host": "192.168.1.5", "port": 47821, "key": "k", "v": 1}
    online(service, events, servers)
    wait_until(lambda: servers[0].beats)
    assert servers[0].beats[0]["p_info"]["lan"]["host"] == "192.168.1.5"
    service.stop()
    assert "lan" not in servers[0].beats[-1]["p_info"]  # el «me apago» no la lleva


def test_closing_kyora_sends_a_last_beat_so_the_phone_knows_at_once(chat):
    service, events, servers = chat(beat_every=60)
    online(service, events, servers)
    wait_until(lambda: servers[0].beats)
    service.stop()
    assert servers[0].beats[-1]["p_info"]["state"] == "bye"


def test_without_puente_sql_the_beat_is_not_repeated(chat):
    def broken(server):
        server.beat_error = ChatError("PGRST202", "Could not find the function public.touch_device")

    service, events, servers = chat(server_setup=broken, beat_every=0.02)
    online(service, events, servers)
    time.sleep(0.3)
    assert service._beat_missing
    assert [name for name, _ in servers[0].calls].count("touch_device") == 1


def test_without_a_session_there_is_nothing_to_beat(chat):
    service, events, servers = chat(env=chat_env.ChatEnv(), beat_every=0.02)
    service.start()
    time.sleep(0.2)
    assert not servers


# ---------- el repaso completo: lo que enseña la PC es lo que hay en el servidor ----------

def history_names(service):
    return [a["file_name"] for m in service.store.history(1000) for a in m["attachments"]]


def test_what_the_phone_left_in_its_cloud_folder_becomes_a_normal_envio(chat, tmp_path):
    def setup(server):
        server.uploads["user-1/cloud/1789000000000-Mejoras próximas.md"] = (b"# notas", "text/markdown")
    service, events, servers = chat(server_setup=setup)
    online(service, events, servers)
    server = servers[0]
    wait_until(lambda: "Mejoras próximas.md" in history_names(service))
    message = next(m for m in service.store.history(1000) if m["attachments"][0]["file_name"] == "Mejoras próximas.md")
    assert message["device"] == "movil" and message["sent_at"].startswith("2026-09-")
    assert message["attachments"][0]["storage_path"] == f"user-1/conv-1/{message['id']}/0_Mejoras_proximas.md"
    assert not any(p.startswith("user-1/cloud/") for p in server.uploads)  # ya no queda en cloud/
    wait_until(lambda: service.store.get(message["id"])["attachments"][0]["kept"] == 1)
    assert (tmp_path / "Server" / "Mejoras próximas.md").read_bytes() == b"# notas"
    service.refresh()  # repetir el repaso no lo duplica
    wait_until(lambda: server.calls.count(("list_messages", {"p_conversation_id": "conv-1", "p_before": None,
                                                             "p_limit": 200})) >= 2)
    assert history_names(service).count("Mejoras próximas.md") == 1


def test_an_envio_deleted_elsewhere_keeps_its_pc_copy_as_solo_pc(chat):
    service, events, servers = chat(server_setup=lambda s: s.add_remote("m1", "plano.pdf"))
    online(service, events, servers)
    wait_until(lambda: service.store.get("m1") and service.store.get("m1")["attachments"][0]["kept"] == 1)
    server = servers[0]
    server.remote.pop("m1")  # el móvil lo borró mientras Realtime no avisó
    server.uploads.pop("user-1/conv-1/m1/0_plano.pdf")
    service.refresh()
    wait_until(lambda: not service.store.get("m1")["cloud"])
    assert "plano.pdf" in history_names(service)  # se puede seguir abriendo: está en la PC


def test_an_envio_whose_file_is_gone_from_storage_disappears_if_the_pc_has_no_copy(chat):
    def setup(server):
        server.add_remote("m1", "foto.jpg")
        server.uploads.pop("user-1/conv-1/m1/0_foto.jpg")  # la fila sigue, el archivo no
    service, events, servers = chat(server_setup=setup)
    online(service, events, servers)
    wait_until(lambda: service.store.get("m1") is not None and service.store.get("m1")["deleted"])
    assert "foto.jpg" not in history_names(service)
    wait_for(events, "deleted", id="m1")
