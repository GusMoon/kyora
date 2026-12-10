"""Aviso de Claude Code al móvil (lo llama el hook de Claude Code; ver kyora/chat/claude_notify.py).

    pythonw tools\\aviso_claude.py            lee el evento del hook por la entrada estándar y lo envía aparte
    python tools\\aviso_claude.py --dry-run   enseña el aviso sin enviarlo
    python tools\\aviso_claude.py --prueba    envía un aviso de prueba ahora mismo
"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from kyora.chat import claude_notify  # después de poner la carpeta de Kyora en la ruta

if __name__ == "__main__":
    for stream in (sys.stdout, sys.stderr):
        if stream is not None and hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8", errors="replace")
    if sys.stdin is not None and hasattr(sys.stdin, "reconfigure"):
        sys.stdin.reconfigure(encoding="utf-8", errors="replace")
    try:
        code = claude_notify.main()
    except Exception:  # noqa: BLE001 - un hook nunca debe romper Claude Code
        code = 0
    sys.exit(code)
