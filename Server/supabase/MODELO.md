# Kyora · Modelo de datos y funciones de Supabase

Versión del 28/11/2026. Describe lo que crea [`schema.sql`](schema.sql) después de la reducción del proyecto.

## 1. Resumen

| Elemento | Cantidad | Cuáles |
|---|---|---|
| Tablas (`public`) | 8 | `profiles`, `conversations`, `messages`, `attachments`, `music_tracks`, `chat_commands`, `vault_meta`, `vault_entries` |
| Funciones SQL | 20 | cuentas (8), chat (7, con `is_claude_conversation`), música (3), `sync_guard`, `server_stats` |
| Tipos | 2 | `message_kind`, `message_status` |
| Triggers | 3 | `on_auth_user_created`, `vault_entries_sync_guard`, `messages_no_text` |
| Buckets de Storage | 1 | `chat-files` (privado, 50 MB por archivo) |
| Realtime | 3 tablas | `messages`, `attachments`, `music_tracks` |
| Edge Functions | 1 | `admin-users` |
| Tareas programadas | 0 | Nada se borra solo (desde el 29/11/2026) |

### Archivos de esta carpeta

| Archivo | Para qué | Cuándo |
|---|---|---|
| `schema.sql` | Crea todo lo anterior. Idempotente y **no borra nada**. | Al instalar y tras cada cambio. |
| `vaciado.sql` | Borra lo que se dejó de usar. **Destructivo.** | Una sola vez, en una base ya existente. |
| `server.sql` | Server solo de archivos y sin borrado automático. No borra datos. | Una vez, en una base ya existente. |
| `claude.sql` | La conversación por nombre y el texto solo en «Claude» (avisos de Claude Code). No borra datos. | Una vez, en una base ya existente, después de `server.sql`. |
| `hera.sql` | HERA: chat familiar, contraseñas guardadas y ubicación. No borra datos. | Una vez, en una base ya existente. |
| `functions/` | Código de las Edge Functions. | Se despliegan. |
| `endpoints.md` | Ejemplos de las peticiones HTTP. | Referencia. |
| `README.md` | Puesta en marcha. | Referencia. |

## 2. Aplicar los cambios a tu proyecto (en este orden)

> El orden importa: la limpieza y las apps anteriores consultan tablas que `vaciado.sql` borra.

### Paso 1. Respaldo

En **SQL Editor**, ejecuta esta consulta y descarga el resultado (**Download CSV**). Guarda una copia de **todas** las tablas de `public`, una fila por tabla con sus filas en JSON:

```sql
drop table if exists respaldo;
create temp table respaldo (tabla text, filas jsonb);
do $$
declare t text;
begin
  for t in select tablename from pg_tables where schemaname = 'public' loop
    execute format('insert into respaldo select %L, coalesce(jsonb_agg(x), ''[]''::jsonb) from public.%I x', t, t);
  end loop;
end $$;
select tabla, jsonb_array_length(filas) as cuantas, filas::text as filas from respaldo order by tabla;
```

- Guarda el archivo **fuera del repositorio**: contiene datos privados (la bóveda va cifrada, pero `profiles` trae correos y hashes de códigos).
- Los **archivos** de Storage no entran en la consulta. Descarga desde el panel los que quieras conservar de `chat-files/<tu id>/cloud/` y de `family-files`.

### Paso 2. Desplegar las funciones nuevas

```
supabase functions deploy admin-users
```

Sin la CLI, pega el contenido de `index.ts` en **Edge Functions** del panel (`admin-users` necesita además `rules.ts`).

### Paso 3. Actualizar las apps

Instala la nueva Kyora Mobile (`scripts\Mobile\compilar_admin.bat`) y abre Kyora desde `Platform\Desktop`.

### Paso 4. Vaciar Storage (a mano)

Supabase bloquea el borrado de archivos con SQL (dejaría archivos huérfanos en el almacenamiento).

- `chat-files` → carpeta con tu id de usuario → `cloud` → selecciona todo y borra. **No vacíes el bucket entero**: ahí están los archivos del chat y la música.
- `family-files` → **Empty bucket** → **Delete bucket**.

