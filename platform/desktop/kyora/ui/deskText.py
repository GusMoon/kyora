"""Los textos del escritorio (ver docs/diseno.md, «La torre»): la conexión con Supabase, el móvil, lo que ocupa la nube.
Funciones puras, sin Qt: se prueban sin pantalla."""

PHONE_DEVICE = "movil"
NO_DATA = "—"
SUPABASE = {
    "online": ("En línea", "holo"),
    "connecting": ("Conectando…", "dim"),
    "paused": ("Apagado", "dim"),
    "offline": ("Sin conexión", "warn"),
    "unconfigured": ("Sin configurar", "warn"),
    "auth_error": ("No se pudo entrar", "warn"),
}


# ---------------------------------------------------------------- textos

def age_text(seconds):
    """«hace 3 min», «hace 2 h», «hace 4 días» (o «ahora»)."""
    seconds = max(int(seconds or 0), 0)
    if seconds < 60:
        return "ahora"
    if seconds < 3600:
        return f"hace {seconds // 60} min"
    if seconds < 86400:
        return f"hace {seconds // 3600} h"
    days = seconds // 86400
    return f"hace {days} día{'s' if days != 1 else ''}"


def phone_entry(result):
    """La fila del cel en lo que devolvió `chat.devices`, o None."""
    if not result or not result.get("ok"):
        return None
    rows = result.get("data") or []
    return next((row for row in rows if (row or {}).get("device") == PHONE_DEVICE), None)


def phone_text(result):
    """(texto, tono) del cel: «En línea · 80 %», «Visto hace 3 h», «Sin datos»…"""
    if result is None:
        return "Buscando…", "dim"
    if not result.get("ok"):
        code = (result.get("error") or {}).get("code")
        return ("Falta puente.sql", "warn") if code == "no_bridge" else ("Sin datos", "dim")
    row = phone_entry(result)
    if row is None:
        return "Sin datos", "dim"
    info = row.get("info") or {}
    extra = f" · {info['battery']} %" if isinstance(info.get("battery"), (int, float)) else ""
    if row.get("online"):
        return f"En línea{extra}", "holo"
    return f"Visto {age_text(row.get('age_seconds'))}", "dim"


def supabase_text(state):
    """(texto, tono) de la conexión con Supabase."""
    return SUPABASE.get(state or "connecting", SUPABASE["connecting"])


def server_online(state):
    """True en línea, False con un problema, None mientras conecta."""
    if state == "online":
        return True
    return None if state in (None, "", "connecting") else False


def size_text(n):
    """"312 MB", "1,2 GB" (con coma decimal, como se escribe en español)."""
    n = max(int(n or 0), 0)
    if n < 1024 ** 3:
        return f"{round(n / 1024 ** 2)} MB"
    return f"{n / 1024 ** 3:.1f} GB".replace(".", ",")
