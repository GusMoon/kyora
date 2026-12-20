"""El puente entre Claude Code (en esta PC) y el móvil: estado de las sesiones, prompts y permisos (ver Docs/COMANDOS.md, «Control de
Claude Code desde el móvil», y Server/supabase/puente.sql).

Claude Code llama a este módulo con sus «hooks» (en `~/.claude/settings.json`, para todos los proyectos). Cada evento llega como JSON por la
entrada estándar y, si hay que decidir algo, la decisión sale como JSON por la salida estándar:

- **PermissionRequest**: Claude va a pedir permiso (o hacer una pregunta). Si el «Control desde el móvil» está encendido, se manda al móvil y
  **se espera** a que se conteste: *Aceptar* → permite; *Denegar* → deniega; *En la PC*, o sin respuesta a tiempo → no decide y sale el
  diálogo de siempre. Una pregunta con opciones (AskUserQuestion) se contesta con la opción elegida.
- **Stop**: Claude terminó su turno. Con el control encendido, la sesión queda «esperando» tu prompt: si llega uno del móvil, se devuelve
  como `{"decision": "block", "reason": …}` y Claude sigue con eso como siguiente instrucción. Sin prompt a tiempo, termina como siempre.
- **SessionStart / UserPromptSubmit / SessionEnd**: solo apuntan qué hace la sesión (no esperan nada; salen aparte).

Con el control apagado los hooks que esperan salen al instante: Claude Code va exactamente como sin ellos. **Nada de aquí debe romper
Claude Code**: cualquier fallo (sin red, sin `puente.sql`) acaba sin decisión y con código 0.

    pythonw tools\\puente_claude.py              (lo que ejecuta el hook: lee el evento por la entrada estándar)
    python tools\\puente_claude.py --estado      (dice si el puente funciona: sesión, interruptor y presencia)
"""
import json
import logging
import os
import re
import shutil
import subprocess
import sys
import time
import uuid
from pathlib import Path

from kyora import config as app_config
from kyora.chat import env as chat_env
from kyora.chat import projects
from kyora.chat.client import ChatError, SupabaseClient

log = logging.getLogger("kyora.chat")

POLL = 2.0  # cada cuántos segundos se mira si el móvil contestó
RECHECK = 10  # cada cuántas vueltas se vuelve a mirar si el interruptor sigue encendido
WAIT_PERMISSION = 120  # lo más que espera una respuesta del móvil a un permiso (el timeout del hook debe ser mayor)
WAIT_PROMPT = 600  # lo más que espera un prompt del móvil tras terminar un turno (idem). Mientras espera, Claude Code en la PC se ve
#                    «ocupado» (pero no gasta tokens): por eso es corto y apagar «Control móvil» lo suelta en ~2 s
HEARTBEAT = 20  # cada cuántos segundos una sesión que espera repite «sigo esperando» (el servidor la da por muerta a los 90 s sin avisar)
MAX_SUMMARY = 700
DETACHED = 0x00000008 | 0x08000000  # DETACHED_PROCESS | CREATE_NO_WINDOW
# Lo que Claude lee antes del prompt: de dónde viene y que no se alargue (cada vuelta extra de trabajo son tokens)
FROM_PHONE = ("[Mensaje del usuario, escrito desde su móvil. Haz solo lo que pide y detente al terminar: no empieces otras tareas por tu cuenta "
              "ni sigas explorando.] ")


# ---------------------------------------------------------------- lo que se cuenta de un evento

def project_of(event):
    """El proyecto de la sesión: el repositorio en el que se trabaja (una sesión en `kyora/Platform/Mobile` es de `kyora`)."""
    return projects.project_name(event.get("cwd") or "") or "Claude Code"