La función de la nube se conserva: la carpeta `cloud/` se vuelve a crear al subir algo.

### Paso 5. `vaciado.sql`

Pega el archivo entero, cambia `'NO'` por `'BORRAR'` en la línea marcada y ejecuta. Va en una transacción: si algo falla, no se borra nada. La última consulta enseña lo que queda: 8 tablas.

### Paso 6. `schema.sql`

Ejecútalo para dejar la base igual que una instalación nueva. **No vuelvas a ejecutar una versión anterior de `schema.sql`**: recrearía todo lo borrado.

## 3. Diagrama

```mermaid
erDiagram
    AUTH_USERS ||--|| PROFILES : "tiene"
    AUTH_USERS ||--o{ CONVERSATIONS : "owner_id"
    CONVERSATIONS ||--o{ MESSAGES : "conversation_id"
    MESSAGES ||--o{ ATTACHMENTS : "message_id"
    AUTH_USERS ||--o{ MUSIC_TRACKS : "owner_id (envía)"
    AUTH_USERS ||--o{ MUSIC_TRACKS : "recipient_id (recibe)"
    AUTH_USERS ||--o{ CHAT_COMMANDS : "owner_id"
    AUTH_USERS ||--o| VAULT_META : "owner_id"
    AUTH_USERS ||--o{ VAULT_ENTRIES : "owner_id"
```

Todas las referencias a `auth.users` son `on delete cascade`: quitar una cuenta borra sus filas (no sus archivos de Storage). `vault_meta` y `vault_entries` no tienen clave ajena entre sí.

## 4. Modelo de acceso

| Rol | Quién es | Puede |
|---|---|---|
| `admin` verificado | Tú | Chat, subir archivos, mandar música, gestionar cuentas, comandos, su bóveda. |
| `intern` (visitante) | Otras cuentas | Ver y confirmar la música que recibe; su propia bóveda; su perfil. **No** usa el chat ni sube archivos. |
| `anon` (sin sesión) | Cualquiera | Solo `username_available`. |
| `service_role` | Edge Functions | Todo (salta la seguridad por fila). |

«Administrador» significa siempre `role = 'admin'` **y** `verified` (función `is_admin()`).

### Seguridad por fila (RLS)

Las 8 tablas tienen RLS. Todas las políticas son para `authenticated`.

| Tabla | Leer | Crear | Cambiar | Borrar |
|---|---|---|---|---|
| `profiles` | el propio; admin, todos (solo columnas públicas) | nadie | nadie | nadie |
| `conversations` | dueño | dueño **y admin** | dueño | dueño |
| `messages` | dueño | dueño, admin y en conversación propia | dueño | dueño |
| `attachments` | dueño | dueño, admin y en mensaje propio | dueño | dueño |
| `music_tracks` | dueño o destinatario | dueño y admin | dueño y admin | dueño y admin |
| `chat_commands` | dueño | dueño y admin | dueño y admin | dueño |
| `vault_meta` | dueño | dueño | nadie | nadie |
| `vault_entries` | dueño | dueño | dueño | nadie (borrado suave) |

Quien crea, cambia o borra `profiles` es el trigger de alta, las funciones `security definer` (`claim_account`, `touch_presence`) y la Edge Function `admin-users`.

## 5. Tipos

| Tipo | Valores |
|---|---|
| `message_kind` | `text`, `image`, `file`, `audio`, `video`, `other` |
| `message_status` | `pending` (en espera en el dispositivo), `sent` |

## 6. Tablas

Convención: PK = clave primaria, FK = clave ajena. `owner_id` vale `auth.uid()` por defecto.

### 6.1 `profiles` — cuentas

