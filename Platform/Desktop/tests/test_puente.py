"""El puente con Claude Code: permisos y preguntas contestados desde el móvil, prompts que continúan la sesión y estado de las sesiones
(con un Supabase falso y sin esperar de verdad)."""
import io
import json

from kyora.chat import env as chat_env
from kyora.chat import puente
from kyora.chat.client import ChatError


class FakePuente:
    """Las funciones de puente.sql: guarda lo que se le pide y contesta lo que el test le prepare."""

    def __init__(self):
        self.remote = True
        self.calls = []
        self.sessions = []
        self.created = []
        self.expired = []
        self.answers = {}            # id -> lo que contestó el móvil (o None si aún no)
        self.answer_after = 0        # contesta tras tantas miradas
        self.prompts = []            # prompts pendientes del móvil
        self.claim_after = 0
        self.remote_off_after = None  # tras tantas miradas al interruptor, se apaga
        self.claim_reports_remote = False  # el puente.sql nuevo cuenta en cada «claim» si el interruptor sigue encendido
        self.claim_remote_off_after = None  # …y tras tantos «claim» sin prompt dice que se apagó
        self._polls = 0
        self._claims = 0
        self._remote_reads = 0
        self.error = None

    def rpc(self, name, payload=None):
        payload = payload or {}
        self.calls.append((name, payload))
        if self.error:
            raise self.error
        if name == "remote_control_get":
            self._remote_reads += 1
            if self.remote_off_after is not None and self._remote_reads > self.remote_off_after:
                return False
            return self.remote
        if name == "claude_session_set":
            self.sessions.append((payload["p_state"], payload["p_detail"], payload["p_project"]))
            return None
        if name == "claude_request_create":
            self.created.append(payload)
            return "req-1"
        if name == "claude_request_poll":
            self._polls += 1
            answer = self.answers.get(payload["p_id"])
            if answer is not None and self._polls > self.answer_after:
                return {"status": "answered", "answer": answer}
            return {"status": "pending", "answer": None}
        if name == "claude_request_expire":
            self.expired.append(payload["p_id"])
            return None
        if name == "claude_prompt_claim":
            self._claims += 1
            if self.prompts and self._claims > self.claim_after:
                return {"id": "x", "text": self.prompts.pop(0), "project": "kyora"}
            if self.claim_reports_remote:
                off = self.claim_remote_off_after is not None and self._claims > self.claim_remote_off_after
                return {"text": None, "remote": self.remote and not off}
            return None
        raise AssertionError(name)


class Clock:
    """Un reloj que avanza solo cuando el puente «duerme» (así esperar 2 minutos no tarda nada)."""

    def __init__(self):
        self.now = 0.0
        self.sleeps = 0

    def __call__(self):
        return self.now

    def sleep(self, seconds):
        self.sleeps += 1
        self.now += seconds


def bridge(server, clock=None):
    clock = clock or Clock()
    return puente.Bridge(server, sleep=clock.sleep, clock=clock), clock


PERMISSION = {"hook_event_name": "PermissionRequest", "session_id": "s1", "cwd": "C:/repos/kyora", "tool_name": "Bash",
              "tool_input": {"command": "npm test", "description": "Corre las pruebas"}}
STOP = {"hook_event_name": "Stop", "session_id": "s1", "cwd": "C:/repos/kyora", "last_assistant_message": "Listo, todo en verde."}
ASK = {"hook_event_name": "PermissionRequest", "session_id": "s1", "cwd": "C:/repos/kyora", "tool_name": "AskUserQuestion",
       "tool_input": {"questions": [{"question": "¿Qué base de datos?", "header": "BD", "multiSelect": False,
                                     "options": [{"label": "SQLite"}, {"label": "Postgres"}]}]}}


# ---------- lo que se cuenta y lo que se contesta ----------