def summary_of(tool, tool_input):
    """Una línea (o pocas) que diga qué quiere hacer Claude, para enseñarla en el móvil."""
    data = tool_input if isinstance(tool_input, dict) else {}
    if tool == "Bash":
        text = str(data.get("command") or "")
        if data.get("description"):
            text = f"{data['description']}\n{text}"
    elif tool in ("Edit", "Write", "MultiEdit", "NotebookEdit", "Read"):
        text = str(data.get("file_path") or data.get("notebook_path") or "")
    elif tool in ("WebFetch", "WebSearch"):
        text = str(data.get("url") or data.get("query") or "")
    elif tool == "AskUserQuestion":
        text = "\n".join(str(q.get("question") or "") for q in data.get("questions") or () if isinstance(q, dict))
    else:
        text = json.dumps(data, ensure_ascii=False) if data else ""
    text = text.strip()
    return text if len(text) <= MAX_SUMMARY else text[:MAX_SUMMARY].rstrip() + "…"


def question_of(tool_input):
    """(pregunta, [opciones]) de un AskUserQuestion, o None si no trae opciones que se puedan elegir desde el móvil."""
    questions = (tool_input or {}).get("questions") if isinstance(tool_input, dict) else None
    if not questions or not isinstance(questions[0], dict):
        return None
    first = questions[0]
    labels = [str(o.get("label")) for o in first.get("options") or () if isinstance(o, dict) and o.get("label")]
    if not labels or len(questions) > 1 or first.get("multiSelect"):
        return None  # varias preguntas o varias respuestas: eso se contesta en la PC
    return str(first.get("question") or ""), labels


# ---------------------------------------------------------------- lo que se le contesta a Claude Code

def allow(updated_input=None):
    decision = {"behavior": "allow"}
    if updated_input is not None:
        decision["updatedInput"] = updated_input
    return {"hookSpecificOutput": {"hookEventName": "PermissionRequest", "decision": decision}}


def deny(message):
    return {"hookSpecificOutput": {"hookEventName": "PermissionRequest", "decision": {"behavior": "deny", "message": message}}}


def continue_with(prompt):
    return {"decision": "block", "reason": FROM_PHONE + prompt}


# ---------------------------------------------------------------- el puente

