# Endpoints de Kyora

El modelo completo (tablas, permisos y errores de cada función) está en [`MODELO.md`](MODELO.md).

Todos cuelgan de `SUPABASE_URL`. Cabeceras comunes: `apikey: <SUPABASE_ANON_KEY>` y, después de entrar, `Authorization: Bearer <access_token>`. Los errores vuelven como `{"code", "message", "details", "hint"}` con el estado HTTP que corresponda.

## 1. Sesión (Supabase Auth)

| Qué | Petición | Cuerpo | Respuesta |
|---|---|---|---|
| Entrar | `POST /auth/v1/token?grant_type=password` | `{"email", "password"}` | `{"access_token", "refresh_token", "expires_in", "user": {"id"}}` |
| Renovar | `POST /auth/v1/token?grant_type=refresh_token` | `{"refresh_token"}` | igual que arriba |

El `access_token` caduca (normalmente en 1 h): Kyora lo renueva antes de que pase y vuelve a entrar si el `refresh_token` falla.

## 2. Funciones (RPC): `POST /rest/v1/rpc/<nombre>`

### `ensure_default_conversation`
Cuerpo `{}` → el `uuid` de tu conversación *General* (la crea si no existe). Con `{"p_name": "Claude"}`, la de los avisos de Claude Code (desde `claude.sql`).

### `send_message`
Registra un envío de archivos ya subidos a Storage. Solo en la conversación «Claude» se admite texto sin archivos (`p_body`, `p_attachments: []`; lo usa el aviso de Claude Code, `p_device: "claude"`). Se puede repetir con el mismo `p_id` sin duplicar: devuelve el que ya existía.

```json
{
  "p_id": "0b9e...-uuid generado por el dispositivo",
  "p_conversation_id": "uuid",
  "p_body": null,
  "p_sent_at": "2026-10-30T09:12:44.120Z",
  "p_device": "pc",
  "p_attachments": [
    {"storage_path": "<owner>/<conv>/<msg>/foto.jpg", "file_name": "foto.jpg", "mime_type": "image/jpeg",
     "size_bytes": 482113, "width": 1920, "height": 1080}
  ]
}
```
Respuesta: el mensaje con sus adjuntos, `{"id", "conversation_id", "owner_id", "sender_device", "kind", "body", "status": "sent", "sent_at", "created_at", "edited_at", "deleted_at", "metadata", "attachments": [ {"id", "storage_path", "file_name", "mime_type", "size_bytes", "width", "height", "duration_ms", "thumb_path", ...} ]}`.
`kind` lo calcula la función: `image/*` → `image`, `audio/*` → `audio`, `video/*` → `video`, otro tipo → `file`, sin tipo → `other`.
Errores: `attachments_required` (22023), `body_required` (22023), `attachments_must_be_an_array` (22023), `text_not_allowed` (22023), `message_id_taken` (ese id es de otra cuenta, 42501), `not_authenticated` (28000).

### `list_messages`
```json
{"p_conversation_id": "uuid", "p_before": null, "p_after": null, "p_limit": 50}
```
Devuelve un arreglo de mensajes (como arriba, con `received_at`) **del más antiguo al más nuevo**. `p_before`: solo los enviados antes de esa hora (cargar más hacia atrás). `p_after`: solo los que llegaron al servidor después de esa hora (ponerse al día tras una desconexión). `p_limit` entre 1 y 200.

### `delete_message`
`{"p_id": "uuid"}` → el mensaje con `deleted_at` puesto (borrado suave).

### `confirm_messages_received`
`{"p_ids": ["uuid", ...], "p_device": "pc"}` → cuántos se marcaron ahora (`integer`). Pone `received_at`. Es solo informativo: nada se borra solo. La PC lo llama cuando ya guardó en su carpeta del Server todos los archivos de un envío que mandó otro dispositivo (una sola vez por envío); el móvil lo lee para decir «Servidor + PC» o «Solo servidor».

### Borrar un envío (sin RPC)
1. `DELETE /storage/v1/object/chat-files` con `{"prefixes": ["<owner>/<conv>/<msg>/0_foto.jpg"]}`.
2. `DELETE /rest/v1/messages?id=eq.<uuid>` (los adjuntos caen en cascada).

### Cuentas y música