| Columna | Tipo | Reglas | Qué es |
|---|---|---|---|
| `id` | uuid | PK, FK `auth.users` | El mismo id que en Auth. |
| `username` | text | obligatorio, 3–24; único sin distinguir mayúsculas | Con qué nombre entra. |
| `email` | text | | `<nombre>@kyra.local` en las cuentas creadas por el admin. |
| `role` | text | `admin` o `intern` (por defecto) | |
| `created_at` | timestamptz | `now()` | |
| `verified` | boolean | `false` | Canjeó su código. |
| `code_hash` | text | | `sha256(código + id)`. No legible por las apps. |
| `code_expires_at` | timestamptz | | Caduca a las 72 h. |
| `code_attempts` | integer | `0` | Intentos fallidos (ver §12). |
| `last_seen` | timestamptz | | Presencia («en línea» = menos de 90 s). |

Las apps solo pueden leer `id, username, email, role, created_at, verified, last_seen`. Índice: `profiles_username_key` sobre `lower(username)`.

La primera vez que se ejecuta `schema.sql` con la tabla vacía, **todos** los usuarios que ya existan en Auth quedan como administradores verificados. Crea tu usuario antes que ningún otro.

### 6.2 `conversations`

| Columna | Tipo | Reglas |
|---|---|---|
| `id` | uuid | PK, `gen_random_uuid()` |
| `owner_id` | uuid | FK `auth.users` |
| `name` | text | `'General'`, no vacío; único por dueño |
| `created_at` | timestamptz | `now()` |

### 6.3 `messages`

| Columna | Tipo | Reglas | Qué es |
|---|---|---|---|
| `id` | uuid | PK | Lo genera el dispositivo: reintentar no duplica. |
| `conversation_id` | uuid | FK `conversations`, cascada | |
| `owner_id` | uuid | FK `auth.users` | |
| `sender_device` | text | `'unknown'` | `pc`, `movil`… |
| `kind` | message_kind | `text` | Sale del primer archivo. Solo la conversación «Claude» admite mensajes de texto (`messages_no_text`). |
| `body` | text | | Vacío en lo nuevo; guarda los textos de antes. |
| `status` | message_status | `sent` | |
| `sent_at` | timestamptz | `now()` | Hora del dispositivo. |
| `created_at` | timestamptz | `now()` | Hora de llegada al servidor. |
| `edited_at`, `deleted_at` | timestamptz | | Borrado suave. |
| `received_at` | timestamptz | | Informativo: otro dispositivo confirmó que lo guardó. No borra nada. |
| `metadata` | jsonb | `{}` | Reservado. |

Índices: `(conversation_id, sent_at desc, id desc)`, `(conversation_id, created_at)` y `(received_at)` parcial.

### 6.4 `attachments`

`id` (PK), `message_id` (FK `messages`, cascada), `owner_id`, `storage_path`, `file_name`, `mime_type`, `size_bytes` (≥ 0), `width`, `height`, `duration_ms`, `thumb_path`, `created_at`. Índice por `message_id`. El archivo vive en Storage; aquí solo sus datos.

### 6.5 `music_tracks`

| Columna | Tipo | Qué es |
|---|---|---|
| `id` | uuid, PK | La PC lo calcula del vídeo y el destinatario. |
| `owner_id` | uuid | Quien la envía. |
| `recipient_id` | uuid, obligatorio | Quien la recibe (puede ser el mismo). |
| `title`, `file_name`, `storage_path` | text, obligatorios | |
| `mime_type` | text, `audio/mpeg` | |
| `size_bytes` | bigint ≥ 0 | |
| `playlist`, `cover_url` | text | Lista de YouTube y carátula. |
| `created_at` | timestamptz | |
| `received_at` | timestamptz | Botón «Recibido»; permite borrar el MP3. |

Una fila por canción y destinatario; el MP3 se sube una sola vez. Índices por `(owner_id, created_at)` y `(recipient_id, created_at)`.

### 6.6 `chat_commands`

`id`, `owner_id`, `name` (1–60), `command` (`^[a-z0-9_-]{1,24}$`, único por dueño), `url` (`http`/`https`, ≤ 2048), `created_at`, `updated_at`.

**Hoy ninguna app la usa**: solo la administraba la web retirada. Se conserva por decisión del proyecto.

### 6.7 `vault_meta` — la llave de la bóveda