class Bridge:
    """Habla con Supabase por las funciones de `puente.sql`. `sleep` y `clock` se pueden cambiar (las pruebas no esperan de verdad)."""

    def __init__(self, client, sleep=time.sleep, clock=time.monotonic, poll=POLL):
        self.client = client
        self._sleep = sleep
        self._clock = clock
        self._poll = poll

    def remote_on(self):
        return self.client.rpc("remote_control_get") is True

    def set_state(self, event, state, detail="", model=""):
        params = {"p_session": str(event.get("session_id") or "sin-sesion"), "p_project": project_of(event),
                  "p_cwd": str(event.get("cwd") or ""), "p_state": state, "p_detail": detail or ""}
        model = model or (event.get("model") if isinstance(event.get("model"), str) else "")
        if model:  # el modelo solo se manda si se sabe (y así un `puente.sql` viejo, sin `p_model`, sigue sirviendo)
            params["p_model"] = model
        self.client.rpc("claude_session_set", params)

    # ---- permisos y preguntas

    def permission(self, event, wait=WAIT_PERMISSION):
        """La decisión para un PermissionRequest, o None si no se decide aquí (control apagado, «En la PC», sin respuesta)."""
        if not self.remote_on():
            return None
        tool, tool_input = str(event.get("tool_name") or ""), event.get("tool_input")
        asked = question_of(tool_input) if tool == "AskUserQuestion" else None
        if tool == "AskUserQuestion" and asked is None:  # varias preguntas o respuestas: solo se contestan en la PC, sin hacerla esperar
            return None
        self.set_state(event, "asking", tool)
        request = self.client.rpc("claude_request_create", {
            "p_kind": "question" if asked else "permission", "p_session": str(event.get("session_id") or ""),
            "p_project": project_of(event), "p_tool": tool, "p_summary": asked[0] if asked else summary_of(tool, tool_input),
            "p_options": asked[1] if asked else [], "p_ttl_seconds": int(wait) + 30})
        answer = self._wait_for(request, wait)
        if answer is None:  # nadie contestó a tiempo: que decida quien está en la PC
            self.client.rpc("claude_request_expire", {"p_id": request})
            self.set_state(event, "working", "")
            return None
        decision = (answer or {}).get("decision")
        option = (answer or {}).get("option")
        self.set_state(event, "working", "")
        if asked and option in asked[1]:
            return allow({**tool_input, "answers": {asked[0]: option}})
        if decision == "allow":
            return allow()
        if decision == "deny":
            return deny("El usuario lo denegó desde su móvil.")
        return None  # «En la PC»

    def _wait_for(self, request, wait):
        """La respuesta del móvil a una petición ({...}), o None si caducó o pasó el tiempo. Una respuesta vacía es {} (delegar)."""
        deadline = self._clock() + wait
        while True:
            state = self.client.rpc("claude_request_poll", {"p_id": request}) or {}
            status = state.get("status")
            if status == "answered":
                return state.get("answer") or {}
            if status in ("expired", "consumed") or self._clock() >= deadline:
                return None
            self._sleep(self._poll)

    # ---- esperar un prompt al terminar un turno

    def stop(self, event, wait=WAIT_PROMPT):
        """El prompt del móvil que Claude debe seguir (como respuesta de hook), o None para terminar el turno como siempre."""
        text = str(event.get("last_assistant_message") or "").strip()
        detail = (text[:200] + "…") if len(text) > 200 else text
        if not self.remote_on():
            self.set_state(event, "idle", detail)
            return None
        session = str(event.get("session_id") or "")
        self.set_state(event, "waiting", detail)
        deadline = self._clock() + wait
        beat = self._clock() + HEARTBEAT
        turns = 0
        delivered = False
        try:
            while True:
                claimed = self.client.rpc("claude_prompt_claim", {"p_session": session})
                if isinstance(claimed, dict) and claimed.get("handover"):
                    # el móvil pide otro modelo: se suelta la sesión (queda inactiva) y Kyora de escritorio la reanuda con ese modelo
                    return None
                if claimed and claimed.get("text"):
                    delivered = True
                    self.set_state(event, "working", "")
                    return continue_with(str(claimed["text"]))
                turns += 1
                # `puente.sql` nuevo dice en la misma respuesta si el interruptor sigue encendido; con el viejo se mira cada RECHECK vueltas
                remote = claimed.get("remote") if isinstance(claimed, dict) else None
                if remote is None and turns % RECHECK == 0:
                    remote = self.remote_on()
                if self._clock() >= deadline or remote is False:
                    return None
                if self._clock() >= beat:  # «sigo esperando»: así una espera que murió se distingue de una viva
                    self.set_state(event, "waiting", detail)
                    beat = self._clock() + HEARTBEAT
                self._sleep(self._poll)
        finally:
            if not delivered:  # cualquier salida sin prompt (se acabó la espera, se apagó el control, falló la red…) deja la sesión inactiva
                try:
                    self.set_state(event, "idle", detail)
                except Exception:
                    log.debug("Puente: no pude marcar la sesión como inactiva", exc_info=True)


# ---------------------------------------------------------------- volver a conectar una sesión inactiva

RESUME_POLL = 3.0  # cada cuántos segundos se buscan prompts del móvil para sesiones que nadie espera
RESUME_FLAGS = ["-p", "--resume"]


def find_claude(environ=None, which=shutil.which, home=None):
    """El ejecutable de Claude Code: `KYORA_CLAUDE` si lo dice, el del PATH, `~/.local/bin` o el de la extensión de VS Code más nueva."""
    environ = os.environ if environ is None else environ
    given = environ.get("KYORA_CLAUDE")
    if given and Path(given).is_file():
        return str(given)
    for name in ("claude", "claude.exe"):
        found = which(name)
        if found:
            return found
    home = Path(home) if home else Path.home()
    for name in ("claude.exe", "claude"):
        local = home / ".local" / "bin" / name
        if local.is_file():
            return str(local)
    def version(path):  # «2.1.10» es más nueva que «2.1.9»: se compara por números, no por letras
        found = re.search(r"claude-code-(\d+(?:\.\d+)*)", str(path))
        return tuple(int(n) for n in found.group(1).split(".")) if found else ()

    extensions = sorted((home / ".vscode" / "extensions").glob("anthropic.claude-code-*/resources/native-binary/claude*"), key=version, reverse=True)
    return str(extensions[0]) if extensions else None


