"""El puente de Claude Code con el móvil (lo llaman los hooks de Claude Code; ver kyora/chat/puente.py).

    pythonw tools/puenteClaude.py              lee el evento del hook por la entrada estándar y, si hay que decidir, contesta por la salida
    python tools/puenteClaude.py --estado      dice si el puente funciona (sesión, interruptor «Control desde el móvil» y presencia)
"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from kyora.chat import puente  # después de poner la carpeta de Kyora en la ruta


def diagnose(out=print):
    """Comprueba el puente de punta a punta sin tocar nada de Claude Code."""
    client = puente.connect()
    if client is None:
        out("No hay sesión con Supabase: revisa server/supabase/.env o ejecuta python -m kyora.chat.check.")
        return 1
    try:
        on = client.rpc("remote_control_get") is True
        status = client.rpc("device_status") or []
    except Exception as err:  # noqa: BLE001
        out(f"Falta el puente en Supabase: ejecuta docs/data/puente.sql ({err}).")
        return 1
    out(f"Control desde el móvil: {'ENCENDIDO' if on else 'apagado (se enciende en la cabecera del Chat)'}")
    for device in status:
        out(f"  {device['device']}: {'en línea' if device['online'] else 'apagado'} (visto hace {device['age_seconds']} s)")
    if not status:
        out("  Ningún dispositivo ha dicho «sigo aquí»: abre Kyora de escritorio.")
    return 0


if __name__ == "__main__":
    for stream in (sys.stdout, sys.stderr):
        if stream is not None and hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8", errors="replace")
    if sys.stdin is not None and hasattr(sys.stdin, "reconfigure"):
        sys.stdin.reconfigure(encoding="utf-8", errors="replace")
    if "--estado" in sys.argv:
        sys.exit(diagnose())
    try:
        code = puente.main()
    except Exception:  # noqa: BLE001 - un hook nunca debe romper Claude Code
        code = 0
    sys.exit(code)