def test_summaries_say_what_claude_wants_to_do():
    assert puente.summary_of("Bash", {"command": "ls", "description": "Lista"}) == "Lista\nls"
    assert puente.summary_of("Edit", {"file_path": "a/b.py"}) == "a/b.py"
    assert puente.summary_of("WebFetch", {"url": "https://x.dev"}) == "https://x.dev"
    assert puente.summary_of("Raro", {"a": 1}) == '{"a": 1}'
    assert len(puente.summary_of("Bash", {"command": "x" * 5000})) <= puente.MAX_SUMMARY + 1


def test_only_a_single_choice_question_can_be_answered_from_the_phone():
    assert puente.question_of(ASK["tool_input"]) == ("¿Qué base de datos?", ["SQLite", "Postgres"])
    assert puente.question_of({"questions": [{"question": "a", "options": [{"label": "x"}], "multiSelect": True}]}) is None
    assert puente.question_of({"questions": [{"question": "a", "options": [{"label": "x"}]}, {"question": "b", "options": []}]}) is None
    assert puente.question_of({}) is None


def test_the_answers_have_the_shape_claude_code_expects():
    assert puente.allow() == {"hookSpecificOutput": {"hookEventName": "PermissionRequest", "decision": {"behavior": "allow"}}}
    assert puente.deny("no")["hookSpecificOutput"]["decision"] == {"behavior": "deny", "message": "no"}
    assert puente.continue_with("sigue")["decision"] == "block"
    assert puente.continue_with("sigue")["reason"].endswith("sigue") and "móvil" in puente.continue_with("sigue")["reason"]


# ---------- permisos ----------

def test_with_the_control_off_a_permission_is_not_even_asked():
    server = FakePuente()
    server.remote = False
    b, clock = bridge(server)
    assert b.permission(PERMISSION) is None
    assert server.created == [] and clock.sleeps == 0


def test_allow_from_the_phone_lets_claude_do_it():
    server = FakePuente()
    server.answers["req-1"] = {"decision": "allow"}
    b, _ = bridge(server)
    assert b.permission(PERMISSION) == puente.allow()
    request = server.created[0]
    assert request["p_kind"] == "permission" and request["p_tool"] == "Bash" and request["p_project"] == "kyora"
    assert "npm test" in request["p_summary"]
    assert [s for s, _, _ in server.sessions] == ["asking", "working"]


def test_deny_from_the_phone_denies_with_a_reason():
    server = FakePuente()
    server.answers["req-1"] = {"decision": "deny"}
    result = bridge(server)[0].permission(PERMISSION)
    assert result["hookSpecificOutput"]["decision"]["behavior"] == "deny"
    assert "móvil" in result["hookSpecificOutput"]["decision"]["message"]


def test_leaving_it_to_the_pc_decides_nothing():
    server = FakePuente()
    server.answers["req-1"] = {"decision": "delegate"}
    assert bridge(server)[0].permission(PERMISSION) is None


def test_it_waits_for_the_answer_and_gives_up_after_the_time_limit():
    server = FakePuente()
    server.answers["req-1"] = {"decision": "allow"}
    server.answer_after = 3
    b, clock = bridge(server)
    assert b.permission(PERMISSION) == puente.allow() and clock.sleeps == 3
    silent = FakePuente()
    b2, clock2 = bridge(silent)
    assert b2.permission(PERMISSION, wait=10) is None
    assert silent.expired == ["req-1"] and clock2.now >= 10          # caducó: la decide quien está en la PC


def test_a_choice_question_is_answered_with_the_chosen_option():
    server = FakePuente()
    server.answers["req-1"] = {"option": "Postgres"}
    result = bridge(server)[0].permission(ASK)
    decision = result["hookSpecificOutput"]["decision"]
    assert decision["behavior"] == "allow"
    assert decision["updatedInput"]["answers"] == {"¿Qué base de datos?": "Postgres"}
    assert decision["updatedInput"]["questions"] == ASK["tool_input"]["questions"]
    request = server.created[0]
    assert request["p_kind"] == "question" and request["p_options"] == ["SQLite", "Postgres"]


