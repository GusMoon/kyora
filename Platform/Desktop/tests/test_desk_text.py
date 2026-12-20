"""Los textos del escritorio (desk_text.py): cuándo se vio el móvil, cómo está la conexión y los tamaños, todo sin pantalla."""
from kyora.ui import desk_text


def test_age_text():
    assert desk_text.age_text(5) == "ahora" and desk_text.age_text(720) == "hace 12 min"
    assert desk_text.age_text(3 * 3600) == "hace 3 h" and desk_text.age_text(86400) == "hace 1 día"
    assert desk_text.age_text(3 * 86400) == "hace 3 días" and desk_text.age_text(None) == "ahora"


def test_the_phone_says_if_it_is_online_and_when_it_was_seen():
    online = {"ok": True, "data": [{"device": "movil", "online": True, "age_seconds": 5, "info": {"battery": 80}}]}
    seen = {"ok": True, "data": [{"device": "movil", "online": False, "age_seconds": 720, "info": {}}]}
    assert desk_text.phone_text(None) == ("Buscando…", "dim")
    assert desk_text.phone_text(online) == ("En línea · 80 %", "holo")
    assert desk_text.phone_text(seen) == ("Visto hace 12 min", "dim")
    assert desk_text.phone_text({"ok": True, "data": [{"device": "pc", "online": True}]}) == ("Sin datos", "dim")
    assert desk_text.phone_text({"ok": False, "error": {"code": "no_bridge", "message": ""}})[1] == "warn"
    assert desk_text.phone_text({"ok": False, "error": {"code": "offline", "message": ""}}) == ("Sin datos", "dim")


def test_the_connection_with_supabase_and_the_sizes():
    assert desk_text.supabase_text("online") == ("En línea", "holo")
    assert desk_text.supabase_text("offline")[1] == "warn" and desk_text.supabase_text(None)[1] == "dim"
    assert desk_text.supabase_text("paused") == ("Apagado", "dim")  # la sección apagada en Configuración
    assert desk_text.server_online("online") is True and desk_text.server_online("offline") is False
    assert desk_text.server_online("connecting") is None
    assert desk_text.size_text(312 * 1024 ** 2) == "312 MB" and desk_text.size_text(1024 ** 3) == "1,0 GB"
