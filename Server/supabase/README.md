# Supabase · el backend de Kyora

Esta carpeta es todo el «backend» del Server (tus archivos entre dispositivos), la música, las cuentas y las contraseñas. Kyora (la PC) y Kyora Mobile (el móvil) hablan con el mismo proyecto de Supabase y entran con **la misma cuenta tuya** (el **administrador**). Nadie más ve el Server: cada fila lleva tu `owner_id` y la seguridad por fila (RLS) lo obliga.

El modelo completo (tablas, funciones, permisos y Storage) está en **[`MODELO.md`](MODELO.md)**.

| Archivo | Para qué |
|---|---|
| `schema.sql` | Crea **todo**: tipos, tablas, seguridad, bucket de archivos, Realtime y funciones. Se puede ejecutar varias veces; no borra nada. |
| `vaciado.sql` | **Borra** lo que Kyora dejó de usar. Una sola vez, en una base ya existente (ver abajo). |
| `MODELO.md` | El modelo de datos, las funciones y los pasos para aplicar los cambios. |
| `server.sql` | En una base ya existente: Server solo de archivos y **sin borrado automático**. No borra datos. |
| `claude.sql` | En una base ya existente, después de `server.sql`: los **avisos de Claude Code** (texto solo en la conversación «Claude»). No borra datos. |
| `puente.sql` | En una base ya existente: el **puente PC ↔ móvil** con Claude Code (presencia por dispositivo, sesiones, prompts, permisos, el interruptor «Control móvil» y, para la sección Claude, los proyectos abiertos (un chat por proyecto), los chats nuevos con modelo y las órdenes del móvil a la PC). No borra datos. |
| `calendar.sql` | En una base ya existente: el **calendario** de Kyora Mobile (tabla `events`). No borra datos. |
| `functions/admin-users/` | Alta y gestión de cuentas. |
| `endpoints.md` | Los endpoints que usan las apps, con ejemplos. |
| `.env` | Tus credenciales. Lo rellenas tú. No se sube a git. |

## Cambios del Server (29/11/2026): haz esto en tu proyecto

1. **SQL Editor** → pega todo `server.sql` → **Run**. Quita la limpieza automática y deja el Server solo de archivos.
2. Opcional: `supabase functions delete cleanup-expired`.
3. Instala la Kyora Mobile nueva en el móvil. La anterior ya no puede escribir texto.

Desde entonces **nada se borra solo**: los archivos y las canciones se quedan en la nube hasta que los borres, y el plan gratuito da 1 GB para archivos. La PC enseña el espacio usado en el Server.

## Avisos de Claude Code (30/11/2026): haz esto en tu proyecto

1. **SQL Editor** → pega todo `claude.sql` → **Run** (después de `server.sql`). `ensure_default_conversation` pasa a buscar la conversación por nombre y solo la conversación «Claude» admite texto.
2. Instala la Kyora Mobile nueva en el móvil: tiene la sección **Claude**.
3. Prueba desde la PC: `Platform\Desktop\.venv\Scripts\python Platform\Desktop\tools\aviso_claude.py --prueba`.

Los avisos los manda la PC con la misma cuenta del `.env` (`sender_device` = `claude`). No hay tablas nuevas ni Firebase.

## Puente con Claude Code (06/12/2026): haz esto en tu proyecto

1. **SQL Editor** → pega todo `puente.sql` → **Run**. Crea `device_presence`, `claude_sessions`, `claude_requests` y `bridge_settings` (solo tu cuenta de administrador las ve) y las funciones `touch_device`, `device_status`, `claude_session_set`, `claude_request_create/answer/poll/expire`, `claude_prompt_claim` y `remote_control_get/set`; además `claude_catalog` y `claude_commands` con `claude_projects_get/set` (los proyectos abiertos), `claude_requests_clear`, `claude_catalog_set`, `claude_prompt_fresh/take` y `claude_command_create/pending/finish`. Se puede ejecutar varias veces.
2. Abre Kyora de escritorio (manda su «sigo aquí» cada 30 s) e instala la Kyora Mobile nueva.
3. Para el control de Claude Code: `Platform\Desktop\.venv\Scripts\python Platform\Desktop\tools\instalar_hooks_claude.py` (ver `Docs/COMANDOS.md`, «Control de Claude Code desde el móvil»).

## Calendario de Kyora Mobile (04/12/2026): haz esto en tu proyecto