def test_a_question_that_cannot_be_answered_from_the_phone_does_not_make_the_pc_wait():
    server = FakePuente()
    event = {**ASK, "tool_input": {"questions": [{"question": "a", "options": [{"label": "x"}], "multiSelect": True}]}}
    b, clock = bridge(server)
    assert b.permission(event) is None
    assert server.created == [] and clock.sleeps == 0


# ---------- continuar la sesión con un prompt del móvil ----------

def test_with_the_control_off_the_turn_just_ends_and_the_session_is_idle():
    server = FakePuente()
    server.remote = False
    b, clock = bridge(server)
    assert b.stop(STOP) is None
    assert server.sessions == [("idle", "Listo, todo en verde.", "kyora")] and clock.sleeps == 0


def test_a_prompt_from_the_phone_continues_the_session():
    server = FakePuente()
    server.prompts = ["ahora sube la versión"]
    result = bridge(server)[0].stop(STOP)
    assert result["decision"] == "block" and result["reason"].endswith("ahora sube la versión")
    assert [s for s, _, _ in server.sessions] == ["waiting", "working"]
    assert ("claude_prompt_claim", {"p_session": "s1"}) in server.calls


def test_it_waits_for_a_prompt_and_when_none_comes_the_turn_ends_as_always():
    server = FakePuente()
    server.prompts = ["tarde"]
    server.claim_after = 4
    b, clock = bridge(server)
    assert b.stop(STOP)["reason"].endswith("tarde") and clock.sleeps == 4
    quiet = FakePuente()
    b2, clock2 = bridge(quiet)
    assert b2.stop(STOP, wait=20) is None
    assert [s for s, _, _ in quiet.sessions] == ["waiting", "idle"] and clock2.now >= 20


def test_turning_the_control_off_while_waiting_frees_the_session():
    server = FakePuente()
    server.remote_off_after = 1                          # tras la primera lectura se apaga
    b, clock = bridge(server)
    assert b.stop(STOP, wait=1000) is None
    assert clock.now < 1000                              # no esperó todo el tiempo
    assert server.sessions[-1][0] == "idle"


def test_the_new_server_frees_a_waiting_session_within_one_poll_of_turning_the_control_off():
    server = FakePuente()
    server.claim_reports_remote = True
    server.claim_remote_off_after = 2                    # el 3.er «claim» ya dice «apagado»
    b, clock = bridge(server)
    assert b.stop(STOP, wait=1000) is None
    assert clock.sleeps == 2 and server.sessions[-1][0] == "idle"
    assert [n for n, _ in server.calls].count("remote_control_get") == 1   # solo la lectura inicial: no hace falta mirar aparte


def test_a_waiting_session_repeats_that_it_is_still_waiting_so_a_dead_wait_is_told_apart():
    server = FakePuente()
    b, clock = bridge(server)
    assert b.stop(STOP, wait=70) is None
    states = [s for s, _, _ in server.sessions]
    assert states[0] == "waiting" and states[-1] == "idle"
    assert states.count("waiting") >= 3                  # el primero y uno cada 20 s


class FailingClaim(FakePuente):
    """El servidor se cae mientras la sesión espera (el aviso de «inactiva» también puede fallar: no debe romper nada)."""

    def rpc(self, name, payload=None):
        if name == "claude_prompt_claim":
            self.calls.append((name, payload or {}))
            raise ChatError("offline", "sin red")
        return super().rpc(name, payload)


def test_if_the_wait_breaks_the_session_is_left_idle_not_waiting():
    server = FailingClaim()
    b, _ = bridge(server)
    try:
        b.stop(STOP)
    except ChatError:
        pass
    assert [s for s, _, _ in server.sessions] == ["waiting", "idle"]


def test_if_even_marking_it_idle_fails_nothing_extra_is_raised():
    server = FailingClaim()
    original = server.rpc
    state = {"sets": 0}

    def rpc(name, payload=None):
        if name == "claude_session_set":
            state["sets"] += 1
            if state["sets"] > 1:
                raise ChatError("offline", "sin red")
        return original(name, payload)

    server.rpc = rpc
    b, _ = bridge(server)
    try:
        b.stop(STOP)
    except ChatError as err:
        assert "sin red" in str(err)                     # el error de siempre sube (el hook lo traga); el de «inactiva» no lo tapa


