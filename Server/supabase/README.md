# Supabase · el backend de Kyora

Esta carpeta es todo el «backend» del chat, la música, las cuentas y las contraseñas. Kyora (la PC) y KyraAdmin (el móvil) hablan con el mismo proyecto de Supabase y entran con **la misma cuenta tuya** (el **administrador**). Nadie más ve el chat: cada fila lleva tu `owner_id` y la seguridad por fila (RLS) lo obliga.

El modelo completo (tablas, funciones, permisos y Storage) está en **[`MODELO.md`](MODELO.md)**.

| Archivo | Para qué |
|---|---|
| `schema.sql` | Crea **todo**: tipos, tablas, seguridad, bucket de archivos, Realtime y funciones. Se puede ejecutar varias veces; no borra nada. |
| `vaciado.sql` | **Borra** lo que Kyora dejó de usar. Una sola vez, en una base ya existente (ver abajo). |
| `MODELO.md` | El modelo de datos, las funciones y los pasos para aplicar los cambios. |
| `cleanup.sql` + `functions/cleanup-expired/` | La limpieza automática. |
| `functions/admin-users/` | Alta y gestión de cuentas. |
| `endpoints.md` | Los endpoints que usan las apps, con ejemplos. |
| `.env` | Tus credenciales. Lo rellenas tú. No se sube a git. |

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
   supabase secrets set CLEANUP_SECRET=un-texto-largo-y-secreto
   supabase functions deploy cleanup-expired --no-verify-jwt
   ```
   (`SUPABASE_URL` y `SUPABASE_SERVICE_ROLE_KEY` los pone Supabase solo: la clave `service_role` **no** va en ningún archivo tuyo.)
6. Abre `cleanup.sql`, cambia `TU_PROYECTO` y `TU_SECRETO`, pégalo en el SQL Editor y ejecútalo: programa la limpieza cada hora.
7. **Settings → API**: copia la *Project URL* y la clave **anon public** y rellena `Server/supabase/.env`:
   ```
   SUPABASE_URL=https://xxxxxxxx.supabase.co
   SUPABASE_ANON_KEY=eyJ...
   CHAT_EMAIL=tu@correo.com
   CHAT_PASSWORD=tu-contraseña
   CHAT_DEVICE=pc
   ```
   (Si prefieres no dejar la contraseña dentro del repositorio, pon el mismo contenido en `%APPDATA%\Kyora\chat.env`: Kyora lo lee primero.)
8. Reinicia Kyora y abre el chat con `Ctrl+Shift+C`.

Sin credenciales, el chat solo dice qué falta y Kyora funciona igual.

## Cómo funciona

### «En espera» y «enviado»

El mensaje nace **en espera** en el dispositivo (se guarda en local al instante, aunque no haya internet). Cuando `send_message` responde, pasa a **enviado**. Sin conexión, queda en espera y se reintenta solo; como el `id` lo crea el dispositivo, un reintento no duplica el mensaje.

### Limpieza automática

- **Mensajes** mandados desde el móvil: cuando la PC los guarda avisa con `confirm_messages_received`. **24 horas después** se borran el mensaje y sus archivos. La PC conserva su copia en `chat.sqlite`.
- **Canciones**: el destinatario pulsa **«Recibido»** y, cuando **todos** los destinatarios lo hicieron, se borran el MP3 y las filas.
- Nada se borra mientras `received_at` esté vacío. Los mensajes enviados desde la PC no se confirman y no se borran.
- Para probarla sin esperar: `curl -X POST https://TU_PROYECTO.supabase.co/functions/v1/cleanup-expired -H "x-cleanup-secret: TU_SECRETO"` responde `{"ok":true,"messages":N,"tracks":M}`.

### Cuentas

Solo las crea el administrador (KyraAdmin → Configuración → **Usuarios**) con la función `admin-users`: nombre de 3 a 24 caracteres, contraseña de al menos 6 y rol. El correo es `<nombre>@kyra.local` y nunca se usa para escribir a nadie. Al crearla se devuelve un **código de 6 dígitos** que se enseña una vez (caduca a las 72 horas).

El desarrollo del sistema de cuentas está **detenido**. Hoy ninguna app tiene pantalla para canjear el código, así que una cuenta nueva queda sin verificar; ver «Problemas conocidos» en `MODELO.md`.

### Añadir estados o tipos después

```sql
alter type public.message_status add value if not exists 'delivered';
alter type public.message_kind   add value if not exists 'location';
```