`owner_id` (PK), `salt` (base64), `kdf_iter` (≥ 100 000; las apps usan 600 000), `verifier` (texto cifrado que valida la contraseña maestra), `version`, `created_at`. No se puede cambiar ni borrar desde las apps.

### 6.8 `vault_entries` — las contraseñas, cifradas

| Columna | Qué es |
|---|---|
| `id` | uuid del dispositivo; va como dato asociado del cifrado. |
| `owner_id` | |
| `payload` | `v1.` + base64(IV + texto cifrado AES-GCM). Dentro va todo: servicio, usuario, contraseña, web y notas. |
| `version`, `created_at` | |
| `updated_at` | Decide quién gana si hay dos cambios. |
| `deleted_at` | Borrado suave. |
| `synced_at` | La hora del servidor de la última escritura aceptada. |

Cifrado en el teléfono con PBKDF2-SHA-256 y AES-GCM. **Sin la contraseña maestra no hay recuperación.**

### 6.9 `hera_messages` — el chat familiar (`hera.sql`)

`id` (PK), `member_id` (el familiar dueño del hilo), `sender_id` (quien escribe), `body` (≤ 4000), `file_path`, `file_name`, `mime_type`, `size_bytes`, `created_at`, `read_at`. Índice por `(member_id, created_at)`. Cada quien lee y escribe en su hilo y el administrador en todos; solo borra quien envió; nadie modifica (leído se marca con `hera_mark_read(p_member)`). `hera_threads()` da la lista de conversaciones. Los archivos van al bucket privado `hera-files` (25 MB), en una carpeta por hilo.

### 6.10 `account_passwords` — contraseñas a la vista del administrador (`hera.sql`)

`user_id` (PK), `password` (**legible**), `updated_at`. Sin permisos para nadie: solo se llega con `admin_set_password(p_user, p_password)` (cambia la contraseña en Auth y guarda la copia; no vale para la propia) y `admin_credentials()` (correo y contraseña de cada cuenta; vacío si no eres administrador). Se borra con la cuenta.

### 6.11 `locations` y `location_tokens` — ubicación en tiempo real (`hera.sql`)

`locations`: una fila por persona con la **última** posición (`sharing`, `lat`, `lng`, `accuracy`, `battery`, `recorded_at`, `updated_at`), sin historial; la leen su dueño y el administrador, y está en Realtime. `location_tokens`: la huella de la clave con la que escribe el teléfono, sin permisos para nadie. `location_start()` (con sesión) da la clave; `location_report(...)` y `location_off(p_token)` las usa el servicio de Android **sin sesión**; `location_stop()` borra la posición y anula la clave.

## 7. Funciones SQL

Se llaman con `POST /rest/v1/rpc/<nombre>`. *Invoker*: se ejecuta con los permisos de quien llama (manda la RLS). *Definer*: con los del dueño, y comprueba dentro quién llama.

«Con sesión» = `authenticated`; sin sesión se responde `not_authenticated` o un error de permiso.

### 7.1 Chat (invoker)

| Función | Parámetros | Devuelve | Notas y errores | La usan |
|---|---|---|---|---|
| `ensure_default_conversation` | `p_name` (`'General'`) | `uuid` | La conversación de ese nombre; la crea si falta (solo admin). Sin nombre, *General* (y en cuentas antiguas, la más antigua). | PC, móvil, aviso de Claude |
| `is_claude_conversation` | `p_conversation_id` | `boolean` | Si es la conversación «Claude». | interna |
| `send_message` | `p_id`, `p_conversation_id`, `p_body` (solo en «Claude», hasta 4000), `p_sent_at`, `p_device`, `p_attachments` (jsonb) | mensaje con adjuntos | Atómica e idempotente. `kind` sale del primer adjunto (`text` sin adjuntos). Errores: `attachments_required`, `body_required`, `attachments_must_be_an_array`, `message_id_taken`. | PC, móvil, aviso de Claude |
| `list_messages` | `p_conversation_id`, `p_before`, `p_after`, `p_limit` (1–200, 50) | arreglo, del más antiguo al más nuevo | Omite borrados. `p_before` usa `sent_at`; `p_after`, `created_at`. | PC, móvil |
| `delete_message` | `p_id` | el mensaje | Borrado suave. | PC, móvil |
| `confirm_messages_received` | `p_ids uuid[]`, `p_device` | cuántos se marcaron | Solo mensajes propios enviados por **otro** dispositivo. | PC |
| `message_json` | `p_message_id` | jsonb | Auxiliar de las anteriores. | interna |