def test_the_prompt_asks_claude_to_do_only_that_and_stop():
    reason = puente.continue_with("sube la versión")["reason"]
    assert reason.endswith("sube la versión") and "solo lo que pide" in reason


def test_a_phone_prompt_does_not_keep_the_pc_waiting_for_long():
    assert puente.WAIT_PROMPT <= 600                     # esperar un prompt no puede dejar la PC «ocupada» media hora


# ---------- la entrada del hook ----------

def run(event, server, argv=(), spawned=None):
    out = []
    code = puente.main(list(argv), stdin=io.StringIO(json.dumps(event)), out=out.append, connector=lambda: server if server is not None else None,
                       spawn=(spawned.append if spawned is not None else (lambda e: None)))
    return code, out


def test_main_prints_the_decision_for_claude_code(monkeypatch):
    server = FakePuente()
    server.answers["req-1"] = {"decision": "allow"}
    monkeypatch.setattr(puente.time, "sleep", lambda s: None)
    code, out = run(PERMISSION, server)
    assert code == 0 and json.loads(out[0]) == puente.allow()


def test_main_sends_status_events_to_a_separate_process_without_waiting():
    spawned = []
    server = FakePuente()
    code, out = run({"hook_event_name": "UserPromptSubmit", "session_id": "s1", "cwd": "C:/x/kyora"}, server, spawned=spawned)
    assert code == 0 and out == [] and server.calls == []
    assert spawned and spawned[0]["hook_event_name"] == "UserPromptSubmit"


def test_the_separate_process_writes_the_state():
    server = FakePuente()
    run({"hook_event_name": "UserPromptSubmit", "session_id": "s1", "cwd": "C:/x/kyora"}, server, argv=["--estado-evento"])
    run({"hook_event_name": "SessionEnd", "session_id": "s1", "cwd": "C:/x/kyora"}, server, argv=["--estado-evento"])
    assert [s for s, _, _ in server.sessions] == ["working", "ended"]


def test_no_failure_ever_reaches_claude_code():
    server = FakePuente()
    server.error = ChatError("PGRST202", "Could not find the function public.remote_control_get")
    assert run(PERMISSION, server) == (0, [])
    assert run(STOP, server) == (0, [])
    assert run(PERMISSION, None) == (0, [])                                    # sin sesión con Supabase
    assert puente.main([], stdin=io.StringIO("esto no es json"), out=print) == 0
    assert run({"hook_event_name": "Notification"}, server) == (0, [])        # otros eventos: nada


def test_connect_needs_the_env_and_a_session():
    class Client:
        def __init__(self, env):
            self.env = env

        def sign_in(self):
            raise ChatError("invalid_credentials", "mal")

    ready = chat_env.ChatEnv(url="https://a.supabase.co", anon_key="k", email="a@b.c", password="p", device="pc")
    assert puente.connect(env=chat_env.ChatEnv(), client_factory=Client) is None
    assert puente.connect(env=ready, client_factory=Client) is None
    assert puente.connect(env=ready, client_factory=lambda env: type("Ok", (), {"sign_in": lambda self: None})()) is not None


# ---------- volver a conectar una sesión inactiva ----------

class FakeOrphans(FakePuente):
    """`claude_prompt_orphans` (lo que ninguna sesión recogería sola) además de lo de siempre."""

    def __init__(self, orphans=()):
        super().__init__()
        self.orphans = list(orphans)

    def rpc(self, name, payload=None):
        if name == "claude_prompt_orphans":
            self.calls.append((name, payload or {}))
            return list(self.orphans) if self.remote else []
        return super().rpc(name, payload)


class FakeChild:
    def __init__(self, running=True):
        self.running = running

    def poll(self):
        return None if self.running else 0


