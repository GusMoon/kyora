"""Los avisos de Claude Code al móvil: qué se manda en cada evento del hook, la cola sin red y el envío (sin red de
verdad)."""
import io
import json

from kyora.chat import claude_notify as cn
from kyora.chat.client import ChatError
from kyora.chat.env import ChatEnv

ENV = ChatEnv(url="https://x.supabase.co", anon_key="k", email="a@b.c", password="p")


def transcript(tmp_path, *entries):
    path = tmp_path / "sesion.jsonl"
    path.write_text("\n".join(json.dumps(e) for e in entries) + "\nno es json\n", encoding="utf-8")
    return str(path)


def assistant(*parts):
    return {"type": "assistant", "message": {"role": "assistant", "content": list(parts)}}


class Client:
    """Supabase falso: apunta las llamadas; `fail` es el error que da al enviar."""

    def __init__(self, env, fail=None):
        self.calls, self.fail = [], fail

    def sign_in(self):
        self.calls.append(("sign_in", None))

    def rpc(self, name, payload=None):
        self.calls.append((name, payload))
        if name == "ensure_default_conversation":
            return "conv-claude"
        if self.fail:
            raise self.fail
        return {"id": payload["p_id"], "status": "sent"}

    def sent(self):
        return [p for n, p in self.calls if n == "send_message"]


def test_the_last_text_of_claude_is_read_from_the_transcript(tmp_path):
    path = transcript(tmp_path, {"type": "user", "message": {"role": "user", "content": "hola"}},
                      assistant({"type": "text", "text": "Primero"}),
                      assistant({"type": "text", "text": "Listo: **todo** pasa."}, {"type": "tool_use", "name": "x"}),
                      assistant({"type": "tool_use", "name": "Bash"}))
    assert cn.last_text(path) == "Listo: **todo** pasa."
    assert cn.last_text(tmp_path / "no-existe.jsonl") == "" and cn.last_text(None) == ""


def test_stop_sends_the_project_and_the_last_text_tidied(tmp_path):
    path = transcript(tmp_path, assistant({"type": "text", "text": "Hecho: `pytest` pasa.\n\n\n\nFin " + "x" * 5000}))
    text = cn.build({"hook_event_name": "Stop", "cwd": "C:\\repositories\\kyora", "transcript_path": path})
    title, body = text.split("\n\n", 1)
    assert title == "kyora · terminó" and body.startswith("Hecho: pytest pasa.\n\nFin")
    assert len(body) <= cn.MAX_TEXT + 1 and body.endswith("…")
    # el «Stop» que cierra un turno empezado por un prompt del móvil también avisa: es la respuesta que el móvil espera
    reply = cn.build({"hook_event_name": "Stop", "cwd": "C:\\p", "stop_hook_active": True, "last_assistant_message": "Subí la versión."})
    assert reply == "p · terminó\n\nSubí la versión."
    assert cn.build({"hook_event_name": "Stop", "cwd": ""}) == "Claude Code · terminó"


def test_only_permission_notifications_are_sent():
    ask = {"hook_event_name": "Notification", "cwd": "C:\\web", "message": "Claude needs your permission to use Bash"}
    assert cn.build(ask) == "web · pide permiso\n\nClaude needs your permission to use Bash"
    assert cn.build({**ask, "notification_type": "idle_prompt", "message": "Claude is waiting for your input"}) is None
    assert cn.build({**ask, "notification_type": "permission_prompt", "message": "Permiso"}).startswith("web · pide")
    assert cn.build({"hook_event_name": "SubagentStop"}) is None


def test_notices_are_sent_in_order_to_the_claude_conversation(tmp_path):
    folder = tmp_path / cn.OUTBOX
    ticks = iter(range(1, 10))
    cn.queue("primero", folder, clock=lambda: next(ticks))
    cn.queue("segundo", folder, clock=lambda: next(ticks))
    client = Client(ENV)
    assert cn.deliver(folder, env=ENV, client_factory=lambda env: client) == 2
    assert ("ensure_default_conversation", {"p_name": "Claude"}) in client.calls
    sent = client.sent()
    assert [p["p_body"] for p in sent] == ["primero", "segundo"]
    assert all(p["p_device"] == "claude" and p["p_attachments"] == [] and p["p_conversation_id"] == "conv-claude"
               for p in sent)
    assert list(folder.iterdir()) == []


def test_without_network_they_wait_and_a_rejected_one_is_dropped(tmp_path):
    folder = tmp_path / cn.OUTBOX
    cn.queue("sin red", folder)
    offline = Client(ENV, fail=ChatError("offline", "Sin conexión", retryable=True))
    assert cn.deliver(folder, env=ENV, client_factory=lambda env: offline) == 0
    assert [p.suffix for p in folder.iterdir()] == [".json"]                   # se queda para la próxima
    refused = Client(ENV, fail=ChatError("22023", "attachments_required"))
    assert cn.deliver(folder, env=ENV, client_factory=lambda env: refused) == 0
    assert list(folder.iterdir()) == []                                       # rechazado: no se reintenta siempre


def test_without_credentials_nothing_is_sent_and_the_queue_is_capped(tmp_path):
    folder = tmp_path / cn.OUTBOX
    for i in range(cn.MAX_PENDING + 5):
        cn.queue(f"aviso {i}", folder, clock=lambda i=i: i)
    assert len(list(folder.glob("*.json"))) == cn.MAX_PENDING
    assert cn.deliver(folder, env=ChatEnv(), client_factory=Client) == 0
    assert cn.deliver(tmp_path / "no-existe", env=ENV, client_factory=Client) == 0


def test_the_hook_queues_and_hands_the_sending_to_another_process(tmp_path, monkeypatch):
    monkeypatch.setattr(cn, "outbox_path", lambda data_dir=None: tmp_path / cn.OUTBOX)
    spawned = []
    monkeypatch.setattr(cn, "spawn_delivery", lambda: spawned.append(True))
    event = {"hook_event_name": "Notification", "cwd": "C:\\kyora", "message": "needs your permission"}
    assert cn.main([], stdin=io.StringIO(json.dumps(event))) == 0
    assert spawned and len(list((tmp_path / cn.OUTBOX).glob("*.json"))) == 1
    said = []
    assert cn.main(["--dry-run"], stdin=io.StringIO(json.dumps({"hook_event_name": "Stop", "cwd": "C:\\a"})),
                   out=said.append) == 0
    assert said == ["a · terminó"]
    assert cn.main([], stdin=io.StringIO("esto no es json")) == 0                # nunca rompe Claude Code
