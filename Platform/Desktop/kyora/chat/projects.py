"""Los proyectos de esta PC para la sección CLAUDE del móvil (ver Server/supabase/puente.sql, apartado 5).

- **Proyectos abiertos**: los que abriste desde el móvil (`claude_projects_get`), cada uno la carpeta principal de un repositorio
  (si eliges `kyora/Platform/Mobile`, se abre `kyora`). **Un chat por proyecto**: lo de sus subcarpetas cuenta como suyo.
- **Catálogo**: de cada proyecto abierto se cuentan sus chats de Claude Code (los `.jsonl` de `~/.claude/projects` abiertos en su
  carpeta o dentro), el más reciente primero; el móvil sigue siempre el último. Se publica con `claude_catalog_set` cada minuto
  (solo si cambió) o cuando el móvil lo pide.
- **Órdenes del móvil** (`claude_command_pending`): ver las carpetas (y archivos) de una ruta (`browse`), abrir un proyecto
  (`open_project`: dice cuál es su carpeta principal), crear una carpeta de proyecto (`new_project`) o volver a leer (`refresh`).

Abrir un chat nuevo (o reabrir uno viejo) con el modelo elegido lo hace `puente.Resumer.launch`.
"""
import json
import logging
import os
import re
import string
import time
from pathlib import Path

log = logging.getLogger("kyora.chat")

CATALOG_EVERY = 60  # cada cuántos segundos se vuelve a mirar la carpeta de proyectos
MAX_PROJECTS = 200
MAX_CHATS = 30  # chats por proyecto que se cuentan al móvil
MAX_DIRS = 400  # carpetas que se enseñan al elegir la carpeta de proyectos
TITLE = 80  # letras del título de un chat
HEAD_LINES = 80  # líneas del principio de un chat donde se busca su primer mensaje
SKIP = {"node_modules", "$recycle.bin", "system volume information", "__pycache__"}
BAD_NAME = re.compile(r'[<>:"/\\|?*\x00-\x1f]')


def project_folder(cwd, exists=os.path.exists):
    """La carpeta del proyecto en el que se trabaja: la del repositorio (la que tiene `.git`) que contiene `cwd`, o `cwd` si no hay ninguno.
    Así una sesión abierta en `kyora/Platform/Mobile` cuenta como del proyecto `kyora`, no como «Mobile»."""
    if not cwd:
        return None
    here = Path(str(cwd))
    for folder in (here, *here.parents):
        if exists(str(folder / ".git")):
            return folder
    return here


def project_name(cwd, exists=os.path.exists):
    """El nombre del proyecto de una carpeta (ver `project_folder`), o "" si no hay carpeta."""
    folder = project_folder(cwd, exists)
    return (folder.name or str(folder)) if folder is not None else ""


def _inside(path, folder):
    """Si `path` es `folder` o está dentro (sin distinguir mayúsculas ni barras)."""
    a = os.path.normcase(os.path.normpath(str(path))).rstrip("\\/")
    b = os.path.normcase(os.path.normpath(str(folder))).rstrip("\\/")
    return a == b or a.startswith(b + os.sep)


class ProjectError(Exception):
    """Algo que se le cuenta al móvil tal cual (en español)."""


def claude_projects(home=None):
    """Donde Claude Code guarda los chats de cada carpeta."""
    return Path(home or Path.home()) / ".claude" / "projects"


def encoded(cwd):
    """El nombre de la carpeta de chats de Claude Code para un proyecto: la ruta con todo lo que no es letra o número cambiado por «-»."""
    return re.sub(r"[^A-Za-z0-9]", "-", str(cwd))


def _text_of(content):
    if isinstance(content, str):
        return content
    if isinstance(content, list):
        for block in content:
            if isinstance(block, dict) and block.get("type") == "text" and isinstance(block.get("text"), str):
                return block["text"]
    return ""


def chat_head(path, lines=HEAD_LINES, phone_prefix=""):
    """(título, carpeta) de un chat: su primer mensaje del usuario (una línea, corta) y la carpeta donde se abrió («cwd»). "" si no se
    encuentran."""
    title, cwd = "", ""
    try:
        with open(path, encoding="utf-8", errors="replace") as handle:
            for number, line in enumerate(handle):
                if number >= lines or (title and cwd):
                    break
                try:
                    entry = json.loads(line)
                except ValueError:
                    continue
                if not isinstance(entry, dict):
                    continue
                if not cwd and isinstance(entry.get("cwd"), str):
                    cwd = entry["cwd"]
                if title or entry.get("type") != "user" or entry.get("isMeta") or entry.get("isSidechain"):
                    continue
                text = _text_of((entry.get("message") or {}).get("content")).strip()
                if phone_prefix and text.startswith(phone_prefix.strip()):
                    text = text[len(phone_prefix.strip()):].strip()
                if not text or text.startswith("<"):  # órdenes y avisos del sistema, no lo que escribió el usuario
                    continue
                text = " ".join(text.split())
                title = text if len(text) <= TITLE else text[:TITLE - 1] + "…"
    except OSError:
        pass
    return title, cwd


