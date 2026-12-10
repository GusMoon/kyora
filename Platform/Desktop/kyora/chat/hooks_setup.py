"""Poner (o quitar) los hooks de Kyora en `~/.claude/settings.json` sin tocar nada más de ese archivo.

Los hooks son los de los avisos al móvil (`tools/aviso_claude.py`: Stop y permisos) y los del puente (`tools/puente_claude.py`: permisos
que se contestan desde el móvil, prompts que continúan la sesión y el estado de cada sesión). Es seguro repetirlo: lo que ya era de Kyora se
reemplaza, y lo demás (otros hooks, otros ajustes) se deja tal cual. Antes de escribir guarda una copia `settings.json.bak-AAAAMMDD-HHMMSS`.

    python tools\\instalar_hooks_claude.py                 pone los hooks (los avisos y el puente)
    python tools\\instalar_hooks_claude.py --solo-avisos   pone solo los avisos al móvil (sin el control desde el móvil)
    python tools\\instalar_hooks_claude.py --quitar        quita todos los de Kyora
    python tools\\instalar_hooks_claude.py --ver           enseña lo que haría, sin escribir
"""
import json
import shutil
import sys
from datetime import datetime
from pathlib import Path

from kyora.chat.puente import WAIT_PERMISSION, WAIT_PROMPT

MINE = ("aviso_claude.py", "puente_claude.py")  # lo que identifica un hook como de Kyora
NOTICE_TIMEOUT = 15
STATUS_TIMEOUT = 15
MARGIN = 30  # el timeout del hook es un poco más largo que lo que espera por dentro


def default_settings():
    return Path.home() / ".claude" / "settings.json"


def _entry(python, script, timeout):
    return {"type": "command", "command": python, "args": [script], "timeout": timeout}


def desired(tools_dir, python, bridge=True):
    """Los hooks de Kyora: {evento: [grupo, …]}, con rutas absolutas (Claude Code los lanza desde cualquier carpeta)."""
    notice = _entry(python, str(Path(tools_dir) / "aviso_claude.py").replace("\\", "/"), NOTICE_TIMEOUT)
    hooks = {
        "Stop": [{"hooks": [notice]}],
        "Notification": [{"matcher": "permission_prompt", "hooks": [notice]}],
    }
    if bridge:
        script = str(Path(tools_dir) / "puente_claude.py").replace("\\", "/")
        hooks["Stop"].append({"hooks": [_entry(python, script, WAIT_PROMPT + MARGIN)]})
        hooks["PermissionRequest"] = [{"hooks": [_entry(python, script, WAIT_PERMISSION + MARGIN)]}]
        for event in ("SessionStart", "UserPromptSubmit", "SessionEnd"):
            hooks[event] = [{"hooks": [_entry(python, script, STATUS_TIMEOUT)]}]
    return hooks


def _is_mine(entry):
    args = entry.get("args") or []
    text = " ".join([str(entry.get("command") or ""), *map(str, args)]).replace("\\", "/")
    return any(text.endswith(name) or f"/{name}" in text for name in MINE)


def strip(settings):
    """Quita de `settings` todo lo que es de Kyora (y los grupos y eventos que se quedan vacíos). Devuelve cuántos hooks quitó."""
    hooks = settings.get("hooks")
    removed = 0
    if not isinstance(hooks, dict):
        return 0
    for event in list(hooks):
        groups = []
        for group in hooks[event] or []:
            mine = [h for h in group.get("hooks") or [] if isinstance(h, dict) and _is_mine(h)]
            kept = [h for h in group.get("hooks") or [] if not (isinstance(h, dict) and _is_mine(h))]
            removed += len(mine)
            if kept:
                groups.append({**group, "hooks": kept})
        if groups:
            hooks[event] = groups
        else:
            del hooks[event]
    if not hooks:
        del settings["hooks"]
    return removed


def apply(settings, tools_dir, python, bridge=True):
    """Pone los hooks de Kyora en `settings` (un diccionario), quitando antes los suyos que hubiera."""
    strip(settings)
    hooks = settings.setdefault("hooks", {})
    for event, groups in desired(tools_dir, python, bridge).items():
        hooks.setdefault(event, []).extend(groups)
    return settings


def run(path, tools_dir, python, mode="poner", bridge=True, out=print, now=datetime.now):
    """Lee `path`, aplica `mode` (poner, quitar, ver) y escribe con copia de seguridad. Devuelve 0 si salió bien."""
    path = Path(path)
    try:
        settings = json.loads(path.read_text(encoding="utf-8")) if path.exists() else {}
    except (OSError, ValueError) as err:
        out(f"No se pudo leer {path}: {err}")
        return 1
    before = json.dumps(settings, ensure_ascii=False, indent=2, sort_keys=True)
    if mode == "quitar":
        out(f"Quitados {strip(settings)} hooks de Kyora.")
    else:
        apply(settings, tools_dir, python, bridge)
    after = json.dumps(settings, ensure_ascii=False, indent=2, sort_keys=True)
    if mode == "ver":
        out(json.dumps(settings.get("hooks", {}), ensure_ascii=False, indent=2))
        return 0
    if after == before:
        out("Ya estaba como debía: no se cambió nada.")
        return 0
    if path.exists():
        backup = path.with_name(f"{path.name}.bak-{now():%Y%m%d-%H%M%S}")
        shutil.copy2(path, backup)
        out(f"Copia de seguridad: {backup}")
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(settings, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    events = ", ".join(sorted((settings.get("hooks") or {}))) or "ninguno"
    out(f"Listo. Eventos con hooks en {path.name}: {events}. Reinicia las sesiones de Claude Code abiertas para que los lean.")
    return 0


def main(argv=None, out=print, default=default_settings):
    argv = list(sys.argv[1:] if argv is None else argv)
    tools = Path(__file__).resolve().parents[2] / "tools"
    python = (Path(__file__).resolve().parents[2] / ".venv" / "Scripts" / "pythonw.exe").as_posix()
    path = default()
    if "--archivo" in argv:
        path = Path(argv[argv.index("--archivo") + 1])
    mode = "quitar" if "--quitar" in argv else "ver" if "--ver" in argv else "poner"
    return run(path, tools, python, mode, bridge="--solo-avisos" not in argv, out=out)