| Función | Quién | Cuerpo → respuesta |
|---|---|---|
| `username_available` | cualquiera, **sin sesión** (solo `apikey`) | `{"p_username"}` → `true`/`false` |
| `my_profile` | con sesión | `{}` → `{"id", "username", "email", "role": "admin" \| "intern", "created_at", "verified"}` (o `null`) |
| `claim_account` | con sesión | `{"p_code": "123456"}` → `true`. Canjea el código de 6 dígitos (errores: `code_invalid`, `code_expired`, `code_locked`) |
| `touch_presence` | con sesión | `{}` → nada. «Sigo aquí» (cada ~30 s) |
| `list_presence` | solo administrador | `{}` → `[{"id", "username", "role", "verified", "last_seen", "online", "code_pending", "me"}]` |
| `list_recipients` | solo admin | `{}` → `[{"id", "username", "role", "me"}]`, primero el propio (`me: true`, la PC lo muestra como «Yo») |
| `add_music_track` | solo admin | `{"p_id", "p_title", "p_file_name", "p_storage_path", "p_mime_type", "p_size_bytes", "p_playlist", "p_recipient_id", "p_cover_url"}` → la fila de `music_tracks`. `p_recipient_id` vacío = quien llama. Repetir el mismo `p_id` no duplica. Error `file_missing` si el MP3 ya no está en Storage (se borró): hay que volver a subirlo. |
| `list_music_tracks` | con sesión | `{"p_limit": 100}` → las canciones que **recibe** quien llama, de la más nueva a la más antigua; cada fila trae `received_at` (`null` hasta que se confirme) |
| `confirm_track_received` | con sesión (el destinatario) | `{"p_id": "<uuid de la canción>"}` → la fila con `received_at` puesto. Es el botón «Recibido» de la app móvil: solo se llama cuando la canción ya está guardada en el teléfono. Solo el destinatario puede, sobre sus canciones; repetirlo no cambia la hora. Error `unknown_track` si no existe o no es suya. Nada se borra solo. |

**Ya no hay registro público** (`/auth/v1/signup` debe estar apagado en Supabase). Las cuentas las crea el administrador con la función `POST /functions/v1/admin-users` (cabecera `Authorization: Bearer <sesión del administrador>`) y `{"action": "create", "username", "password", "role": "intern" | "admin"}` → `{"id", "username", "role", "code"}` (el código de 6 dígitos sale una sola vez). Otras acciones: `set_role` (`user_id`, `role`), `regenerate_code` (`user_id`) → `{"code"}` y `remove` (`user_id`). Errores: `invalid_username`, `invalid_password`, `username_taken`, `not_admin` (403), `unauthorized` (401), `cannot_change_self`, `user_not_found`. Se entra con `POST /auth/v1/token?grant_type=password` y el correo `<nombre>@kyra.local`.

## 3. Tablas (PostgREST), si hace falta algo suelto

`GET /rest/v1/messages?conversation_id=eq.<uuid>&order=sent_at.desc&limit=50&select=*,attachments(*)` (solo lectura recomendada; para escribir, usa `send_message`).

### Comandos del chat: `chat_commands`

Sin RPC, con PostgREST (cada cuenta ve solo lo suyo; crear y cambiar exige ser administrador).

- **Listar**: `GET /rest/v1/chat_commands?select=id,name,command,url&order=command`.
- **Crear**: `POST /rest/v1/chat_commands` con `{"name": "YouTube", "command": "youtube", "url": "https://youtube.com"}`. `command` va sin «/», en minúsculas, `[a-z0-9_-]{1,24}`; `url` debe empezar por `http://` o `https://`. Repetir un `command` da `23505`.
- **Quitar**: `DELETE /rest/v1/chat_commands?id=eq.<uuid>`.

## 4. Archivos (Storage), bucket privado `chat-files`

| Qué | Petición | Notas |
|---|---|---|
| Subir | `POST /storage/v1/object/chat-files/<owner>/<conv>/<msg>/<archivo>` | Cuerpo = los bytes del archivo; `Content-Type` = su tipo; `x-upsert: true` para poder reintentar. Primero se sube y luego se llama a `send_message`. |
| Bajar | `GET /storage/v1/object/authenticated/chat-files/<ruta>` | Con `Authorization`. |
| URL firmada | `POST /storage/v1/object/sign/chat-files/<ruta>` con `{"expiresIn": 3600}` | Devuelve `{"signedURL"}` (relativa a `/storage/v1`), útil para abrir en un navegador. |

La primera carpeta de la ruta tiene que ser **tu** `user.id`: es lo que comprueba la política.

## 5. Tiempo real (Realtime, WebSocket)

`wss://<proyecto>.supabase.co/realtime/v1/websocket?apikey=<ANON_KEY>&vsn=1.0.0`

1. Unirse (mensaje al abrir):
   ```json
   {"topic": "realtime:kyora-chat", "event": "phx_join", "ref": "1", "join_ref": "1",
    "payload": {"config": {"broadcast": {"self": false}, "presence": {"key": ""},
                           "postgres_changes": [
                             {"event": "*", "schema": "public", "table": "messages"},
                             {"event": "*", "schema": "public", "table": "attachments"}]},
                "access_token": "<access_token>"}}
   ```
   Respuesta: `phx_reply` con `"status": "ok"`.
2. Latido cada 25 s: `{"topic": "phoenix", "event": "heartbeat", "payload": {}, "ref": "<n>"}`.
3. Cambios: llegan como `{"event": "postgres_changes", "payload": {"data": {"type": "INSERT" | "UPDATE" | "DELETE", "table", "record", "old_record", "commit_timestamp"}}}`. `INSERT` en `messages` = mensaje nuevo; un `UPDATE` con `deleted_at` = mensaje borrado; `INSERT` en `attachments` = adjunto del mensaje.
4. Al renovar el token: `{"topic": "realtime:kyora-chat", "event": "access_token", "payload": {"access_token": "<nuevo>"}, "ref": "<n>"}`.
5. Si se corta, reconectar con espera creciente y, al volver, llamar a `list_messages` con `p_after` = el `created_at` del último mensaje que se tenía.
