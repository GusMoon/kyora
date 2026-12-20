"""Avisos de Claude Code al móvil por el Server (ver Docs/COMANDOS.md, «Avisos de Claude Code»).

Claude Code llama a este módulo con sus «hooks» (en `~/.claude/settings.json`, para todos los proyectos):
- **Stop**: terminó de trabajar en una petición. El aviso lleva el proyecto y el último texto de Claude.
- **Notification**: solo cuando pide permiso para algo (las de «sigue esperando» no se mandan).

El aviso es un mensaje de texto en la conversación «Claude» de tu Server (la misma base de Supabase y la misma cuenta
que el Server de archivos; solo esa conversación admite texto, ver Server/supabase/claude.sql), con `sender_device`
«claude». Mobile (el móvil) lo enseña en su sección Claude y lanza una notificación.

No hace esperar a Claude Code: lee lo que le manda el hook, lo deja como un archivo en `%APPDATA%\\Kyora\\claude_outbox`
y un proceso aparte lo envía. Lo que no se pudo enviar (sin red) se queda ahí y sale con el siguiente aviso. Cada aviso
se «reserva» renombrándolo antes de enviarlo, así dos envíos a la vez nunca mandan el mismo.

    pythonw tools\\aviso_claude.py            (lo que ejecuta el hook: lee el JSON por la entrada estándar)
    python tools\\aviso_claude.py --dry-run   (enseña el aviso sin enviarlo)
    python tools\\aviso_claude.py --prueba    (envía un aviso de prueba ahora mismo y dice si llegó)
"""
import json
import logging
import os
import re
import subprocess
import sys
import time
import uuid
from pathlib import Path

from kyora import config as app_config
from kyora.chat import env as chat_env
from kyora.chat import projects
from kyora.chat.client import ChatError, SupabaseClient
from kyora.chat.service import now_iso

log = logging.getLogger("kyora.chat")

CONVERSATION = "Claude"  # la conversación de los avisos (la única del Server que admite texto)
DEVICE = "claude"  # el remitente: Mobile los reconoce por esto
MAX_TEXT = 3500  # lo que se manda del último texto de Claude (el mensaje admite 4000 con el título)
OUTBOX = "claude_outbox"
MAX_PENDING = 50  # avisos guardados sin red como mucho (los más viejos se descartan)
STALE_SECONDS = 600  # un aviso reservado hace más que esto (el envío se cortó) vuelve a la cola
PERMISSION = ("permission", "permiso")
DETACHED = 0x00000008 | 0x08000000  # DETACHED_PROCESS | CREATE_NO_WINDOW


# ---------------------------------------------------------------- el texto del aviso

def _texts(content):
    if isinstance(content, str):
        return [content]
    return [part.get("text", "") for part in content or () if isinstance(part, dict) and part.get("type") == "text"]


def last_text(transcript_path):
    """El último texto que escribió Claude en la conversación (el archivo .jsonl de Claude Code), o ""."""
    try:
        lines = Path(transcript_path).read_text(encoding="utf-8", errors="replace").splitlines()
    except (OSError, TypeError, ValueError):
        return ""
    for line in reversed(lines):
        try:
            entry = json.loads(line)
        except ValueError:
            continue
        message = entry.get("message") or {}
        if entry.get("type") != "assistant" and message.get("role") != "assistant":
            continue
        text = "\n".join(t for t in _texts(message.get("content")) if t.strip()).strip()
        if text:
            return text
    return ""


def tidy(text, limit=MAX_TEXT):
    """El texto para la notificación: sin las marcas de formato más ruidosas y cortado en una palabra si es largo."""
    text = re.sub(r"\*\*|__|`", "", text or "")
    text = re.sub(r"\n{3,}", "\n\n", text).strip()
    if len(text) <= limit:
        return text
    cut = text[:limit].rsplit(" ", 1)[0].rstrip(".,;:")
    return cut + "…"


def is_permission(event):
    kind = str(event.get("notification_type") or "")
    if kind:
        return kind == "permission_prompt"
    return any(word in str(event.get("message") or "").lower() for word in PERMISSION)


def build(event):
    """El aviso de un evento del hook: «‹proyecto› · terminó» o «‹proyecto› · pide permiso» y, debajo, el texto. None
    si no hay que avisar."""
    name = event.get("hook_event_name")
    project = projects.project_name(event.get("cwd") or "") or "Claude Code"  # el repositorio, no la subcarpeta
    if name == "Stop":
        # Sin mirar `stop_hook_active`: ese «Stop» es también el que cierra un turno que arrancó un prompt del móvil (el puente continúa la
        # sesión con `block`) y su respuesta es justo la que el móvil espera ver.
        text =event.get("last_assistant_message") or last_text(event.get("transcript_path"))
        title = f"{project} · terminó"
    elif name == "Notification":
        if not is_permission(event):
            return None
        text, title = event.get("message") or "", f"{project} · pide permiso"
    else:
        return None
    body = tidy(text)
    return f"{title}\n\n{body}" if body else title