class Resumer:
    """Vuelve a conectar sesiones de Claude Code que ya no esperan.

    Si el «Control móvil» se apagó, el hook `Stop` se soltó y la sesión quedó inactiva: al encenderlo otra vez nada espera un prompt, y antes había
    que escribir algo en la PC para que Claude volviera a esperar. Ahora, si llega un prompt para una sesión inactiva (`claude_prompt_orphans`),
    Kyora de escritorio lo recoge y **reanuda esa misma sesión** (`claude --resume`, sin ventana): Claude lo contesta, el aviso te llega al móvil
    y el hook `Stop` de esa sesión vuelve a esperar los siguientes prompts. Con el interruptor apagado no hace nada.
    """

    def __init__(self, client, claude=None, popen=subprocess.Popen, find=find_claude, is_dir=os.path.isdir):
        self.client = client
        self._claude = claude
        self._find = find
        self._popen = popen
        self._is_dir = is_dir
        self._children = {}  # session_id -> el proceso que la reanudó
        self._warned = False

    def _busy(self, session):
        child = self._children.get(session)
        if child is None:
            return False
        if child.poll() is None:
            return True
        self._children.pop(session, None)
        return False

    def tick(self):
        """Una pasada: reanuda lo que haga falta. Devuelve los ids de las sesiones reanudadas."""
        orphans = self.client.rpc("claude_prompt_orphans") or []
        resumed = []
        for item in orphans if isinstance(orphans, list) else ():
            session = str((item or {}).get("session_id") or "")
            if not session or session in resumed or self._busy(session):
                continue
            claude = self._claude or self._find()
            if not claude:
                if not self._warned:  # una sola vez: el prompt sigue pendiente y esto se repetiría cada pasada
                    log.warning("Puente: no encuentro Claude Code para reanudar la sesión (pon su ruta en KYORA_CLAUDE)")
                    self._warned = True
                return resumed
            params = {"p_session": session}
            if "model" in item:  # `puente.sql` nuevo: al reanudar no hay traspaso de modelo que esperar
                params["p_resume"] = True
            claimed = self.client.rpc("claude_prompt_claim", params)
            text = str((claimed or {}).get("text") or "") if isinstance(claimed, dict) else ""
            if not text:
                continue
            model = str(claimed.get("model") or item.get("model") or "")
            if self._start(claude, [*RESUME_FLAGS, session], session, str(item.get("cwd") or ""), model, text):
                resumed.append(session)
                log.info("Puente: sesión %s reanudada por un prompt del móvil", session)
        return resumed

    def launch(self, new_id=lambda: str(uuid.uuid4())):
        """Los chats que pide el móvil desde CLAUDE (`claude_prompt_fresh`): uno nuevo en la carpeta del proyecto (`--session-id`) o uno
        viejo que se reabre (`--resume`), con el modelo elegido. Sin ventana: la respuesta llega al móvil y el chat sigue en la PC.
        Devuelve los ids de las sesiones que arrancó."""
        fresh = self.client.rpc("claude_prompt_fresh") or []
        started = []
        for item in fresh if isinstance(fresh, list) else ():
            item = item or {}
            request, cwd = str(item.get("id") or ""), str(item.get("cwd") or "")
            session = str(item.get("session_id") or "")
            if not request or (session and (session in started or self._busy(session))):
                continue  # ese chat sigue trabajando: el prompt espera a la siguiente pasada
            if not cwd or not self._is_dir(cwd):
                log.warning("Puente: el proyecto %s no está en esta PC", cwd)
                self.client.rpc("claude_request_expire", {"p_id": request})
                continue
            claude = self._claude or self._find()
            if not claude:
                if not self._warned:
                    log.warning("Puente: no encuentro Claude Code para abrir el chat (pon su ruta en KYORA_CLAUDE)")
                    self._warned = True
                return started
            flags = [*RESUME_FLAGS, session] if session else ["-p", "--session-id", session := new_id()]
            text = self.client.rpc("claude_prompt_take", {"p_id": request, "p_session": session})
            if not text:  # otro se lo llevó (o caducó)
                continue
            if self._start(claude, flags, session, cwd, str(item.get("model") or ""), str(text)):
                started.append(session)
                log.info("Puente: chat %s abierto desde el móvil en %s", session, cwd)
        return started

    def _start(self, claude, flags, session, cwd, model, text):
        event = {"session_id": session, "cwd": cwd}
        Bridge(self.client).set_state(event, "working", "", model)
        try:
            self._children[session] = self._popen(
                [claude, *flags, *(["--model", model] if model else []), FROM_PHONE + text],
                cwd=cwd if cwd and self._is_dir(cwd) else None,
                stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                creationflags=DETACHED if os.name == "nt" else 0, close_fds=True)
        except OSError:
            log.exception("Puente: no pude abrir la sesión %s", session)
            Bridge(self.client).set_state(event, "idle", "No se pudo abrir la sesión desde la PC")
            return False
        return True