1. **SQL Editor** → pega todo `calendar.sql` → **Run**. Crea la tabla `events` (tus eventos, con su calendario y su color), con su seguridad (solo los tuyos), borrado suave y Realtime. Se puede ejecutar varias veces.
2. Instala la Kyora Mobile nueva en el móvil: tiene la sección **Calendar**. Sin este paso, la sección avisa de que falta crear el calendario y guarda los eventos solo en el teléfono hasta que exista la tabla.

## Si ya tenías el proyecto puesto (cambios del 28/11/2026)

Se retiraron las tareas, hábitos, calendario, finanzas, mejoras, el chat familiar y el chat privado. Sigue el orden de [`MODELO.md`, «Aplicar los cambios»](MODELO.md#2-aplicar-los-cambios-a-tu-proyecto-en-este-orden): **respaldo → desplegar funciones → actualizar apps → vaciar Storage → `vaciado.sql` → `schema.sql`**.

## Puesta en marcha desde cero

1. Crea un proyecto en <https://supabase.com> (el plan gratuito sirve).
2. **Authentication → Users → Add user → Create new user**: pon tu email y una contraseña (marca *Auto Confirm User*). Es la cuenta que usarán la PC y el móvil.
3. **SQL Editor** → *New query* → pega todo `schema.sql` → **Run**. La primera vez, los usuarios que ya existan pasan a ser administradores: por eso tu cuenta se crea antes.
4. En *Authentication → Sign In / Providers* desactiva **Allow new users to sign up**. Si no, cualquiera con la clave pública podría crearse una cuenta.
5. **Despliega las funciones** desde la carpeta `Server` ([CLI de Supabase](https://supabase.com/docs/guides/cli)):
   ```
   supabase login
   supabase link --project-ref TU_PROYECTO
   supabase functions deploy admin-users
   ```
   (`SUPABASE_URL` y `SUPABASE_SERVICE_ROLE_KEY` los pone Supabase solo: la clave `service_role` **no** va en ningún archivo tuyo.)
6. **Settings → API**: copia la *Project URL* y la clave **anon public** y rellena `Server/supabase/.env`:
   ```
   SUPABASE_URL=https://xxxxxxxx.supabase.co
   SUPABASE_ANON_KEY=eyJ...
   CHAT_EMAIL=tu@correo.com
   CHAT_PASSWORD=tu-contraseña
   CHAT_DEVICE=pc
   ```
   (Si prefieres no dejar la contraseña dentro del repositorio, pon el mismo contenido en `%APPDATA%\Kyora\chat.env`: Kyora lo lee primero.)
7. Reinicia Kyora y abre el Server con `Ctrl+Shift+C`.

Sin credenciales, el Server solo dice qué falta y Kyora funciona igual.

## Cómo funciona

### «En espera» y «enviado»

Cada envío de archivos nace **en espera** en el dispositivo (se guarda en local al instante, aunque no haya internet). Cuando `send_message` responde, pasa a **enviado**. Sin conexión, queda en espera y se reintenta solo; como el `id` lo crea el dispositivo, un reintento no duplica nada.

### Nada se borra solo

- La **PC** guarda una copia de cada archivo (enviado o recibido) en `Documentos\Kyora Server`.
- En la nube se queda hasta que lo borras. En la PC: «Quitar de la nube» (conserva tu copia) o «Borrar» (las dos). En el móvil, borrar lo quita de la nube; la PC conserva la suya.
- Borrar quita primero los archivos de Storage y después la fila de `messages` (los adjuntos caen en cascada).
- Las **canciones** enviadas al móvil tampoco se borran solas y cuentan contra el 1 GB.

### Cuentas

Solo las crea el administrador (Kyora Mobile → Configuración → **Usuarios**) con la función `admin-users`: nombre de 3 a 24 caracteres, contraseña de al menos 6 y rol. El correo es `<nombre>@kyra.local` y nunca se usa para escribir a nadie. Al crearla se devuelve un **código de 6 dígitos** que se enseña una vez (caduca a las 72 horas).

El desarrollo del sistema de cuentas está **detenido**. Hoy ninguna app tiene pantalla para canjear el código, así que una cuenta nueva queda sin verificar; ver «Problemas conocidos» en `MODELO.md`.

### Añadir estados o tipos después

```sql
alter type public.message_status add value if not exists 'delivered';
alter type public.message_kind   add value if not exists 'location';
```