def chat_title(path, lines=HEAD_LINES, phone_prefix=""):
    """El primer mensaje del usuario en un chat (una línea, corta), o "" si no se encuentra."""
    return chat_head(path, lines, phone_prefix)[0]


def _iso(seconds):
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(seconds))


class Catalog:
    """Lee la carpeta de proyectos y sus chats. Guarda lo ya leído de cada chat (solo se vuelve a leer si cambió).

    Los chats de un proyecto son **todos** los que se abrieron en su carpeta **o en cualquiera de dentro** (`kyora/Platform/Mobile` es de
    `kyora`): un solo proyecto por nombre, sin «Mobile», «Desktop»… sueltos. Cada chat lleva su carpeta (`cwd`): para reabrirlo, Claude
    Code tiene que arrancar ahí."""

    def __init__(self, home=None, phone_prefix=""):
        self.home = claude_projects(home)
        self.phone_prefix = phone_prefix
        self._heads = {}  # ruta -> (fecha de cambio, título, carpeta)

    def _chat_dirs(self, prefix=""):
        """Las carpetas de chats de Claude Code cuyo nombre empieza por `prefix` (sin distinguir mayúsculas)."""
        try:
            return [entry for entry in self.home.iterdir() if entry.is_dir() and entry.name.lower().startswith(prefix.lower())]
        except OSError:
            return []

    def _all_chats(self, dirs):
        """[(fecha, id, título, carpeta, carpeta de chats)] de todos los chats de esas carpetas."""
        found = []
        for where in dirs:
            try:
                files = [f for f in where.glob("*.jsonl") if f.is_file()]
            except OSError:
                continue
            for file in files:
                try:
                    info = file.stat()
                except OSError:
                    continue
                if info.st_size == 0:
                    continue
                cached = self._heads.get(str(file))
                if cached is None or cached[0] != info.st_mtime:
                    title, cwd = chat_head(file, phone_prefix=self.phone_prefix)
                    cached = (info.st_mtime, title, cwd)
                    self._heads[str(file)] = cached
                found.append((info.st_mtime, file.stem, cached[1], cached[2], where.name))
        return found

    @staticmethod
    def _entries(found, folder):
        own = encoded(folder).lower()

        def mine(chat):  # sin «cwd» escrito (raro), cuenta la carpeta de chats de Claude Code
            return _inside(chat[3], folder) if chat[3] else chat[4].lower() == own

        chats = sorted((c for c in found if mine(c)), key=lambda c: c[0], reverse=True)
        return [{"id": cid, "title": title, "cwd": cwd or str(folder), "updated_at": _iso(mtime)} for mtime, cid, title, cwd, _ in chats[:MAX_CHATS]]

    def chats(self, folder):
        """Los chats de un proyecto (los abiertos en su carpeta o dentro), el más reciente primero."""
        return self._entries(self._all_chats(self._chat_dirs(encoded(folder))), folder)

    def project(self, path):
        """{name, path, updated_at, chats, missing} de un proyecto abierto."""
        base = Path(path)
        chats = self.chats(base) if base.is_dir() else []
        try:
            touched = base.stat().st_mtime
        except OSError:
            touched = 0
        latest = chats[0]["updated_at"] if chats else _iso(touched)
        return {"name": base.name or str(base), "path": str(base), "updated_at": max(latest, _iso(touched)), "chats": chats,
                "missing": not base.is_dir()}

    def projects(self, paths):
        """Los proyectos abiertos (sin repetir), el que se usó más hace poco primero."""
        seen, found = set(), []
        for path in paths or ():
            key = os.path.normcase(os.path.normpath(str(path)))
            if not path or key in seen:
                continue
            seen.add(key)
            found.append(self.project(path))
        found.sort(key=lambda p: (p["updated_at"], p["name"].lower()), reverse=True)
        return found[:MAX_PROJECTS]


def _hidden(entry):
    name = entry.name
    return name.startswith((".", "$")) or name.lower() in SKIP


def drives(exists=os.path.exists):
    return [f"{letter}:\\" for letter in string.ascii_uppercase if exists(f"{letter}:\\")]