class Spawner:
    def __init__(self, fail=False):
        self.runs = []
        self.children = []
        self.fail = fail

    def __call__(self, command, **kwargs):
        if self.fail:
            raise OSError("no se pudo")
        self.runs.append((command, kwargs))
        child = FakeChild()
        self.children.append(child)
        return child


ORPHAN = {"session_id": "s9", "project": "kyora", "cwd": "C:/repos/kyora", "created_at": "2026-12-06T10:00:00Z"}


def resumer(server, spawner, claude="C:/bin/claude.exe"):
    return puente.Resumer(server, claude=claude, popen=spawner, is_dir=lambda path: True)


def test_a_prompt_for_an_idle_session_resumes_that_same_session_with_the_phone_prompt():
    server = FakeOrphans([ORPHAN])
    server.prompts = ["sigue con la prueba"]
    spawn = Spawner()
    assert resumer(server, spawn).tick() == ["s9"]
    command, kwargs = spawn.runs[0]
    assert command[:4] == ["C:/bin/claude.exe", "-p", "--resume", "s9"]
    assert command[4].endswith("sigue con la prueba") and command[4].startswith(puente.FROM_PHONE)
    assert kwargs["cwd"] == "C:/repos/kyora"
    assert ("working", "", "kyora") in server.sessions  # el móvil ve que ya trabaja


def test_nothing_is_resumed_with_the_control_off_or_when_the_prompt_was_already_taken():
    off = FakeOrphans([ORPHAN])
    off.remote = False
    spawn = Spawner()
    assert resumer(off, spawn).tick() == []
    taken = FakeOrphans([ORPHAN])  # otra sesión (o el hook) se llevó el prompt antes: el «claim» no devuelve nada
    assert resumer(taken, spawn).tick() == []
    assert spawn.runs == []


def test_a_session_that_is_still_being_resumed_is_not_resumed_twice():
    server = FakeOrphans([ORPHAN])
    server.prompts = ["uno", "dos"]
    spawn = Spawner()
    r = resumer(server, spawn)
    assert r.tick() == ["s9"]
    assert r.tick() == []  # el proceso sigue vivo: ya esperará él el siguiente prompt
    spawn.children[0].running = False
    assert r.tick() == ["s9"]
    assert len(spawn.runs) == 2


def test_without_claude_code_nothing_is_claimed_and_a_failed_start_leaves_the_session_idle():
    server = FakeOrphans([ORPHAN])
    server.prompts = ["hola"]
    assert puente.Resumer(server, claude=None, find=lambda: None).tick() == []
    assert server.prompts == ["hola"]  # el prompt sigue pendiente: no se pierde
    assert puente.Resumer(server, claude="claude", popen=Spawner(fail=True), is_dir=lambda p: True).tick() == []
    assert server.sessions[-1][0] == "idle"


def test_find_claude_looks_at_the_override_the_path_and_the_vscode_extension(tmp_path):
    exe = tmp_path / "mi-claude.exe"
    exe.write_text("")
    assert puente.find_claude({"KYORA_CLAUDE": str(exe)}, which=lambda n: None, home=tmp_path / "x") == str(exe)
    assert puente.find_claude({}, which=lambda n: "C:/path/claude" if n == "claude" else None, home=tmp_path / "x") == "C:/path/claude"
    for version in ("2.1.9", "2.1.10"):
        folder = tmp_path / ".vscode" / "extensions" / f"anthropic.claude-code-{version}-win32-x64" / "resources" / "native-binary"
        folder.mkdir(parents=True)
        (folder / "claude.exe").write_text("")
    found = puente.find_claude({}, which=lambda n: None, home=tmp_path)
    assert "claude-code-2.1.10" in found  # la versión más alta (por números, no por letras)
    assert puente.find_claude({}, which=lambda n: None, home=tmp_path / "otra") is None


# ---------- CLAUDE en el móvil: modelo, traspaso y chats nuevos ----------

