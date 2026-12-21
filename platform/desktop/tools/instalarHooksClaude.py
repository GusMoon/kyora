"""Pone o quita los hooks de Kyora en el settings.json de Claude Code (ver kyora/chat/hooksSetup.py).

    python tools\\instalarHooksClaude.py                 pone los avisos y el puente con el móvil
    python tools\\instalarHooksClaude.py --solo-avisos   pone solo los avisos al móvil
    python tools\\instalarHooksClaude.py --quitar        quita todos los de Kyora
    python tools\\instalarHooksClaude.py --ver           enseña lo que pondría, sin escribir
"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from kyora.chat import hooksSetup  # después de poner la carpeta de Kyora en la ruta

if __name__ == "__main__":
    for stream in (sys.stdout, sys.stderr):
        if stream is not None and hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8", errors="replace")
    sys.exit(hooksSetup.main())