# ---------------------------------------------------------------- entrada

STATUS = {"SessionStart": "idle", "UserPromptSubmit": "working", "SessionEnd": "ended"}


def spawn_status(event, popen=subprocess.Popen):
    """Anota el estado en un proceso aparte, sin ventana: Claude Code no espera a la red."""
    script = Path(__file__).resolve().parents[2] / "tools" / "puente_claude.py"
    child = popen([sys.executable, str(script), "--estado-evento"], stdin=subprocess.PIPE, stdout=subprocess.DEVNULL,
                  stderr=subprocess.DEVNULL, creationflags=DETACHED if os.name == "nt" else 0, close_fds=True)
    try:
        child.stdin.write(json.dumps(event, ensure_ascii=False).encode("utf-8"))
        child.stdin.close()
    except (OSError, ValueError, AttributeError):
        pass


def connect(env=None, client_factory=SupabaseClient, data_dir=None):
    """Un cliente de Supabase con sesión, o None si faltan datos o no hay red."""
    env = env if env is not None else chat_env.load(Path(data_dir or app_config.data_dir()))
    if not env.ready:
        log.warning("Puente: faltan datos en el .env (%s)", ", ".join(env.missing()))
        return None
    client = client_factory(env)
    try:
        client.sign_in()
    except ChatError as err:
        log.warning("Puente: %s", err.message)
        return None
    return client


def handle(event, bridge, spawn=spawn_status):
    """Lo que hay que contestarle a Claude Code por un evento (un diccionario) o None."""
    name = event.get("hook_event_name")
    if name == "PermissionRequest":
        return bridge.permission(event)
    if name == "Stop":
        return bridge.stop(event)
    return None


def main(argv=None, stdin=None, out=print, connector=connect, spawn=spawn_status):
    argv = list(sys.argv[1:] if argv is None else argv)
    stream = stdin if stdin is not None else sys.stdin
    try:
        event = json.loads((stream.read() if stream else "") or "{}")
    except ValueError:
        return 0  # un hook nunca debe romper Claude Code
    name = event.get("hook_event_name")
    try:
        if "--estado-evento" in argv:  # el proceso aparte que apunta SessionStart, UserPromptSubmit o SessionEnd
            state = STATUS.get(name)
            client = connector() if state else None
            if client is not None:
                Bridge(client).set_state(event, state)
            return 0
        if name in STATUS:
            spawn(event)
            return 0
        if name not in ("PermissionRequest", "Stop"):
            return 0
        client = connector()
        if client is None:
            return 0
        result = handle(event, Bridge(client))
        if result is not None:
            out(json.dumps(result, ensure_ascii=False))
    except Exception:
        log.exception("Puente: fallo con el evento %s", name)
    return 0