def test_a_prompt_that_asks_for_another_model_frees_the_waiting_session():
    class Handover(FakePuente):
        def rpc(self, name, payload=None):
            if name == "claude_prompt_claim":
                self.calls.append((name, payload or {}))
                return {"text": None, "handover": True, "remote": True}
            return super().rpc(name, payload)

    server = Handover()
    b, _ = bridge(server)
    assert b.stop(STOP) is None
    assert server.sessions[-1][0] == "idle"  # inactiva: Kyora de escritorio la reanuda con el modelo nuevo


def test_the_model_is_only_sent_when_known():
    server = FakePuente()
    b, _ = bridge(server)
    b.set_state({"session_id": "s1", "cwd": "C:/repos/kyora"}, "idle")
    b.set_state({"session_id": "s1", "cwd": "C:/repos/kyora"}, "working", "", "claude-opus-5-5")
    assert "p_model" not in server.calls[0][1]
    assert server.calls[1][1]["p_model"] == "claude-opus-5-5"


def test_resuming_for_a_new_model_claims_without_handover_and_passes_the_model():
    server = FakeOrphans([{**ORPHAN, "model": "claude-sonnet-5-5"}])
    server.prompts = ["ahora con sonnet"]
    spawn = Spawner()
    assert resumer(server, spawn).tick() == ["s9"]
    claim = next(p for n, p in server.calls if n == "claude_prompt_claim")
    assert claim["p_resume"] is True
    command = spawn.runs[0][0]
    assert command[:6] == ["C:/bin/claude.exe", "-p", "--resume", "s9", "--model", "claude-sonnet-5-5"]


class FakeFresh(FakePuente):
    def __init__(self, fresh=()):
        super().__init__()
        self.fresh = list(fresh)
        self.taken = []

    def rpc(self, name, payload=None):
        payload = payload or {}
        if name == "claude_prompt_fresh":
            self.calls.append((name, payload))
            return [f for f in self.fresh if f["id"] not in [t[0] for t in self.taken]]
        if name == "claude_prompt_take":
            self.calls.append((name, payload))
            item = next((f for f in self.fresh if f["id"] == payload["p_id"]), None)
            if item is None or any(t[0] == payload["p_id"] for t in self.taken):
                return None
            self.taken.append((payload["p_id"], payload["p_session"]))
            return item["text"]
        return super().rpc(name, payload)


def test_a_new_chat_from_the_phone_starts_a_session_with_its_own_id_and_model():
    server = FakeFresh([{"id": "r1", "session_id": None, "project": "web", "cwd": "C:/repos/web", "model": "claude-opus-5-5",
                         "text": "crea el README"}])
    spawn = Spawner()
    r = resumer(server, spawn)
    assert r.launch(new_id=lambda: "11111111-2222-3333-4444-555555555555") == ["11111111-2222-3333-4444-555555555555"]
    command, kwargs = spawn.runs[0]
    assert command[:6] == ["C:/bin/claude.exe", "-p", "--session-id", "11111111-2222-3333-4444-555555555555", "--model",
                           "claude-opus-5-5"]
    assert command[6] == puente.FROM_PHONE + "crea el README"
    assert kwargs["cwd"] == "C:/repos/web"
    assert server.taken == [("r1", "11111111-2222-3333-4444-555555555555")]
    assert server.sessions[0][0] == "working"
    assert r.launch() == []  # ya se lo llevó: no se abre dos veces


def test_an_old_chat_is_reopened_and_a_missing_project_folder_expires_the_prompt():
    server = FakeFresh([{"id": "r1", "session_id": "s5", "project": "web", "cwd": "C:/repos/web", "model": "", "text": "sigue"},
                        {"id": "r2", "session_id": None, "project": "x", "cwd": "C:/no/existe", "model": "", "text": "hola"}])
    spawn = Spawner()
    r = puente.Resumer(server, claude="claude", popen=spawn, is_dir=lambda p: p == "C:/repos/web")
    assert r.launch() == ["s5"]
    assert spawn.runs[0][0] == ["claude", "-p", "--resume", "s5", puente.FROM_PHONE + "sigue"]
    assert server.expired == ["r2"]