# ---------------------------------------------------------------- envío

def send(text, client):
    """Manda un aviso por el Server (la conversación «Claude», que se crea la primera vez)."""
    conversation = str(client.rpc("ensure_default_conversation", {"p_name": CONVERSATION}))
    return client.rpc("send_message", {"p_id": str(uuid.uuid4()), "p_conversation_id": conversation,
                                       "p_body": text, "p_sent_at": now_iso(), "p_device": DEVICE,
                                       "p_attachments": []})


def outbox_path(data_dir=None):
    return Path(data_dir or app_config.data_dir()) / OUTBOX


def queue(text, folder, clock=time.time_ns):
    """Guarda un aviso para enviarlo: un archivo por aviso, con la hora en el nombre (salen en orden)."""
    folder.mkdir(parents=True, exist_ok=True)
    item = folder / f"{clock():020d}-{uuid.uuid4().hex[:8]}.json"
    item.write_text(json.dumps({"text": text, "at": now_iso()}, ensure_ascii=False), encoding="utf-8")
    for old in sorted(folder.glob("*.json"))[:-MAX_PENDING]:  # sin red mucho tiempo: los más viejos sobran
        old.unlink(missing_ok=True)
    return item


def _requeue_stale(folder, now=time.time):
    for item in folder.glob("*.sending"):
        try:
            if now() - item.stat().st_mtime > STALE_SECONDS:
                item.rename(item.with_suffix(".json"))
        except OSError:
            continue


def deliver(folder, env=None, client_factory=SupabaseClient):
    """Envía los avisos guardados, en orden; los que fallan por falta de red se quedan. Devuelve cuántos salieron."""
    if not folder.is_dir():
        return 0
    _requeue_stale(folder)
    if not any(folder.glob("*.json")):
        return 0
    env = env if env is not None else chat_env.load(folder.parent)
    if not env.ready:
        log.warning("Avisos de Claude: faltan datos en el .env (%s)", ", ".join(env.missing()))
        return 0
    client, sent = client_factory(env), 0
    try:
        client.sign_in()
    except ChatError as err:
        log.warning("Avisos de Claude: %s", err.message)
        return 0
    while True:
        items = sorted(folder.glob("*.json"))  # se vuelve a mirar: pudo llegar otro mientras tanto
        if not items:
            return sent
        claimed = items[0].with_suffix(".sending")
        try:
            items[0].rename(claimed)  # reservado: otro envío a la vez ya no lo toma
        except OSError:
            continue
        try:
            send(json.loads(claimed.read_text(encoding="utf-8"))["text"], client)
            sent += 1
        except ChatError as err:
            log.warning("Avisos de Claude: %s", err.message)
            if err.retryable:  # sin red: se queda para la próxima
                claimed.rename(claimed.with_suffix(".json"))
                return sent
        except (OSError, ValueError, KeyError):
            pass  # un aviso dañado se descarta
        claimed.unlink(missing_ok=True)


def spawn_delivery(executable=None, popen=subprocess.Popen):
    """Lanza aparte el envío, sin ventana: Claude Code no espera a la red."""
    script = Path(__file__).resolve().parents[2] / "tools" / "aviso_claude.py"
    python = executable or sys.executable
    popen([python, str(script), "--deliver"], creationflags=DETACHED if os.name == "nt" else 0, close_fds=True,
          stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


# ---------------------------------------------------------------- entrada

def main(argv=None, stdin=None, out=print):
    argv = list(sys.argv[1:] if argv is None else argv)
    path = outbox_path()
    if "--deliver" in argv:
        deliver(path)
        return 0
    if "--prueba" in argv:
        queue("Kyora · prueba\n\nSi ves esto en el móvil, los avisos de Claude Code funcionan.", path)
        sent = deliver(path)
        out("Aviso de prueba enviado." if sent else "No se pudo enviar: mira kyora.log o ejecuta probar_server.bat.")
        return 0 if sent else 1
    stream = stdin if stdin is not None else sys.stdin
    try:
        event = json.loads((stream.read() if stream else "") or "{}")
    except ValueError:
        return 0  # un hook nunca debe romper Claude Code
    text = build(event)
    if "--dry-run" in argv:
        out(text or "(este evento no manda aviso)")
        return 0
    if text:
        queue(text, path)
        spawn_delivery()
    return 0