### 7.2 Música

| Función | Seguridad | Parámetros | Devuelve | Notas y errores | La usan |
|---|---|---|---|---|---|
| `add_music_track` | invoker, solo admin | `p_id`, `p_title`, `p_file_name`, `p_storage_path`, `p_mime_type`, `p_size_bytes`, `p_playlist`, `p_recipient_id`, `p_cover_url` | la fila | Repetir `p_id` actualiza. Errores: `not_admin`, `unknown_recipient`, `file_missing` (el MP3 ya no está en Storage), `track_id_taken`. | PC |
| `list_music_tracks` | invoker | `p_limit` (1–500, 100) | las que **recibe** quien llama | De la más nueva a la más antigua. | móvil |
| `confirm_track_received` | definer, solo destinatario | `p_id` | la fila | Única vía del destinatario; solo toca `received_at`. Error: `unknown_track`. | móvil |

### 7.3 Cuentas

| Función | Seguridad | Quién | Parámetros → resultado | La usan |
|---|---|---|---|---|
| `is_admin` | definer | con sesión | → `true` si es admin verificado | políticas, `add_music_track`, `admin-users` |
| `handle_new_user` | definer (trigger) | nadie la llama | Crea el perfil `intern`; si el nombre no vale o está repetido, pone uno provisional. | trigger |
| `my_profile` | definer | con sesión | → `{id, username, email, role, created_at, verified}` o `null` | móvil |
| `username_available` | definer | **también sin sesión** | `p_username` → `true`/`false` | solo la prueba en vivo |
| `list_recipients` | definer | solo admin | → `[{id, username, role, me}]`, primero el propio | PC, móvil |
| `claim_account` | definer | con sesión | `p_code` → `true`. Errores: `no_profile`, `code_expired`, `code_locked`, `code_invalid` | en el móvil hay método, pero ninguna pantalla lo llama |
| `touch_presence` | definer | con sesión | → nada. «Sigo aquí» (~30 s) | móvil |
| `list_presence` | definer | solo admin | → `[{id, username, role, verified, last_seen, online, code_pending, me}]` | móvil |

### 7.4 Sistema

| Función | Seguridad | Qué hace |
|---|---|---|
| `sync_guard` | trigger | En una actualización con `updated_at` igual o anterior al guardado, la ignora en silencio. En las aceptadas pone `synced_at` con la hora del servidor. |
| `server_stats` | definer, con sesión | → `{db_bytes, storage_bytes, storage_objects, buckets[], tables[] (12 mayores), at}`. Solo tamaños y conteos. La usa el móvil para avisar al 80 % del plan gratuito (500 MB de base de datos, 1 GB de archivos). |

## 8. Triggers

| Trigger | Tabla | Momento | Función |
|---|---|---|---|
| `on_auth_user_created` | `auth.users` | después de insertar | `handle_new_user` |
| `vault_entries_sync_guard` | `vault_entries` | antes de insertar o actualizar | `sync_guard` |

## 9. Storage: bucket `chat-files`

Privado, 50 MB por archivo. La primera carpeta de la ruta es el id del dueño.

| Ruta | Contenido |
|---|---|
| `<dueño>/<conversación>/<mensaje>/<archivo>` | Adjuntos del chat. |
| `<dueño>/music/<id del vídeo>/<archivo>` | MP3 enviados desde la PC. |
| `<dueño>/cloud/<ms>-<nombre>` | Lo que subes desde la Nube del móvil. No tiene filas en la base. |

