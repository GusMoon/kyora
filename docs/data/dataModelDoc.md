# DataModelDoc · Modelo de datos del ecosistema Kyora

> Versión 0.1 · 21/12/2026 · Complementa a `ecosystemRootDoc.md` (la sección 6 de ese documento es el resumen; este es el detalle).
> **Regla de este documento sobre secretos:** aquí solo aparecen **nombres de variables, ubicaciones y quién las usa**. Ningún valor real de claves, contraseñas ni del contenido de los `.env` se copia. El origen de cada dato está en la sección 8 (Fuentes y enlaces).

## Índice

1. [Alcance y convenciones](#1-alcance-y-convenciones)
2. [Modelo de la base de datos](#2-modelo-de-la-base-de-datos)
3. [Accesos](#3-accesos)
4. [Edge Functions](#4-edge-functions)
5. [Administración de Storage](#5-administración-de-storage)
6. [Protocolos de datos](#6-protocolos-de-datos)
7. [Llaves y contraseñas](#7-llaves-y-contraseñas)
8. [Fuentes y enlaces](#8-fuentes-y-enlaces)

---

## 1. Alcance y convenciones

El ecosistema tiene **tres almacenes de datos**:

| Almacén | Dónde vive | Quién escribe |
|---|---|---|
| **Supabase** (Postgres + Storage + Realtime) | Nube; un solo proyecto, plan gratuito | PC, Kyora Mobile, HERA y Edge Functions |
| **Local de la PC** | `%APPDATA%\kyora\` (cola del chat en SQLite, configuración, estado de música, clave de control) y `Documentos\Notas kyora\` | Kyora de escritorio |
| **Local del teléfono** | Preferencias, carpeta de música, carpeta Vault, notas, copia cifrada de la bóveda | Kyora Mobile y HERA |

Convenciones del esquema SQL:

- **Idempotente:** `schema.sql` y los módulos opcionales se pueden ejecutar varias veces sin perder datos. Lo destructivo vive aparte (`vaciado.sql`) y pide confirmación.
- **`owner_id`** vale `auth.uid()` por defecto; toda fila cuelga de `auth.users` con `on delete cascade`.
- **Borrado suave** (`deleted_at`) en mensajes, entradas de bóveda y eventos.
- **Funciones por RPC:** `POST /rest/v1/rpc/<nombre>`. *Invoker* = corre con los permisos de quien llama (manda la RLS); *definer* = corre con los del dueño y comprueba dentro quién llama.
- **Módulos SQL**, en este orden de instalación: `schema.sql` (base) → `server.sql` → `claude.sql` → `puente.sql` → `calendar.sql` → `hera.sql`. Cada uno depende del anterior solo en lo indicado.

## 2. Modelo de la base de datos

### 2.1 Resumen por módulo

| Módulo | Tablas | Tipos y extensiones |
|---|---|---|
| Base (`schema.sql`) | `profiles`, `conversations`, `messages`, `attachments`, `music_tracks`, `chat_commands`, `vault_meta`, `vault_entries` | Tipos `message_kind`, `message_status` |
| Puente con Claude Code (`puente.sql`) | `device_presence`, `claude_sessions`, `claude_requests`, `bridge_settings`, `claude_catalog`, `claude_commands` | — |
| Calendario (`calendar.sql`) | `events` | — |
| HERA (`hera.sql`) | `hera_messages`, `account_passwords`, `locations`, `location_tokens` | Extensión `pgcrypto` |

### 2.2 Diagrama de relaciones

```mermaid
erDiagram
    AUTH_USERS ||--|| PROFILES : "id"
    AUTH_USERS ||--o{ CONVERSATIONS : "owner_id"
    CONVERSATIONS ||--o{ MESSAGES : "conversation_id"
    MESSAGES ||--o{ ATTACHMENTS : "message_id"
    AUTH_USERS ||--o{ MUSIC_TRACKS : "owner_id (envía)"
    AUTH_USERS ||--o{ MUSIC_TRACKS : "recipient_id (recibe)"
    AUTH_USERS ||--o{ CHAT_COMMANDS : "owner_id"
    AUTH_USERS ||--o| VAULT_META : "owner_id"
    AUTH_USERS ||--o{ VAULT_ENTRIES : "owner_id"
    AUTH_USERS ||--o{ EVENTS : "owner_id"
    AUTH_USERS ||--o{ DEVICE_PRESENCE : "owner_id + device"
    AUTH_USERS ||--o{ CLAUDE_SESSIONS : "owner_id"
    AUTH_USERS ||--o{ CLAUDE_REQUESTS : "owner_id"
    AUTH_USERS ||--o| BRIDGE_SETTINGS : "owner_id"
    AUTH_USERS ||--o{ HERA_MESSAGES : "member_id (hilo) y sender_id"
    AUTH_USERS ||--o| ACCOUNT_PASSWORDS : "user_id"
    AUTH_USERS ||--o| LOCATIONS : "user_id"
    AUTH_USERS ||--o| LOCATION_TOKENS : "user_id"
```

`vault_meta` y `vault_entries` no tienen clave ajena entre sí. Quitar una cuenta de Auth borra sus filas, **no sus archivos de Storage**.

### 2.3 Tablas base

**`profiles`** (cuentas)

| Columna | Tipo | Reglas |
|---|---|---|
| `id` | uuid | PK, referencia a `auth.users` |
| `username` | text | 3–24 caracteres tras recortar; único sin distinguir mayúsculas (índice sobre `lower(username)`) |
| `email` | text | `<nombre>@kyra.local` en las cuentas creadas por el administrador, o el correo que se escriba |
| `role` | text | `admin` o `intern` (por defecto `intern`) |
| `verified` | boolean | `false` hasta canjear el código de 6 dígitos |
| `code_hash`, `code_expires_at`, `code_attempts` | text, timestamptz, integer | Hash del código, caducidad de 72 h, intentos fallidos |
| `last_seen` | timestamptz | Presencia («en línea» = menos de 90 s) |
| `created_at` | timestamptz | `now()` |

Las apps solo leen `id, username, email, role, created_at, verified, last_seen`; `code_hash` y los intentos no salen del servidor.

**`conversations`:** `id` (uuid), `owner_id`, `name` (por defecto `General`, no vacío), `created_at`. Único por `(owner_id, name)`. La conversación **«Claude»** es la única que admite texto.

**`messages`**

| Columna | Qué guarda |
|---|---|
| `id` | uuid **generado por el dispositivo** (reintentar no duplica) |
| `conversation_id`, `owner_id` | Relaciones |
| `sender_device` | `pc`, `movil`, `claude`… |
| `kind` | `text`, `image`, `file`, `audio`, `video`, `other` (sale del primer adjunto) |
| `body` | Texto (solo conversación «Claude», hasta 4000) o texto histórico |
| `status` | `pending` (en espera en el dispositivo) o `sent` |
| `sent_at`, `created_at` | Hora del dispositivo y hora de llegada al servidor |
| `edited_at`, `deleted_at` | Edición y borrado suave |
| `received_at` | Otro dispositivo confirmó que lo guardó (informativo; no borra nada) |
| `metadata` | jsonb reservado |

Índices: `(conversation_id, sent_at desc, id desc)`, `(conversation_id, created_at)` y `(received_at)` parcial. Restricción: un mensaje de tipo texto necesita cuerpo.

**`attachments`:** `id`, `message_id` (cascada), `owner_id`, `storage_path` (`<dueño>/<conversación>/<mensaje>/<archivo>`), `file_name`, `mime_type`, `size_bytes` (≥ 0), `width`, `height`, `duration_ms`, `thumb_path`, `created_at`.

**`music_tracks`**

| Columna | Qué guarda |
|---|---|
| `id` | uuid calculado por la PC a partir del vídeo y el destinatario (`uuid5`): reenviar la misma canción a la misma persona no la duplica |
| `owner_id` | Quien la manda (siempre el administrador) |
| `recipient_id` | Quien la recibe (obligatorio; puede ser el propio administrador) |
| `title`, `file_name`, `storage_path`, `mime_type` (`audio/mpeg`), `size_bytes` | Datos del MP3 |
| `playlist`, `cover_url` | Origen en YouTube y carátula |
| `received_at` | Botón «Recibido»; mientras sea nulo no debe borrarse nada |

Una fila por canción **y destinatario**; el MP3 se sube **una sola vez** por vídeo.

**`chat_commands`:** comandos con URL (`command` `^[a-z0-9_-]{1,24}$`, `url` http/https ≤ 2048). **Sin uso hoy**; se conserva por decisión.

**`vault_meta`** (la llave de la bóveda): `owner_id` (PK), `salt` (base64), `kdf_iter` (≥ 100 000; las apps usan 600 000), `verifier` (texto cifrado de comprobación), `version`, `created_at`. No se puede cambiar ni borrar desde las apps.

**`vault_entries`** (las contraseñas, cifradas): `id` (uuid del dispositivo, usado como dato asociado del cifrado), `owner_id`, `payload` (`v1.` + base64), `version`, `created_at`, `updated_at` (decide quién gana), `deleted_at`, `synced_at` (hora del servidor de la última escritura aceptada). Índice por `(owner_id, synced_at)`.

### 2.4 Tablas del puente con Claude Code

| Tabla | Clave | Columnas relevantes |
|---|---|---|
| `device_presence` | `(owner_id, device)` | `last_seen`, `info` (jsonb: incluye el `lan` de la PC) |
| `claude_sessions` | por sesión | Estado `working`, `waiting`, `asking`, `idle`, `ended`; detalle y proyecto |
| `claude_requests` | `id` | `kind` (`prompt`, `permission`, `question`), `session_id`, `project`, `tool_name`, `summary`, `options`, `status` (`pending`, `answered`, `consumed`, `expired`), `answer`, `cwd`, `model`, `new_chat`, `expires_at` (por defecto +6 h; un prompt sin entregar caduca a los 30 min) |
| `bridge_settings` | `owner_id` | Interruptor «Control móvil» y proyectos abiertos |
| `claude_catalog` | por raíz | Proyectos de la PC (carpeta raíz, lista, error) |
| `claude_commands` | `id` | Órdenes del móvil a la PC (`kind`, `payload`, estado y resultado) |

Estas tablas son **de solo lectura para las apps**; se escribe únicamente por funciones (`touch_device`, `claude_session_set`, `claude_request_create/answer/poll/expire`, `claude_prompt_claim`, `claude_prompt_orphans`, `claude_prompt_fresh/take`, `claude_projects_get/set`, `claude_catalog_set`, `claude_command_create/pending/finish`, `claude_requests_clear`, `remote_control_get/set`), todas con sesión de administrador.

### 2.5 Tablas de HERA y calendario

| Tabla | Qué guarda | Notas |
|---|---|---|
| `events` | Eventos del calendario (`owner_id`, `starts_at`, calendario, color) | Mismo esquema de sincronización que la bóveda: `sync_guard`, `synced_at`, borrado suave y Realtime |
| `hera_messages` | Un hilo por visitante: `member_id` (de quién es el hilo), `sender_id`, `body` (≤ 4000), `file_path`, `file_name`, `mime_type`, `size_bytes`, `created_at`, `read_at` | Restricciones: mensaje no vacío (texto o archivo) y `file_path` debe empezar por la carpeta del `member_id` |
| `account_passwords` | `user_id`, `password`, `updated_at` | **Copia legible de las contraseñas** que pone el administrador (ver sección 7) |
| `locations` | Una fila por persona: `sharing`, `lat`, `lng`, `accuracy`, `battery`, `recorded_at`, `updated_at` | Solo la última posición, sin historial; al dejar de compartir se borran las coordenadas |
| `location_tokens` | `user_id`, `token_hash` (único) | Huella sha256 de la clave del servicio de ubicación del teléfono |

### 2.6 Funciones SQL

| Grupo | Funciones | Seguridad |
|---|---|---|
| Chat | `ensure_default_conversation`, `is_claude_conversation`, `send_message`, `list_messages`, `delete_message`, `confirm_messages_received`, `message_json` | Invoker |
| Música | `add_music_track` (solo admin), `list_music_tracks` (las que **recibe** quien llama), `confirm_track_received` (solo el destinatario; solo toca `received_at`) | Invoker / invoker / definer |
| Cuentas | `is_admin`, `handle_new_user`, `my_profile`, `username_available`, `list_recipients`, `claim_account`, `touch_presence`, `list_presence` | Definer |
| Sistema | `sync_guard` (trigger), `server_stats` | Definer |
| HERA | `hera_mark_read`, `hera_threads` (invoker), `admin_set_password`, `admin_credentials`, `location_start`, `location_stop`, `location_off`, `location_report`, `location_forget` (interna) | Definer salvo `hera_threads` |

Detalles de comportamiento:

- **`send_message`:** atómica e idempotente; `kind` sale del primer adjunto. Errores: `attachments_required`, `body_required`, `attachments_must_be_an_array`, `message_id_taken`.
- **`list_messages`:** de 1 a 200 (50 por defecto), del más antiguo al más nuevo; `p_before` usa `sent_at`, `p_after` usa `created_at`; omite borrados.
- **`add_music_track`:** repetir el mismo `p_id` actualiza. Errores: `not_admin`, `unknown_recipient`, `file_missing` (el MP3 ya no está en Storage), `track_id_taken`.
- **`confirm_track_received`:** única vía del destinatario; error `unknown_track` si no existe o no es suya.
- **`claim_account`:** errores `no_profile`, `code_expired`, `code_locked`, `code_invalid`.
- **`server_stats`:** devuelve tamaños y conteos (`db_bytes`, `storage_bytes`, `storage_objects`, buckets y las 12 tablas mayores).

### 2.7 Triggers, Realtime e índices

- **Triggers:** `on_auth_user_created` (crea el perfil `intern`), `vault_entries_sync_guard` y `events_sync_guard` (ignoran en silencio una actualización con `updated_at` igual o anterior; en las aceptadas fijan `synced_at`), `messages_no_text` (solo la conversación «Claude» admite texto).
- **Realtime** (publicación `supabase_realtime`, todas con `replica identity full`): `messages`, `attachments`, `music_tracks`, `device_presence`, `claude_sessions`, `claude_requests`, `bridge_settings`, `claude_catalog`, `claude_commands`, `hera_messages`, `locations`. La RLS decide quién recibe cada cambio.
- **Sin tareas programadas:** `pg_cron` se desprogramó el 29/11/2026; nada se borra solo.

### 2.8 Almacén local de la PC

La cola del chat vive en SQLite (`chat.sqlite`):

| Tabla local | Para qué |
|---|---|
| `messages` | Espejo y bandeja de salida; `status` (`pending` o `sent`), `cloud` (1 mientras está en la nube), `received_sent` (1 cuando se avisó al servidor de que esta PC guardó el envío) |
| `attachments` | Archivos; `kept` (1 = ya está en la carpeta del Server de la PC; 0 = falta; 2 = ya no se puede conseguir) |
| `cloud_deletes` | Borrados de la nube pendientes por falta de red |
| `meta` | Clave y valor |

Además: `music_sync.json` (canciones pendientes, enviadas y ya subidas) y `music.json`.

## 3. Accesos

### 3.1 Roles

| Rol | Quién | Puede |
|---|---|---|
| `admin` verificado | Gustavo | Chat, subir archivos, enviar música, gestionar cuentas, comandos, su bóveda, ver todos los hilos de HERA, ver las contraseñas guardadas y las ubicaciones |
| `intern` (visitante) | Familia y amigos (máximo 5) | Ver y confirmar la música que recibe, su bóveda, su hilo de HERA, compartir su ubicación; **no** usa el chat de Kyora ni sube a `chat-files` |
| `anon` | Sin sesión | Solo `username_available`, `location_off` y `location_report` |
| `service_role` | Edge Functions | Todo (salta la RLS) |

«Administrador» significa siempre `role = 'admin'` **y** `verified = true` (función `is_admin()`).

### 3.2 Seguridad por fila

| Tabla | Leer | Crear | Cambiar | Borrar |
|---|---|---|---|---|
| `profiles` | el propio; admin, todos (solo columnas públicas) | nadie | nadie | nadie |
| `conversations` | dueño | dueño y admin | dueño | dueño |
| `messages` | dueño | dueño, admin y en conversación propia | dueño | dueño |
| `attachments` | dueño | dueño, admin y en mensaje propio | dueño | dueño |
| `music_tracks` | dueño o destinatario | dueño y admin | dueño y admin | dueño y admin |
| `chat_commands` | dueño | dueño y admin | dueño y admin | dueño |
| `vault_meta` | dueño | dueño | nadie | nadie |
| `vault_entries` | dueño | dueño | dueño | nadie (borrado suave) |
| `events` | dueño | dueño | dueño | borrado suave |
| Tablas del puente | dueño (solo lectura) | solo por función | solo por función | solo por función |
| `hera_messages` | el hilo propio; admin, todos | en el hilo propio (admin, en cualquiera) | nadie (solo `hera_mark_read`) | lo que uno envió |
| `locations` | la propia fila o admin | solo por función | solo por función | solo por función |
| `account_passwords`, `location_tokens` | **nadie** (sin permisos de tabla) | solo por función | solo por función | por cascada |

Todas las políticas son para el rol `authenticated`. Las apps no tienen `grant` explícito en las tablas más antiguas (dependen de los permisos por defecto de Supabase); `hera.sql` sí los declara.

### 3.3 Permisos de ejecución de funciones

- **Con sesión** (`authenticated`): todas las funciones de la sección 2.6; las de administración comprueban `is_admin()` dentro y responden `not_admin` (código 42501).
- **Sin sesión** (`anon`): `username_available`, `location_off(p_token)` y `location_report(p_token, …)`. Las dos de ubicación se autentican con la clave propia del teléfono, no con la sesión.
- **Revocadas a `public` y `anon`:** el resto de funciones del módulo HERA.

### 3.4 Cómo entra cada pieza

| Pieza | Credencial | Dónde se guarda |
|---|---|---|
| Kyora de escritorio | Correo y contraseña del administrador + clave pública | `%APPDATA%\kyora\chat.env` (prioridad) o `server/supabase/.env` |
| Kyora Mobile | Clave pública compilada dentro de la app; correo y contraseña **se escriben en la pantalla de acceso** | La sesión la guarda el SDK; la contraseña no va en la app |
| HERA | Igual que Kyora Mobile, con cuenta de visitante; código de 6 dígitos la primera vez | Sesión local; después funciona sin conexión |
| Edge Function | JWT de quien llama + clave de servicio (inyectada por Supabase) | No está en ningún archivo del proyecto |
| Servicio de ubicación de HERA | Clave propia del teléfono (solo sirve para reportar posición) | Teléfono; el servidor guarda solo su huella |

Registro público **desactivado** (si estuviera activo, cualquiera con la clave pública podría crear cuenta). La primera ejecución de `schema.sql` con la tabla de perfiles vacía vuelve administradores verificados a todos los usuarios existentes: la cuenta de Gustavo debe crearse antes que cualquier otra.

## 4. Edge Functions

### 4.1 `admin-users`

| Aspecto | Detalle |
|---|---|
| Ruta | `POST /functions/v1/admin-users` (y `OPTIONS` para CORS) |
| Runtime | Deno; importa `@supabase/supabase-js` 2.45.4 |
| Despliegue | `supabase functions deploy admin-users` desde `server/`, **con** verificación de JWT |
| Autenticación | Cabecera `Authorization: Bearer <jwt>` del administrador |
| Comprobaciones | Valida el JWT con `auth.getUser()`, llama a `is_admin()` con la sesión de quien llama y solo entonces usa la clave de servicio |
| Variables | `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY` (las pone Supabase solo) |

**Acciones** (cuerpo JSON con `action`):

| Acción | Entrada | Salida | Efecto |
|---|---|---|---|
| `create` | `username`, `password`, `role?` (`admin` o `intern`, por defecto `intern`), `email?` | `{id, username, email, role, code}` con estado 201 | Crea el usuario en Auth con correo confirmado, el trigger crea el perfil, la función fija rol y el código de 6 dígitos (se muestra **una sola vez**). Si el perfil falla, borra el usuario para no dejar una cuenta a medias. Con correo propio y nombre repetido añade un sufijo numérico |
| `set_role` | `user_id`, `role` | `{ok: true}` | Cambia el rol |
| `regenerate_code` | `user_id` | `{code}` | Nuevo código; la cuenta vuelve a quedar sin verificar |
| `remove` | `user_id` | `{ok: true}` | Borra el usuario en Auth; el perfil cae en cascada |

**Reglas** (`rules`): nombre de 3 a 24 caracteres en minúsculas, números, punto, guion y guion bajo, que empieza y acaba en letra o número y sin `..`; contraseña de 6 a 72; correo ≤ 254; código de 6 dígitos con ceros a la izquierda, sin sesgo de módulo; hash `sha256(código + id)` en hexadecimal (tiene que coincidir con lo que calcula `claim_account`); caducidad de 72 h.

**Errores:** `unauthorized` (401), `not_admin` (403), `method_not_allowed` (405), `bad_request`, `unknown_action`, `invalid_username`, `invalid_password`, `invalid_role`, `invalid_email`, `username_taken` (409), `email_taken`, `create_failed`, `cannot_change_self` (409, no puedes cambiar ni borrar tu propia cuenta), `user_not_found` (404), `server_error` (500).

**Pruebas:** las reglas se prueban con `node --test` (7 pruebas); no se ejecutaron en Deno.

### 4.2 Funciones retiradas

`cleanup-expired` (borrado automático por antigüedad) se retiró el 29/11/2026; `supabase functions delete cleanup-expired` es opcional.

### 4.3 Qué hace la base de datos que podría ser una función

Las reglas del negocio viven en funciones SQL (RPC), no en Edge Functions. Solo la gestión de cuentas necesita una Edge Function porque requiere la clave de servicio para crear usuarios en Auth.

## 5. Administración de Storage

### 5.1 Buckets

| Bucket | Visibilidad | Límite por archivo | Contenido |
|---|---|---|---|
| `chat-files` | Privado | 50 MB (52 428 800 bytes) | Adjuntos del chat, música y nube del administrador |
| `hera-files` | Privado | 25 MB (26 214 400 bytes) | Archivos de los hilos de HERA |

### 5.2 Rutas

| Ruta | Contenido | Fila asociada |
|---|---|---|
| `chat-files/<dueño>/<conversación>/<mensaje>/<archivo>` | Adjuntos del chat | `attachments` |
| `chat-files/<dueño>/music/<id del vídeo>/<archivo>` | MP3 enviados desde la PC | `music_tracks` (una fila por destinatario, un solo archivo) |
| `chat-files/<dueño>/cloud/<ms>-<nombre>` | Lo que se sube desde la Nube del móvil | **Ninguna**: se gestiona solo por Storage |
| `hera-files/<visitante>/<mensaje>/<nombre>` | Archivos del hilo | `hera_messages` |

La primera carpeta de la ruta siempre es el id del dueño (o del visitante), y de ahí depende la política.

### 5.3 Políticas

| Política | Permite |
|---|---|
| `chat-files: owner select` | El dueño lee su carpeta |
| `chat-files: owner insert` / `update` | El dueño **si es administrador** (un visitante no puede usar tu almacenamiento) |
| `chat-files: owner delete` | El dueño borra su carpeta |
| `chat-files: recipient select` | Un destinatario baja un MP3 si hay una fila en `music_tracks` con esa ruta y él como destinatario |
| `hera-files: thread select / insert / update / delete` | El visitante en su carpeta y el administrador en todas |

### 5.4 Capacidad y borrado

- El plan gratuito da **1 GB** de archivos y **500 MB** de base de datos. El móvil avisa al 80 % (con `server_stats`).
- **Nada se borra solo.** Lo borran las apps: en el chat, primero los objetos de Storage y después la fila de `messages` (los adjuntos caen en cascada); en la música, la fila y luego el MP3.
- **Supabase bloquea borrar archivos con SQL** (dejaría objetos huérfanos), por eso `vaciado.sql` no toca Storage y la limpieza de `chat-files/<id>/cloud` se hace a mano desde el panel. **No vacíes el bucket entero**: ahí están el chat y la música.
- Las canciones enviadas cuentan contra el 1 GB hasta que se mueven a un álbum del teléfono (que las borra del servidor) o se borran a mano.
- Con 5 visitantes y el 1 GB repartido, el presupuesto ronda 200 MB por persona (cálculo orientativo).
- La PC guarda su propia copia de cada archivo en `Documentos\Kyora Server`; «Quitar de la nube» conserva esa copia y «Borrar» quita las dos.

### 5.5 Tareas de administración

| Tarea | Cómo |
|---|---|
| Ver uso | `server_stats` (el móvil lo muestra en Servidor y Config) o el panel de Supabase |
| Limpiar música acumulada | Borrar `chat-files/<tu id>/music/` desde el panel, o mover las canciones a un álbum en Kyora Mobile |
| Limpiar la nube | `chat-files/<tu id>/cloud/` desde el panel o desde la Nube del móvil |
| Cambios destructivos | Respaldo → desplegar funciones → actualizar apps → vaciar Storage a mano → `vaciado.sql` → `schema.sql` |
| Respaldo de datos | Consulta SQL que exporta cada tabla de `public` como JSON; **los archivos de Storage no entran** y se descargan del panel |

## 6. Protocolos de datos

### 6.1 Envío de un archivo o mensaje (PC y móvil)

1. El dispositivo genera el uuid del mensaje y lo guarda **primero en local** con estado `pending`.
2. Sube los archivos a Storage (`chat-files/<dueño>/<conversación>/<mensaje>/<archivo>`).
3. Llama a `send_message` con el id y los adjuntos; la función es atómica e idempotente. Si responde bien, el mensaje pasa a `sent`.
4. Sin conexión queda `pending` y se reintenta solo. Como el id lo crea el dispositivo, un reintento nunca duplica (`message_id_taken` indica que ya existe).
5. El otro dispositivo recibe el cambio por Realtime. La PC, al guardar el archivo, llama a `confirm_messages_received` (solo mensajes de **otro** dispositivo), que fija `received_at`; es informativo y no borra nada.

### 6.2 Música: de YouTube al móvil

```
 PC: baja el MP3 (yt-dlp+FFmpeg, carpeta temporal)
   └─► sube a chat-files/<dueño>/music/<vídeo>/<archivo>   (una sola vez por vídeo)
   └─► add_music_track  → fila en music_tracks (una por destinatario; id uuid5 de vídeo+destinatario)
   └─► borra el MP3 temporal
 Móvil: list_music_tracks (las que él recibe) ── Realtime avisa de filas nuevas
```

- Si la canción ya estaba subida y se manda a otra persona, solo se registra la fila: no se baja ni se sube otra vez.
- Si no hay internet o sesión, queda pendiente en `music_sync.json` y se reintenta cada 30 s, también al reabrir Kyora.
- Errores de la base y su significado: `unknown_recipient` (la persona no existe), `not_admin` (solo el administrador manda música), `file_missing` (el MP3 ya no está en Storage), `track_id_taken`.

### 6.3 Recibir canciones y moverlas a las carpetas locales (borrado automático del servidor)

Este es el protocolo que citas. En Kyora Mobile las canciones enviadas viven en el servidor hasta que se mueven a un álbum del teléfono:

```
 moveToAlbum(canción, álbum)
   1. bajar el MP3        ──► downloadTrack (Storage)
   2. guardarlo en la carpeta del álbum (en el teléfono) y marcarlo guardado
        ├─ si falla bajar o guardar:  NO se borra nada; se avisa el motivo
        └─ si va bien, siguiente paso
   3. deleteTrack:
        a) borra la FILA de music_tracks  (si la RLS no deja, no se toca el archivo)
        b) borra el MP3 de Storage
        c) si la cuenta no puede borrar (0 filas):  confirm_track_received → «Recibido»
```

Reglas del protocolo:

- **Orden seguro:** el servidor solo se toca **después** de que el archivo quedó guardado en el teléfono. Si algo falla antes, no se pierde nada.
- **Quién puede borrar:** solo el administrador dueño de la fila (políticas de `music_tracks` y de Storage). Un visitante solo puede marcar «Recibido»; por eso en HERA se mueve con la opción `keepOnServer`: confirma la recepción y **deja la canción en el servidor** (la envió otra persona).
- **Botón «Recibido» manual:** si la canción aún no está guardada, la guarda primero; si no se puede guardar, **no avisa** al servidor. Llama a `confirm_track_received`, que solo escribe `received_at`.
- **`received_at` no borra nada por sí solo:** es una marca; el borrado lo hace el protocolo anterior. Ninguna tarea programada borra canciones.
- Si el borrado del servidor falla después de guardar, el mensaje dice «Movida… pero no se pudo borrar del servidor» y la canción queda disponible para reintentar.

**Riesgo a vigilar (deducido del código, no probado):** el MP3 se sube una sola vez por vídeo y varias filas pueden apuntar a la misma ruta. Al borrar desde Kyora Mobile se elimina el archivo de Storage; si esa misma canción también se envió a un visitante, su fila quedaría apuntando a un archivo que ya no existe (`file_missing` al reenviar y error al bajar). Convendría borrar el archivo solo cuando ninguna otra fila use esa ruta.

### 6.4 Chat familiar de HERA

1. El visitante escribe (texto hasta 4000, archivos hasta 25 MB); se guarda en local y se envía con la misma idea de «en espera».
2. El archivo sube a `hera-files/<visitante>/<mensaje>/<nombre>`; la restricción `own_file` impide colgar un archivo de otro hilo.
3. Se inserta en `hera_messages` (`member_id` = el hilo, `sender_id` = quien escribe).
4. Realtime avisa a la otra parte; HERA y Kyora Mobile (sección Familia) muestran notificaciones locales con la app abierta o escuchando en segundo plano (no hay push).
5. La lectura se marca con `hera_mark_read(p_member)`: solo marca lo que escribió **la otra persona**.
6. El administrador lista los hilos con `hera_threads()`: cada visitante, su último mensaje y los no leídos.
7. Cada quien borra solo lo que envió.

### 6.5 Contraseñas y cuentas

1. El administrador crea la cuenta con `admin-users` (`create`): recibe un **código de 6 dígitos** una sola vez; en la base solo queda `sha256(código + id)`.
2. La persona entra y canjea el código con `claim_account` (vale 72 h; 5 intentos).
3. Además, desde Kyora Mobile el administrador puede fijar la contraseña con `admin_set_password`, que la cambia en Auth y guarda una copia legible en `account_passwords` (ver sección 7).

### 6.6 Bóveda de contraseñas (cifrado en el dispositivo)

1. Al crear la bóveda: se genera una **sal aleatoria de 16 bytes**; la llave AES-256 sale de la contraseña maestra (normalizada NFKC) con PBKDF2-SHA-256, 600 000 vueltas.
2. Cada texto se cifra con AES-GCM de 256 bits, IV aleatorio de 12 bytes y el **id de la fila como dato asociado**: una entrada copiada a otra fila no se descifra. Formato: `v1.` + base64(IV ‖ texto cifrado ‖ etiqueta de 16 bytes).
3. `vault_meta` guarda `salt`, `kdf_iter` y un `verifier` (un texto conocido cifrado) para comprobar la contraseña maestra.
4. `vault_entries.payload` lleva todo cifrado (servicio, usuario, contraseña, web y notas); el servidor nunca ve nada en claro.
5. **Sincronización:** gana el `updated_at` más reciente; `sync_guard` ignora actualizaciones iguales o anteriores y fija `synced_at`; el borrado es suave.
6. **Sin recuperación:** olvidar la contraseña maestra pierde los datos. El formato es compatible byte a byte con la app antigua Merida, hoy retirada.

### 6.7 Calendario y notas

- **Calendario:** se guarda en el teléfono y se sincroniza con `events` por el mismo esquema que la bóveda (`updated_at`, `synced_at`, borrado suave). Sin la tabla, la sección avisa y guarda solo en el teléfono.
- **Notas del móvil:** locales, con versiones; «Subir» las manda como Markdown al servidor y «Actualizar» deja una versión nueva en el historial.
- **Notas de la PC:** un `.md` por nota en `Documentos\Notas Kyora`, sin base de datos.

### 6.8 Presencia, ubicación y puente

- **Presencia:** latido cada 30 s (`touch_device` por dispositivo, `touch_presence` por cuenta); en línea si el último latido tiene menos de 90 s y no hubo `bye`.
- **Ubicación (HERA):** `location_start()` genera una clave aleatoria, guarda su sha256 y marca `sharing`; el teléfono reporta con `location_report` (devuelve `false` si la clave ya no vale: el teléfono se detiene); `location_stop` y `location_off` borran clave y coordenadas. Solo la última posición, sin historial.
- **Puente con Claude Code:** el prompt entra como fila `claude_requests` (`prompt`), el hook de la PC lo reclama con `claude_prompt_claim`, los permisos van y vuelven por `permission`/`question`, y los estados viejos se tratan como `idle` (`waiting` 12 min, `asking` 5 min, `working` 1 h). Tiempos y detalle en `ecosystemRootDoc.md`, sección 6.5.
- **Control por Wi-Fi:** no usa Supabase; solo se descubre mediante el campo `lan` del latido.

### 6.9 Estados y errores comunes

| Situación | Resultado |
|---|---|
| Sin conexión al enviar | Queda `pending`; se reintenta |
| Mensaje repetido | `message_id_taken` / idempotente |
| Cuenta no administradora intenta subir a `chat-files` | Rechazada por la política de Storage |
| Falta ejecutar `hera.sql` | La app lo dice («Falta ejecutar … hera.sql») a partir de los códigos `PGRST202`, `PGRST205`, `42883` y `42P01` |
| Código vencido o inválido | `code_expired` / `code_invalid`; el bloqueo a los 5 intentos no actúa (ver 7.5) |

## 7. Llaves y contraseñas

> Solo nombres, ubicaciones y responsables. **No hay valores en este documento.**

### 7.1 Inventario

| Nombre | Qué es | Dónde se guarda | Quién la usa | ¿En Git? |
|---|---|---|---|---|
| `SUPABASE_URL` | Dirección del proyecto | `server/supabase/.env`; `%APPDATA%\kyora\chat.env`; `env.json` del móvil | PC, Kyora Mobile, HERA | No |
| `SUPABASE_ANON_KEY` | Clave pública (rol `anon`) | Igual que la anterior; **queda compilada dentro del APK** | Las tres apps | No (los archivos están en `.gitignore`) |
| `CHAT_EMAIL`, `CHAT_PASSWORD` | Cuenta de administrador de la PC | `chat.env` (prioridad) o `.env` | Kyora de escritorio y los hooks de Claude Code | No |
| `CHAT_DEVICE` / `DEVICE` | Nombre del dispositivo (`pc`, `movil`) | `.env` / variable de compilación | PC / móvil | No |
| `SUPABASE_SERVICE_ROLE_KEY` | Clave de servicio (salta la RLS) | **Solo** la inyecta Supabase en las Edge Functions | `admin-users` | **Nunca en el proyecto** |
| JWT de sesión | Token de la persona que inició sesión | SDK de Supabase en cada dispositivo | Todas las llamadas con sesión | No |
| Clave del Control | 32 caracteres hexadecimales | Archivo `control.key` en `%APPDATA%\Kyora`; se publica en `device_presence.info.lan` | PC (autentica) y móvil administrador (firma el reto) | No |
| Contraseña maestra de la bóveda | La escribe la persona | **No se guarda** en ningún sitio | Cifrado en el teléfono | — |
| `vault_meta` (`salt`, `verifier`) | Datos públicos para derivar y comprobar la llave | Supabase | Kyora Mobile (bóveda) | No |
| Código de 6 dígitos | Verificación de cuenta nueva | Solo su hash `sha256(código + id)` en `profiles` | `admin-users` y `claim_account` | — |
| `account_passwords.password` | Copia legible de contraseñas puestas por el administrador | Supabase (tabla sin permisos directos) | `admin_credentials`, `admin_set_password` | — |
| Clave del servicio de ubicación | Token aleatorio por visitante | Teléfono; el servidor guarda solo `token_hash` | `location_report`, `location_off` | — |
| Llave de firma del APK | Llave de depuración de la PC | `%USERPROFILE%\.android\debug.keystore` | `compilarAdmin.bat` y `compilarHera.bat` | No |
| Cookies de YouTube | Opcional, si el navegador falla | `%APPDATA%\kyora\cookies.txt` | yt-dlp en la PC | No |
| `KYORA_CLAUDE` | Ruta de Claude Code si no está en el PATH | Variable de entorno | Reanudador de sesiones | No |
| Sesión de la CLI de Supabase | Acceso para desplegar funciones | Cuenta del administrador en la PC (`supabase login`) | Despliegues | No |

### 7.2 Cadena de las credenciales hasta la app

```
 server/supabase/.env  ──(prepararMovil.bat)──►  platform/mobile/env.json
                                                    └─(--dart-define-from-file)─► APK  (solo URL + clave pública + nombre de dispositivo)
 La contraseña del administrador NO entra en el APK: se escribe en la pantalla de acceso.
```

### 7.3 Reglas para contraseñas y códigos

| Elemento | Regla |
|---|---|
| Contraseña de cuenta | 6 a 72 caracteres |
| Nombre de usuario | 3 a 24 caracteres, minúsculas, números y `. _ -` |
| Código de verificación | 6 dígitos, caduca a las 72 h, 5 intentos, solo su hash en la base |
| Bóveda | PBKDF2-SHA-256 con 600 000 iteraciones (la base exige al menos 100 000) y AES-GCM de 256 bits |
| Control por Wi-Fi | HMAC-SHA256 del reto de 16 bytes con la clave; la clave no viaja por la red |

### 7.4 Dónde se mueve cada llave

- **PC → Supabase:** correo y contraseña del administrador (inicio de sesión) y MP3.
- **Supabase → PC/móvil:** JWT de sesión; la clave del Control viaja dentro de la fila de presencia (legible solo por el administrador).
- **Móvil → PC por Wi-Fi:** solo la firma HMAC del reto, nunca la clave.
- **Administrador → Supabase:** contraseña nueva de un visitante, que se guarda en Auth (hash) **y** en `account_passwords` (texto legible).

### 7.5 Riesgos y recomendaciones

| Riesgo | Detalle | Recomendación |
|---|---|---|
| **Contraseñas legibles en la base** | `account_passwords` guarda en texto las contraseñas que pone el administrador; la tabla no tiene permisos directos, pero quien entre a la cuenta de administrador o al panel de Supabase las ve todas (el propio SQL lo advierte) | Es una decisión de conveniencia (recuperar claves de familiares); si no es necesaria, pedir cambio de contraseña al primer inicio en lugar de guardarla. Con solo 5 visitantes, el riesgo es acotado pero real |
| **Credenciales del administrador en un archivo** | `CHAT_EMAIL` y `CHAT_PASSWORD` en texto en `.env` o `chat.env` | Preferir `chat.env` fuera del repositorio; evaluar el almacén de credenciales de Windows |
| **Clave del Control dentro de Supabase** | Comprometer la cuenta de administrador de Supabase equivale a controlar la PC en la red local | Rotar `control.key` si se sospecha; mantener la contraseña del administrador fuerte |
| **Intentos del código no se bloquean** | `claim_account` lanza error después de sumar el intento, y el error revierte la suma, así que el límite de 5 nunca actúa | Devolver `false` en vez de lanzar, o registrar el intento aparte |
| **Funciones accesibles sin ser administrador** | `username_available` (sin sesión) y `server_stats` (cualquier cuenta) | Quitar el permiso a `anon` y exigir `is_admin()` |
| **`location_off` y `location_report` sin sesión** | Se autentican solo con la clave del teléfono | Aceptable por diseño; la clave solo sirve para reportar posición |
| **Llave de firma del APK** | Si se pierde, los APK nuevos no se instalan encima | Guardar una copia de `debug.keystore` fuera de la PC |
| **`supabase/.temp/linked-project.json` versionado** | Expone la referencia del proyecto, no un secreto, pero no debería estar en Git | Quitarlo del control de versiones |
| **Sin recuperación de la bóveda** | Decisión consciente | Considerar una exportación cifrada de respaldo |

## 8. Fuentes y enlaces

Cada fuente indica de dónde se obtuvo la información y qué secciones de este documento la usan. «Directa» = se leyó el contenido; «Parcial» = se leyó solo una parte; «Inferida» = se dedujo de nombres, tamaños o documentación.

| Fuente | Ubicación | Tipo | Usada en |
|---|---|---|---|
| Esquema base | `docs/data/schema.sql` | Directa, por secciones (tablas, políticas, funciones principales) | 2.3, 2.6, 2.7, 3.2, 5.3, 6.3 |
| Módulo del chat familiar, contraseñas y ubicación | `docs/data/hera.sql` | Directa | 2.5, 2.6, 3.2, 3.3, 5.3, 6.4, 6.8, 7.1 |
| Módulo del puente con Claude Code | `docs/data/puente.sql` | Directa, parcial (tablas, políticas y nombres de funciones) | 2.4, 2.7, 6.8 |
| Módulos antiguos del Server | `server.sql`, `claude.sql` | Directa, parcial (nombres) | 1, 2.7 |
| Calendario | `docs/data/calendar.sql` | Directa, parcial (cabecera, índices, políticas) | 2.5, 6.7 |
| Limpieza destructiva | `docs/data/vaciado.sql` | Inferida, por su documentación | 1, 5.4 |
| Modelo de datos documentado | `server/supabase/MODELO.md` (v. del 28/11, con actualizaciones posteriores) | Directa | 2, 3, 4, 5, 6 |
| Puesta en marcha y cambios del Server | `server/supabase/README.md` | Directa | 1, 3.4, 5.5 |
| Ejemplos de peticiones | `server/supabase/endpoints.md` | No leída en este documento | — |
| Edge Function de cuentas | `server/supabase/functions/admin-users/` (código principal y reglas) | Directa | 4, 6.5, 7.3 |
| Repositorio de Supabase en la app | `platform/mobile/lib/kyora/data/chatRepository.dart` | Directa, por funciones clave | 5.4, 6.3, 6.4, 6.5 |
| Contrato de música del móvil | `lib/kyora/data/musicBackend.dart` | Directa | 6.3 |
| Controlador de música del móvil | `lib/kyora/state/musicController.dart` | Directa, por la lógica de mover y confirmar | 6.3 |
| Cifrado de la bóveda | `lib/kyora/data/passwordVault.dart` | Directa | 6.6, 7.3 |
| Configuración de la app | `lib/kyora/config.dart` | Directa | 3.4, 5.1, 7.2 |
| Sincronización de música de la PC | `platform/desktop/kyora/music/sync.py` | Directa, parcial (descripción y lógica de ids) | 6.2 |
| Cola local de la PC | `platform/desktop/kyora/chat/store.py` | Directa, parcial (esquema) | 2.8, 6.1 |
| Lectura de credenciales de la PC | `platform/desktop/kyora/chat/env.py` | Directa (solo nombres de variables) | 3.4, 7.1 |
| Servidor de control por Wi-Fi | `platform/desktop/kyora/control/server.py` | Directa (ya leído antes) | 7.1, 7.4 |
| Puente PC↔móvil | `docs/bridgePcMobile.md` | Directa, apartados 1 a 10 | 2.4, 6.8 |
| Documento raíz | `docs/ecosystemRootDoc.md` | Directa (redactado en esta sesión) | 1, 6.8 |
| Credenciales reales | `server/supabase/.env`, `platform/mobile/env.json` | **No abiertas** a propósito | 7 (solo nombres, tomados de documentación y código) |
| Código de HERA y datos de Realtime en `locations` | `platform/mobile/lib/hera/` | Inferida (solo nombres y arranque leídos) | 2.5, 6.4 |

**Notas de fiabilidad**

- Las funciones del puente se describen por sus nombres y por la documentación; no se leyó el cuerpo de cada una.
- Algunos detalles de `events` (nombres exactos de columnas) se tomaron de la cabecera y los índices, no de la definición completa.
- El riesgo del archivo compartido de música (6.3) es una deducción del código; no se probó con datos reales.
- Nada se ejecutó contra Supabase ni se compiló durante la redacción.
