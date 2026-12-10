"""Comprueba el Server desde la PC, sin abrir Kyora: `python -m kyora.chat.check [--send]` (o scripts\\probar_server.bat).

Lee las credenciales del .env, inicia sesión en Supabase, saca (o crea) la conversación «General» y enseña los últimos
archivos. Con `--send` sube además un archivo de prueba pequeño (`prueba-kyora.txt`): se ve en el móvil y se queda en la
nube hasta que lo borres. Si algo falla dice en español qué es y cómo arreglarlo. Nunca imprime credenciales.
"""
import sys
import uuid

from kyora import config as app_config
from kyora.chat import env as chat_env
from kyora.chat.client import ChatError, SupabaseClient
from kyora.chat.service import now_iso

TEST_NAME = "prueba-kyora.txt"
TEST_BYTES = "Archivo de prueba del Server de Kyora (PC → móvil).\n".encode()
SHOWN = 10  # cuántos envíos se enseñan


def explain(err):
    """Qué pasó y qué hacer, en español, según el error de Supabase."""
    text = f"{err.code} {err.message}".lower()
    if "invalid_credentials" in text or "invalid login" in text:
        return "El correo o la contraseña de Server/supabase/.env no son los del usuario que creaste en Authentication > Users."
    if "email_not_confirmed" in text or "not confirmed" in text:
        return "Ese usuario no está confirmado: en Authentication > Users, ábrelo y confírmalo (o créalo con «Auto Confirm User»)."
    if err.code in ("PGRST202", "42883") or "could not find the function" in text:
        return "Falta crear la base de datos: pega Server/supabase/schema.sql en Supabase > SQL Editor y pulsa Run."
    if err.code == "42P01" or "does not exist" in text:
        return "Faltan tablas: ejecuta Server/supabase/schema.sql completo en Supabase > SQL Editor."
    if err.code == "offline":
        return "No hay conexión con Supabase: revisa internet y que SUPABASE_URL sea la de tu proyecto."
    if "invalid api key" in text or "apikey" in text:
        return "La clave SUPABASE_ANON_KEY no es válida: copia la «anon public» de Settings > API."
    return "Revisa Server/supabase/README.md; el detalle de arriba viene de Supabase."


def send_test(client, conversation, device):
    """Sube el archivo de prueba y lo registra; devuelve cómo quedó."""
    message_id = str(uuid.uuid4())
    path = f"{client.user_id}/{conversation}/{message_id}/0_{TEST_NAME}"
    client.upload(path, TEST_BYTES, "text/plain")
    return client.rpc("send_message", {
        "p_id": message_id, "p_conversation_id": conversation, "p_body": None, "p_sent_at": now_iso(),
        "p_device": device,
        "p_attachments": [{"storage_path": path, "file_name": TEST_NAME, "mime_type": "text/plain",
                           "size_bytes": len(TEST_BYTES)}]})


def run(args, out=print, env=None, client_factory=SupabaseClient):
    """Devuelve 0 si todo salió bien, 1 si Supabase falló y 2 si faltan datos en el .env."""
    env = env if env is not None else chat_env.load(app_config.data_dir())
    if not env.ready:
        where = env.source or "Server/supabase/.env"
        out(f"Faltan datos en {where}: {', '.join(env.missing())}. Rellénalos (ver Server/supabase/README.md).")
        return 2
    client = client_factory(env)
    try:
        client.sign_in()
        out("[1/3] Sesión iniciada en Supabase.")
        conversation = str(client.rpc("ensure_default_conversation"))
        out("[2/3] Server listo.")
        if "--send" in args:
            sent = send_test(client, conversation, env.device)
            out(f"      Archivo de prueba enviado (estado: {sent.get('status')}).")
        messages = client.rpc("list_messages", {"p_conversation_id": conversation, "p_limit": SHOWN}) or []
    except ChatError as err:
        out(f"Falló: {err.message}")
        out(explain(err))
        return 1
    files = [m for m in messages if m.get("attachments")]
    out(f"[3/3] Últimos archivos ({len(files)}):")
    for message in files:
        names = ", ".join(a.get("file_name") or "archivo" for a in message["attachments"])[:70]
        out(f"      {message['sent_at'][:19].replace('T', ' ')}  {message['sender_device']:<8}  {names}")
    if not files:
        out("      (todavía no hay archivos; usa --send para mandar uno de prueba)")
    out("Todo bien: la PC puede guardar y leer en tu Server.")
    return 0


def main():
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8", errors="replace")  # la consola de Windows no siempre trae UTF-8
    sys.exit(run(sys.argv[1:]))


if __name__ == "__main__":
    main()