def browse(path, list_drives=drives, files=False):
    """Lo que hay en una ruta de la PC, para elegir desde el móvil: {path, parent, dirs: [{name, path}], files: [{name, path}]}
    (los archivos solo con `files`). Sin ruta, las unidades de la PC (C:, D:…)."""
    path = str(path or "").strip()
    if not path:
        return {"path": "", "parent": None, "dirs": [{"name": d.rstrip("\\"), "path": d} for d in list_drives()], "files": []}
    where = Path(path)
    if not where.is_dir():
        raise ProjectError("Esa carpeta no existe en la PC")
    try:
        entries = [e for e in where.iterdir() if not _hidden(e)]
    except OSError as err:
        raise ProjectError(f"No se puede abrir esa carpeta ({err.strerror or err})") from err
    dirs = sorted((e for e in entries if e.is_dir()), key=lambda e: e.name.lower())
    found = sorted((e for e in entries if files and e.is_file()), key=lambda e: e.name.lower())
    parent = where.parent
    return {"path": str(where), "parent": "" if parent == where else str(parent),
            "dirs": [{"name": e.name, "path": str(e)} for e in dirs[:MAX_DIRS]],
            "files": [{"name": e.name, "path": str(e)} for e in found[:MAX_DIRS]]}


def open_project(path):
    """El proyecto de una carpeta elegida en el móvil: su carpeta principal (la del repositorio) → {name, path}."""
    if not path or not Path(str(path)).is_dir():
        raise ProjectError("Esa carpeta no existe en la PC")
    folder = project_folder(path)
    return {"name": folder.name or str(folder), "path": str(folder)}


def new_project(parent, name):
    """Crea la carpeta de un proyecto nuevo dentro de `parent` y devuelve {name, path}."""
    name = " ".join(str(name or "").split())
    if not name or name in (".", "..") or BAD_NAME.search(name):
        raise ProjectError("Ese nombre no sirve para una carpeta")
    if not parent or not Path(parent).is_dir():
        raise ProjectError("Primero entra en la carpeta donde va el proyecto")
    target = Path(parent) / name
    if target.exists():
        raise ProjectError("Ya hay una carpeta con ese nombre")
    try:
        target.mkdir()
    except OSError as err:
        raise ProjectError(f"No se pudo crear la carpeta ({err.strerror or err})") from err
    return {"name": name, "path": str(target)}


class Projects:
    """Lo que hace Kyora de escritorio por la sección CLAUDE del móvil: publica el catálogo y atiende las órdenes. `tick()` cada pocos
    segundos (en el mismo hilo que reanuda sesiones)."""

    def __init__(self, client, catalog=None, clock=time.monotonic, list_drives=drives, every=CATALOG_EVERY):
        self.client = client
        self.catalog = catalog or Catalog()
        self._clock = clock
        self._drives = list_drives
        self._every = every
        self._next = 0.0
        self._sent = None
        self.count = None  # cuántos proyectos publicó la última vez (None: aún ninguno)

    def tick(self):
        """Una pasada: hace las órdenes pendientes y, si toca (o alguna lo pidió), vuelve a publicar los proyectos."""
        refresh = False
        commands = self.client.rpc("claude_command_pending") or []
        for command in commands if isinstance(commands, list) else ():
            refresh = self._run(command or {}) or refresh
        if refresh or self._clock() >= self._next:
            self.publish(force=refresh)

    def _run(self, command):
        """Hace una orden y deja el resultado. Devuelve si hay que volver a publicar los proyectos."""
        kind, payload = command.get("kind"), command.get("payload") or {}
        ok, result, refresh = True, {}, False
        try:
            if kind == "browse":
                result = browse(payload.get("path"), self._drives, files=bool(payload.get("files")))
            elif kind == "open_project":
                result = open_project(payload.get("path"))
            elif kind == "new_project":
                result = new_project(payload.get("parent"), payload.get("name"))
            elif kind == "refresh":
                refresh = True
            else:
                raise ProjectError("Orden desconocida")
        except ProjectError as err:
            ok, result = False, {"error": str(err)}
        self.client.rpc("claude_command_finish", {"p_id": command.get("id"), "p_ok": ok, "p_result": result})
        return refresh

    def opened(self):
        """Las carpetas de los proyectos abiertos desde el móvil."""
        paths = self.client.rpc("claude_projects_get") or []
        return [str(p) for p in paths if p] if isinstance(paths, list) else []

    def publish(self, force=False):
        """Manda el catálogo a Supabase si cambió (o si `force`)."""
        self._next = self._clock() + self._every
        projects = self.catalog.projects(self.opened())
        self.count = len(projects)
        sent = json.dumps(projects, sort_keys=True)
        if not force and sent == self._sent:
            return False
        self.client.rpc("claude_catalog_set", {"p_root": "", "p_projects": projects, "p_error": ""})
        self._sent = sent
        log.debug("Proyectos: %d publicados", len(projects))
        return True