| Política | Permite |
|---|---|
| `chat-files: owner select` / `delete` | El dueño de la carpeta. |
| `chat-files: owner insert` / `update` | El dueño **si es admin**. |
| `chat-files: recipient select` | Bajar un MP3 a quien figure como destinatario en `music_tracks`. |

## 10. Realtime

`messages`, `attachments` y `music_tracks` están en la publicación `supabase_realtime` con `replica identity full` (los cambios y borrados traen la fila completa). La RLS decide quién recibe cada cambio.

## 11. Edge Functions y tarea programada

### 11.1 `admin-users`

`POST /functions/v1/admin-users` con la sesión de un administrador (se despliega **con** verificación de JWT y comprueba `is_admin()`). Usa la clave de servicio.

| `action` | Cuerpo | Respuesta |
|---|---|---|
| `create` | `username`, `password`, `role`, `email?` | `{id, username, email, role, code}`; el código se enseña **una vez** |
| `set_role` | `user_id`, `role` | `{ok: true}` |
| `regenerate_code` | `user_id` | `{code}`; la cuenta vuelve a quedar sin verificar |
| `remove` | `user_id` | `{ok: true}` |

Reglas (`rules.ts`, probadas con `node --test Server/supabase/functions/admin-users/rules.test.ts`): nombre de 3–24 caracteres en minúsculas, contraseña de 6–72, código de 6 dígitos sin sesgo, hash `sha256(código + id)`, caducidad de 72 h. Errores: `unauthorized`, `not_admin`, `bad_request`, `unknown_action`, `invalid_username`, `invalid_password`, `invalid_role`, `invalid_email`, `email_taken`, `username_taken`, `create_failed`, `cannot_change_self`, `user_not_found`, `server_error`.

### 11.2 Borrado

No hay limpieza automática (se retiró `cleanup-expired` el 29/11/2026). Las apps borran a mano: primero los objetos de Storage y después la fila de `messages`, con los permisos de su dueño. Las canciones y `cloud/` solo se borran desde el panel o la Nube del móvil.

## 12. Problemas conocidos (no corregidos)

| Problema | Efecto | Arreglo posible |
|---|---|---|
| `claim_account` aumenta `code_attempts` y después lanza el error, lo que deshace el aumento. Comprobado en un Postgres de prueba. | El bloqueo tras 5 fallos nunca actúa. Para probar códigos hace falta antes la contraseña de la cuenta. | Devolver `false` en vez de lanzar, o registrar el intento aparte. |
| `username_available` responde sin sesión. | Permite averiguar qué nombres existen. El registro público está apagado, así que ya no hace falta. | Quitar el permiso a `anon`. |
| `server_stats` la puede llamar cualquier cuenta. | Un visitante ve tamaños y nombres de tablas. | Exigir `is_admin()`. |
| Las tablas del chat, música y comandos dependen de los permisos por defecto de Supabase (no hay `grant` explícito). | En un proyecto nuevo con otra configuración podrían no verse desde la API. | Añadir los `grant`. |
| Nada se borra solo y las canciones no tienen botón de borrado en las apps. | El 1 GB gratuito se va llenando. | Borrarlas en el panel (`chat-files/<tu id>/music/`) o añadir el botón. |

## 13. Qué se eliminó

Chat familiar (`family_*`, bucket `family-files`, llamadas), chat privado 1 a 1 (`dm_*`), tareas (`tasks`, `tags`, `task_tags`), hábitos, eventos, recordatorios, finanzas y mejoras (`feature_requests`), junto con 24 funciones. La lista exacta está en `vaciado.sql` y el esquema anterior en la etiqueta de git `respaldo-2026-11-28`.

## 14. Cómo se comprobó

En un Postgres embebido (PGlite) con `auth`, `storage` y roles simulados: esquema anterior con datos → `vaciado.sql` → `schema.sql` nuevo. Los datos conservados quedan idénticos, la base migrada coincide con una instalación nueva (columnas, funciones, políticas, índices, restricciones y publicación), y se probaron las funciones como administrador y como visitante. **No cubre** `pg_cron`, Realtime, la API de Storage ni las Edge Functions en ejecución.
