# EcosystemRootDoc · Documento raíz del ecosistema Kyora

> Versión 0.5 · 20/12/2026 · Autor del proyecto: Gustavo.
> Este documento describe el ecosistema completo. El origen de cada dato está en la sección 8 (Fuentes y enlaces), que indica qué partes se leyeron directamente y cuáles se infirieron.

## Índice

1. [Qué es Kyora y por qué existe](#1-qué-es-kyora-y-por-qué-existe)
2. [Funciones esenciales](#2-funciones-esenciales)
3. [Particiones del ecosistema](#3-particiones-del-ecosistema)
4. [Stack tecnológico por partición](#4-stack-tecnológico-por-partición)
5. [Árbol de carpetas y arquitectura](#5-árbol-de-carpetas-y-arquitectura)
6. [Administración del servidor](#6-administración-del-servidor)
7. [Git: versiones, ramas y cómo subir cambios](#7-git-versiones-ramas-y-cómo-subir-cambios)
8. [Fuentes y enlaces](#8-fuentes-y-enlaces)

---

## 1. Qué es Kyora y por qué existe

**Kyora es un ecosistema personal de un solo administrador (Gustavo)**: un escritorio propio para Windows 11, una app Android de administración (Kyora Mobile), una segunda app Android para familia y amigos (HERA) y un backend común en Supabase que las une.

### Objetivo de su creación

- **Visión original:** un asistente tipo JARVIS que controla el ecosistema de trabajo de Gustavo, desarrollado por fases: (1) control e interfaz del ordenador, (2) chat PC↔móvil, (3) control por cámara, (4) voz, (5) IA que ejecuta peticiones complejas.
- **Alcance actual** (tras la reducción del 28/11/2026): intercambio de archivos, música, configuración, contraseñas, control de la PC y de televisiones desde el móvil, puente con Claude Code, calendario y notas en el móvil, y un diseño visual propio. La IA local, el avatar, el Segundo Cerebro y la voz están archivados en ramas de Git y se pueden recuperar.
- **Principio rector:** toda función es una **acción con nombre** (`modulo.accion`) registrada en un catálogo central. La interfaz, los atajos, el móvil y, a futuro, la voz o la IA invocan siempre la misma puerta, así no se reescribe lo ya construido.
- **Principios de producto:**
  - Privado por diseño: seguridad por fila en la base de datos y contraseñas cifradas en el dispositivo.
  - Lo local primero: cada mensaje o archivo se guarda en el dispositivo antes de enviarse, y reintentar no duplica.
  - Salida segura: Windows nunca se queda sin barra de tareas ni ventanas.
  - Un solo administrador: el desarrollo del sistema de cuentas general está detenido; las cuentas de visitante existen para HERA.

## 2. Funciones esenciales

Una función es **esencial** si sin ella Kyora no existe como ecosistema, o si es la base sobre la que se construyen las iniciativas.

### 2.1 Base estructural (sin esto no hay Kyora)

| Función | Qué aporta | Detalle técnico |
|---|---|---|
| Registro de acciones con nombre | Una sola puerta para cada función | Cada acción se registra con una marca de «destructiva». Al invocarla devuelve siempre `{ok: true, data}` o `{ok: false, error: {code, message}}`. Códigos: `unknown_action`, `section_off`, `bad_payload`, `internal`. Una «compuerta» consulta si la sección a la que pertenece la acción está apagada en Configuración |
| Cuenta de administrador | Identidad común en PC y móvil | Supabase Auth; el rol vive en `profiles`; «administrador» exige `role = 'admin'` y `verified = true` (función `is_admin()`) |
| Backend común | Datos, archivos y tiempo real compartidos | Un solo proyecto de Supabase: Postgres, Storage, Realtime y Edge Functions |
| Seguridad por fila (RLS) | La base impone quién ve qué | Activa en todas las tablas; las políticas son para el rol `authenticated`; la lógica sensible va en funciones `security definer` que comprueban quién llama |
| Cola local e idempotencia | Guardar primero, enviar después, sin duplicar | El dispositivo genera el UUID del mensaje; `send_message` es atómica y responde `message_id_taken` si el id ya existe; estados `pending` y `sent` |
| Presencia de dispositivos | Saber si PC y móvil están conectados | Latido cada 30 s; «en línea» si el último latido tiene menos de 90 s y no hubo despedida (`bye`) |
| Salida segura de la PC | Recuperar Windows ante cualquier fallo | Cierre limpio (`Ctrl+Alt+Q`), atajo de emergencia (`Ctrl+Alt+Shift+Q`) y script de rescate que devuelve barra y ventanas |
| Gancho de teclado aislado | Atajos sin retraso | Proceso aparte de la interfaz; antes, con la interfaz ocupada, las teclas llegaban hasta 2 s tarde |

### 2.2 Funciones núcleo de uso

| Función | Plataforma | Detalle técnico |
|---|---|---|
| Gestor de ventanas y escritorios | PC | Mosaico de máximo 3 ventanas por escritorio; API Win32 (`SetWinEventHook`, `SetWindowPos`, DWM); inspirado en las ideas de GlazeWM, sin usar su código |
| Buscador unificado | PC | Ventanas, páginas web, apps, carpetas y archivos; prefijos `<` (apps), `/` (carpetas), `@` (archivos) |
| Archivos entre dispositivos (Server) | PC y móvil | Bucket privado con carpeta por dueño; copia local en la PC; nada se borra solo |
| Música | PC y móvil | La PC baja listas de YouTube con yt-dlp y FFmpeg, las envía como MP3; una fila por canción y destinatario; el MP3 se sube una sola vez |
| Notas | PC y móvil | PC: un archivo Markdown por nota con barra de formato; móvil: almacén local con «cápsulas», páginas e historial de versiones, y subida opcional como Markdown |
| Bóveda de contraseñas | Móvil | PBKDF2-SHA-256 (600 000 iteraciones en las apps, mínimo 100 000 en la base) y AES-GCM; sin recuperación |
| Puente con Claude Code | PC + móvil + Supabase | Hooks de Claude Code (`Stop`, `PermissionRequest`, `SessionStart`, `UserPromptSubmit`, `SessionEnd`) + tablas de peticiones |
| Control por Wi-Fi | Móvil → PC y teles | WebSocket en el puerto 47821 con autenticación por reto HMAC; televisores LG (webOS) y Google TV |
| Sistema de diseño | Todas | Grafito `#08090B`, esquinas rectas, un acento tomado del fondo de pantalla, estilo holograma |

### 2.3 Funciones que sirven de base para iniciativas

Son las piezas que una iniciativa nueva reutiliza en lugar de reconstruir:

1. **Registro de acciones:** una iniciativa se conecta registrando acciones.
2. **Supabase con RLS y Realtime:** persistencia, permisos y sincronización resueltos.
3. **Cuentas con rol:** el rol `intern` (visitante) permite iniciativas con usuarios no administradores, como HERA.
4. **Presencia por dispositivo:** base para sumar cualquier dispositivo nuevo.
5. **Patrón «petición en la nube, ejecución en la PC»:** el puente con Claude Code demuestra el modelo (el móvil deja una fila, la PC la recoge y responde).
6. **Control local con reto criptográfico:** patrón de emparejamiento por red local reutilizable.
7. **Controladores de televisión:** drivers LG webOS y Android TV con descubrimiento y Wake-on-LAN, compartidos entre Kyora y HERA.
8. **Sistema de diseño y fuentes** globales.

## 3. Particiones del ecosistema

Una **partición** es una parte en la que el proyecto se divide para expandir funcionalidades a otros dispositivos, conceptos o enfoques. Hay dos tipos: por plataforma e iniciativas.

### 3.1 Particiones por plataforma

| Partición | Qué es | Carpeta | Rama | Estado |
|---|---|---|---|---|
| **Desktop** | Escritorio para Windows 11: ventanas, buscador, chat, música, notas, control | `platform/desktop/` | `desktop-development` | Activa; unas 535 pruebas, 533 pasan según la última medición del 28/11 |
| **Mobile** | Proyecto Flutter que compila **dos apps**: Kyora Mobile (administrador, horizontal, `lib/kyora/`) y HERA (familia y amigos, vertical, `lib/hera/`) | `platform/mobile/` | `mobile-development` | Activa; el 20/12 hay `kyoraMobile.apk` y `heraMobile.apk` generados en la carpeta |
| **Server** | Backend Supabase compartido | `server/supabase/` | `main` | Activa y transversal |

El Server no es una plataforma de usuario, pero es la partición que sostiene a las demás.

### 3.2 Iniciativas

| Iniciativa | Qué es | Estado |
|---|---|---|
| **HERA** | App Android para **familia y amigos**. Cada persona entra con una cuenta de visitante creada por el administrador y tiene **un único hilo de chat** con él (texto, fotos y archivos de hasta 25 MB). Organiza lo del propio teléfono: música MP3, imágenes, archivos, recordatorios con aviso y búsqueda. Controla **solo televisores** (LG y TCL/Google TV), nunca la PC. Funciona sin internet; avisa de mensajes con la app abierta o escuchando en segundo plano (no hay notificaciones push) | En desarrollo en la rama `hera`. Decisiones de Gustavo: máximo **5 cuentas** de visitante por ahora, **solo Android** (escalará más adelante) y la rama **terminará fusionada en `main`** |

**Detalle técnico de HERA**

- **Código:** `lib/hera/` con `theme/`, `data/`, `state/` y `ui/` (incluye `ui/tv/`); reutiliza todo lo compartido de `lib/kyora/` (chat, música, TV, bloqueo, notificaciones, información del sistema).
- **Arranque y compilación:** flavor Gradle `hera`; punto de entrada propio; `flutter build apk --release --flavor hera -t lib/hera/main.dart` con las claves de Supabase inyectadas por `--dart-define-from-file`. El arranque por defecto del proyecto sigue siendo Kyora (flavor `admin`). Fija orientación vertical y modo de pantalla completa.
- **Datos:** tabla `hera_messages` (texto hasta 4000 caracteres, archivo opcional, `read_at`), bucket privado `hera-files` (25 MB por archivo, carpeta por hilo), Realtime con `replica identity full`.
- **Permisos:** cada persona lee y escribe solo en su hilo; el administrador ve todos; solo se borra lo que uno mismo envió; la restricción `own_file` impide colgar en un mensaje el archivo de otro hilo; marcar como leído solo se hace con la función `hera_mark_read` (nadie tiene permiso de modificar mensajes).
- **Lista de hilos del administrador:** función `hera_threads()` (invoker), que devuelve cada visitante con su último mensaje y los no leídos.
- **Relación con Kyora Mobile:** la sección **Familia** de Kyora Mobile contesta los hilos.
- **Pantallas:** Acceso (usuario, contraseña y, en cuentas nuevas, código de 6 dígitos; después funciona sin conexión), Todo, Chats, Música MP3, Imágenes, Archivos, Buscar, TV y Configuración (modo sin conexión, sincronizar solo con Wi-Fi, carpeta de MP3, caché, avisos, PIN para abrir archivos, respaldo y cerrar sesión).
- **Estilo:** claro, crema y vino; fuentes Outfit y Hanken Grotesk.
- **Pruebas:** carpeta propia `test/hera/`, con un televisor Google TV simulado.

**Plantilla para futuras iniciativas:** carpeta propia dentro de la plataforma, flavor propio, SQL propio e idempotente, script de compilación propio y pruebas propias.

### 3.3 Qué no es una partición (archivado o retirado)

- IA local, avatar y Segundo Cerebro (rama `ideas/ia`) y voz (rama `ideas/voz`).
- KyraFamily, Merida y el chat familiar antiguo, retirados el 28/11/2026; HERA reemplaza la idea con hilos individuales.
- Tareas, hábitos, finanzas y mejoras en la PC; las cuentas generales quedan congeladas, sin eliminar su código ni sus tablas.

## 4. Stack tecnológico por partición

| Partición | Lenguaje y framework | Librerías y herramientas | Pruebas y calidad |
|---|---|---|---|
| **Desktop** | Python 3.12, PySide6 6.12 (Qt Essentials y Addons) | pywin32, psutil, websockets, yt-dlp con yt-dlp-ejs y FFmpeg, pypdfium2, winrt (Bluetooth), Open-Meteo (clima por IP) | `pytest`, `ruff`; unos 60 archivos de prueba |
| **Mobile · Kyora** | Flutter 3.47+, Dart 3.13, Kotlin propio | `supabase_flutter`, `just_audio` y `just_audio_background`, `audio_session`, `video_player`, `flutter_local_notifications`, `cryptography`, `file_picker`, `image_picker`, `url_launcher`, `http`, `shared_preferences` | `flutter test` (unos 70 archivos), `flutter analyze` |
| **Mobile · HERA** | Flutter, flavor `hera` | Reutiliza las librerías anteriores; controladores de TV (webOS y Android TV con protobuf propio), Wake-on-LAN, alarmas locales | `test/hera/` |
| **Android nativo** | Kotlin, Gradle | Servicio de escucha de avisos en segundo plano, acceso a música, apps, sistema y carpeta Vault | Sin compilar tras la reducción del 28/11; se compiló después |
| **Server** | PostgreSQL de Supabase, SQL y PL/pgSQL, Deno (TypeScript) | Auth, Storage, Realtime, Edge Functions; extensión `pg_net`; `pg_cron` ya no se usa | Pruebas en un Postgres embebido (PGlite) y `node --test` para las reglas de la función de cuentas |
| **Puente con Claude Code** | Python | Hooks de Claude Code, hilo de reanudación (`claude -p --resume`) dentro de Kyora de escritorio | Pruebas del puente y de la instalación de hooks |
| **Control por Wi-Fi** | Python (`websockets`) en la PC; Dart en el móvil | HMAC-SHA256, SendInput de Windows, UI Automation | Pruebas de protocolo y de contexto |
| **Scripts** | `.bat`, `.vbs`, PowerShell | Tarea programada de Windows para el arranque, sin permisos de administrador | — |
| **Diseño** | — | Space Grotesk 15 px e IBM Plex Mono 12 px en la PC; Orbitron y fuentes propias en el móvil; Outfit en HERA | Norma de diseño documentada |

**Entorno de desarrollo en la PC de Gustavo:** Flutter, JDK 17 y Android SDK (plataforma 36, build-tools 36.0.0, NDK 28.2.13676358) en `%LOCALAPPDATA%\kyora-tools`; entorno virtual de Python en `platform/desktop/.venv`. Los APK de *release* se firman con la llave de depuración de la PC, así que **conviene guardar una copia de esa llave**: un APK firmado con otra no se instala encima del existente.

## 5. Árbol de carpetas y arquitectura

### 5.1 Árbol de carpetas

```
kyora/
├── README.md                     Introducción del proyecto y rutas a los archivos principales
├── docs/                         Documentación
│   ├── ecosystemRootDoc.md, bridgePcMobile.md, comandos.md, diseno.md, changesNewDay.md
│   ├── data/                     dataModelDoc.md, endpoints.md y los esquemas .sql (schema, server, claude, puente, calendar, hera, vaciado)
│   ├── scripts/                  kyora/ (actualizar, arranque con Windows) · mobile/ (compilar el APK)
│   └── screenSketches/heraIniciative/   10 bocetos PNG (5 pantallas, en claro y oscuro)
├── globalAssets/                 Fuentes (Outfit, Space Grotesk) y logo
├── platform/
│   ├── desktop/                  Kyora para Windows
│   │   ├── kyora/
│   │   │   ├── app.py, config.py, __main__.py
│   │   │   ├── core/             Acciones, atajos, comandos, secciones
│   │   │   ├── wm/               Gestor de ventanas y escritorios
│   │   │   ├── system/           Todo lo de Windows (win32, audio, wifi, bluetooth…)
│   │   │   ├── ui/               Interfaz Qt (HUD, buscador, configuración, explorador)
│   │   │   ├── search/  directory/  notes/
│   │   │   ├── chat/             Cola, cliente Supabase, puente con Claude Code
│   │   │   ├── music/            Listas YouTube, descarga, sincronía con móvil
│   │   │   └── control/          WebSocket del control por Wi-Fi
│   │   ├── tests/  tools/        Pruebas y utilidades (hooks de Claude Code)
│   │   └── requirements*.txt
│   └── mobile/                   Kyora Mobile y HERA
│       ├── lib/
│       │   ├── main.dart         Arranque por defecto (Kyora)
│       │   ├── kyora/            data/ models/ state/ ui/ util/ voice/ (y lo compartido)
│       │   └── hera/             theme/ data/ state/ ui/ (incluye ui/tv/)
│       ├── android/              Kotlin, Gradle (flavors admin y hera)
│       ├── assets/ (fonts/hera)  test/ (y test/hera/)
│       └── pubspec.yaml, README.md
└── server/supabase/              README.md, functions/admin-users y .env (los .sql están en docs/data/)
```

Quedan fuera del árbol, por ser generados: cachés (`.pytest_cache`, `.ruff_cache`, `.dart_tool`), `build/`, el entorno `.venv` y los APK (fuera de Git).

### 5.2 Arquitectura

```
 ┌─────────────────────┐   HTTPS / WebSocket   ┌──────────────────────────┐   HTTPS / WebSocket   ┌─────────────────────┐
 │ Desktop (Windows)   │◄─────────────────────►│ Supabase                 │◄─────────────────────►│ Mobile (Android)    │
 │ Python + PySide6    │                       │ Postgres+RLS · Auth      │                       │ Kyora + HERA        │
 └─────────┬───────────┘                       │ Storage · Realtime       │                       │ Flutter + Kotlin    │
           │   WebSocket local (47821, misma Wi-Fi, HMAC)  └───────────────┘                       └──────────┬──────────┘
           └◄────────────────────────────────────────────────────────────────────────────────────────────────┘
           ▲
           │ hooks (Stop, PermissionRequest…)
     Claude Code (PC)
```

### 5.3 Decisiones de arquitectura vigentes

| Decisión | Motivo | Alternativa descartada |
|---|---|---|
| Un backend común (Supabase) | Postgres, Auth, archivos y tiempo real sin servidor propio; el plan gratuito basta | Servidor propio |
| Todo Python en la PC, con PySide6 (Qt) | Un solo lenguaje y proceso; transparencia real y pintura propia | Tauri/Rust, pywebview, interfaz web |
| Monolito modular con lo de Windows aislado | Mantenible por una persona y adaptable | Servicios separados |
| Gestor de ventanas propio con máximo 3 ventanas | Control total y menos ruido | Usar GlazeWM, 4 divisiones, pizarrón libre |
| Atajos con `Ctrl+Shift`; la tecla Windows queda bloqueada | No chocan con los atajos de las apps | `Win+…` |
| Gancho de teclado en proceso aparte | Latencia de hasta 2 s con la interfaz ocupada | Dentro de Qt |
| Notas como Markdown | Texto portable, sin base de datos | SQLite |
| `schema.sql` único e idempotente; lo destructivo en `vaciado.sql` | Repetir la instalación nunca borra | Migraciones versionadas |
| El dispositivo crea el id del mensaje | Reintentar no duplica | Id del servidor |
| Bóveda cifrada en el dispositivo, sin recuperación | El servidor nunca ve las contraseñas | Cifrado en servidor |
| Sin Firebase: avisos locales | Menos dependencias; se acepta no avisar con la app cerrada | FCM |
| Un solo flavor `admin` para Kyora y un flavor `hera` aparte | La app instalada se actualiza encima, sin cambiar el identificador `com.kyora.kyora_chat` | Quitar flavors |
| Control en vivo directo por Wi-Fi, sin Supabase | La escritura en tiempo real necesita baja latencia | Todo por la nube |

## 6. Administración del servidor

### 6.1 Cómo funciona y qué tecnología usa

Todo el backend es **un proyecto de Supabase** al que se conectan Desktop, Kyora Mobile y HERA. Se administra desde el panel de Supabase (SQL Editor, Storage, Edge Functions) y la CLI de Supabase.

**Modelo de datos**

| Grupo | Tablas | Notas |
|---|---|---|
| Cuentas | `profiles` | `username` único sin distinguir mayúsculas (3–24 caracteres), `role` (`admin` o `intern`), `verified`, `code_hash`, `code_expires_at`, `code_attempts`, `last_seen` |
| Chat de archivos | `conversations`, `messages`, `attachments` | `kind` (`text`, `image`, `file`, `audio`, `video`, `other`), `status` (`pending`, `sent`); borrado suave; solo la conversación «Claude» admite texto |
| Música | `music_tracks` | Una fila por canción y destinatario; `received_at` permite borrar el MP3 |
| Contraseñas | `vault_meta`, `vault_entries` | Llave derivada y entradas cifradas; el borrado es suave y gana el `updated_at` más reciente |
| Comandos | `chat_commands` | Sin uso hoy; se conserva |
| Puente con Claude Code | `device_presence`, `claude_sessions`, `claude_requests`, `bridge_settings`, `claude_catalog`, `claude_commands` | Escritura solo mediante funciones |
| Calendario | `events` | Borrado suave y Realtime |
| HERA | `hera_messages` | Un hilo por visitante |

**Lógica.** Unas 20 funciones SQL base más las del puente, llamadas por RPC (`POST /rest/v1/rpc/<nombre>`). Las de tipo *invoker* respetan la RLS de quien llama; las *definer* comprueban dentro quién llama. Destacan `send_message` (atómica, con errores `attachments_required`, `body_required`, `message_id_taken`), `list_messages` (paginación por `sent_at` y `created_at`, de 1 a 200), `add_music_track` (`not_admin`, `unknown_recipient`, `file_missing`), `touch_presence`, `list_presence`, `server_stats` y las funciones del puente (`claude_request_create/answer/poll/expire`, `claude_prompt_claim`, `claude_prompt_orphans`, `remote_control_get/set`).

**Archivos (Storage).**

| Bucket | Límite por archivo | Rutas |
|---|---|---|
| `chat-files` (privado) | 50 MB | `<dueño>/<conversación>/<mensaje>/<archivo>`, `<dueño>/music/<id de vídeo>/<archivo>`, `<dueño>/cloud/<ms>-<nombre>` |
| `hera-files` (privado) | 25 MB | `<visitante>/<mensaje>/<nombre>` |

**Tiempo real.** Publicación `supabase_realtime` con `messages`, `attachments`, `music_tracks` y `hera_messages`, todas con `replica identity full`; la RLS decide quién recibe cada cambio.

**Edge Function `admin-users`.** Se llama con `POST /functions/v1/admin-users`, exige JWT de administrador y usa la clave de servicio. Acciones: `create`, `set_role`, `regenerate_code`, `remove`. Reglas: nombre de 3–24 caracteres en minúsculas, contraseña de 6–72, código de 6 dígitos sin sesgo, hash `sha256(código + id)` y caducidad de 72 h. Errores: `unauthorized`, `not_admin`, `bad_request`, `unknown_action`, `invalid_username`, `invalid_password`, `invalid_role`, `username_taken`, `create_failed`, `cannot_change_self`, `user_not_found`, `server_error`. El correo de las cuentas es `<nombre>@kyra.local` y nunca se usa para escribir a nadie.

**Sin tareas programadas.** La limpieza automática se retiró el 29/11/2026: nada se borra solo.

### 6.2 Accesos

| Quién | Cómo entra | Qué puede |
|---|---|---|
| Administrador (Gustavo) | Correo y contraseña de Supabase Auth, en la PC (archivo `.env` o `%APPDATA%\kyora\chat.env`) y en Kyora Mobile | Todo |
| Visitante (`intern`) | Cuenta creada desde Kyora Mobile › Config › Usuarios; entra por HERA | Su propio hilo en HERA, ver y confirmar música recibida, su bóveda |
| Sin sesión (`anon`) | Clave pública | Solo `username_available` |
| `service_role` | Solo dentro de las Edge Functions | Salta la RLS; su clave no está en ningún archivo del proyecto |

- El registro público está **desactivado**: si estuviera activo, cualquiera con la clave pública podría crear una cuenta.
- Credenciales fuera de Git: el `.env` del servidor y el archivo de claves de la app móvil están en `.gitignore`.
- La primera ejecución de `schema.sql` con la tabla de perfiles vacía convierte en administradores verificados a todos los usuarios que ya existan: **la cuenta de Gustavo debe crearse antes que cualquier otra**.
- Primer inicio de un visitante: recibe un **código de 6 dígitos** (se muestra una vez, caduca en 72 h) y lo canjea en HERA.

### 6.3 Permisos

| Tabla | Leer | Crear | Cambiar | Borrar |
|---|---|---|---|---|
| `profiles` | el propio; admin, todos (solo columnas públicas) | nadie | nadie | nadie |
| `conversations` | dueño | dueño y admin | dueño | dueño |
| `messages` | dueño | dueño, admin y en conversación propia | dueño | dueño |
| `attachments` | dueño | dueño, admin y en mensaje propio | dueño | dueño |
| `music_tracks` | dueño o destinatario | dueño y admin | dueño y admin | dueño y admin |
| `vault_meta` | dueño | dueño | nadie | nadie |
| `vault_entries` | dueño | dueño | dueño | nadie (borrado suave) |
| `hera_messages` | el hilo propio; admin, todos | en el hilo propio (admin, en cualquiera) | nadie (solo `hera_mark_read`) | lo que uno envió |

- Quien crea, cambia o borra `profiles` es el trigger de alta, las funciones `security definer` y `admin-users`.
- Storage: el dueño lee y borra su carpeta; solo un administrador escribe; el destinatario puede bajar su MP3; en `hera-files` cada persona accede a su carpeta y el administrador a todas.
- Triggers: `on_auth_user_created` (crea el perfil `intern`), `vault_entries_sync_guard` (ignora actualizaciones con `updated_at` igual o anterior y fija `synced_at`) y `messages_no_text`.

### 6.4 Límites y capacidad

El plan de Supabase es **gratuito**.

| Recurso | Límite | Observación |
|---|---|---|
| Base de datos | 500 MB | El móvil avisa al 80 % mediante `server_stats` |
| Archivos | 1 GB en total | Compartido por chat, música, nube y HERA |
| Archivo individual | 50 MB (`chat-files`) y 25 MB (`hera-files`) | Fijado en el bucket |
| Cuentas de visitante | Máximo 5 (decisión de Gustavo) | Con el 1 GB repartido, unos 200 MB por persona |
| Borrado | Manual | Las canciones no tienen botón de borrado en las apps |
| Presencia | Latido cada 30 s; en línea si <90 s | |
| Control por Wi-Fi | Un solo móvil a la vez | Uno nuevo desplaza al anterior |

### 6.5 Detalle técnico del control por Wi-Fi y del puente

**Control por Wi-Fi (PC ↔ móvil, sin Supabase)**

- Servidor WebSocket en `0.0.0.0:47821` (puerto configurable). Mensajes de hasta 64 KB, sin compresión, *ping* cada 10 s y espera de 10 s.
- Autenticación: la PC envía `hello` con un reto de 16 bytes aleatorios; el móvil responde `auth` con HMAC-SHA256 de la clave compartida; plazo de 5 s; comparación en tiempo constante. La clave son 32 caracteres hexadecimales guardados en un archivo local y no viaja por la red.
- Descubrimiento: el latido de Supabase incluye `lan = {host, port, key, v}`, legible solo por el administrador.
- Estado enviado al móvil cada 0,7 s solo si cambió (ventanas, volumen y contexto de la ventana de delante).
- Limitación: el tráfico dentro de la red local va **sin cifrar**; la clave sí está protegida.

**Puente con Claude Code**

- El móvil crea una petición `prompt` (caduca a los 30 min); el hook `Stop` marca la sesión `waiting` y consulta cada 2 s si hay prompt; espera hasta 600 s; entrega con `{"decision": "block", "reason": <prompt>}` y Claude continúa en la misma sesión.
- Permisos: el hook `PermissionRequest` crea una petición `permission` o `question` y espera hasta 120 s; el móvil contesta Aceptar, Denegar o «En la PC».
- Estados de sesión: `working`, `waiting`, `asking`, `idle`, `ended`. El móvil no cree estados viejos: `waiting` 12 min, `asking` 5 min, `working` 1 h pasan a `idle`.
- Reanudación: si la sesión estaba inactiva, Kyora de escritorio (hilo cada 3 s) recoge el prompt huérfano y ejecuta `claude -p --resume <sesión>` sin ventana.
- Garantía: cualquier fallo en un hook termina sin decisión y con código 0, de modo que nunca rompe Claude Code. El interruptor «Control móvil» apagado suelta los hooks que esperan en unos 2 s.
- Avisos: el hook `Stop` de avisos envía el último texto de Claude (hasta 3500 caracteres) a la conversación «Claude»; sin red, queda en una cola local y sale en el siguiente aviso.

### 6.6 Operaciones habituales

- **Instalar desde cero:** crear el proyecto y el usuario administrador (con confirmación automática), ejecutar `schema.sql`, desactivar el registro público, desplegar `admin-users` con la CLI, rellenar el `.env` y reiniciar Kyora.
- **Instalar módulos opcionales** en una base existente (cada uno repetible sin perder datos): `server.sql`, `claude.sql`, `puente.sql`, `calendar.sql` y `hera.sql`.
- **Cambios destructivos:** respaldo (consulta que exporta cada tabla en JSON) → desplegar funciones → actualizar apps → vaciar Storage a mano → `vaciado.sql` (cambiando `'NO'` por `'BORRAR'`, dentro de una transacción) → `schema.sql`. Nunca volver a ejecutar una versión anterior de `schema.sql`.

### 6.7 Problemas conocidos del servidor

1. `claim_account` no bloquea tras 5 intentos fallidos, porque el error deshace el contador.
2. `username_available` responde sin sesión y `server_stats` la puede llamar cualquier cuenta.
3. Las tablas dependen de los permisos por defecto de Supabase, sin `grant` explícito en las tablas más antiguas (`hera_messages` sí los declara).
4. Sin borrado automático y sin botón para borrar canciones, el 1 GB se irá llenando.
5. Con HERA, el canje del código de 6 dígitos tiene pantalla de acceso; conviene confirmarlo en pruebas con una cuenta nueva.

## 7. Git: versiones, ramas y cómo subir cambios

### 7.1 Repositorio

- Remoto: `github.com/GusMoon/kyora` (`origin`).
- Rama activa en la PC de Gustavo: `hera`, creada a partir de `main` y **solo local** (aún sin publicar).
- En Windows Git trabaja con `ignorecase = true` y sin permisos de archivo (`filemode = false`).

### 7.2 Ramas y etiquetas

| Nombre | Tipo | Para qué sirve |
|---|---|---|
| `main` | Rama (local y remota) | Línea estable; destino final de todo, incluida HERA |
| `desktop-development` | Rama (local y remota) | Desarrollo de la partición Desktop |
| `mobile-development` | Rama (local y remota) | Desarrollo de la partición Mobile |
| `kyora-testing-phase` | Rama (local y remota) | Fase de pruebas del ecosistema antes de pasar a `main` |
| `hera` | Rama (solo local) | Iniciativa HERA; se fusionará en `main` |
| `ideas/ia` | Rama remota | Estado anterior a la reducción, para recuperar IA local, avatar y Segundo Cerebro |
| `ideas/voz` | Rama remota | Idem, para recuperar la voz de Mobile y sus herramientas de entrenamiento |
| `v1.0.0` | Etiqueta | Primera versión estable |
| `respaldo-2026-11-28` | Etiqueta | Todo el proyecto antes de la reducción |
| `limpieza/new-day` | Rama (ya fusionada) | Proyecto reducido del 28/11/2026 |

### 7.3 Flujo de trabajo

```
 cambio ──► desktop-development ─┐
                                  ├──► kyora-testing-phase ──► main ──► etiqueta vX.Y.Z
 cambio ──► mobile-development ──┘
 HERA   ──► hera ──────────────────► kyora-testing-phase ──► main
```

1. Cada partición trabaja en su rama `*-development`; la iniciativa, en la suya.
2. Lo que cambia varias particiones o el servidor (SQL) pasa por `kyora-testing-phase` para probarse junto.
3. `main` solo recibe lo probado, mediante **Pull Request** y fusión tipo **merge** (conserva el historial de cada rama); cada hito estable lleva etiqueta `vMAJOR.MINOR.PATCH`.
4. Antes de un cambio destructivo se crea una etiqueta `respaldo-AAAA-MM-DD` y, si hace falta, una rama `ideas/…` para recuperarlo.

### 7.4 Requisitos para escalar y subir cambios

**Antes de subir**

- Desktop: `pytest` y `ruff` desde la carpeta de Desktop; el script de actualización ya corre las pruebas antes de abrir Kyora.
- Mobile: `flutter analyze` y `flutter test` completo (incluye `test/hera/`).
- Cambios en lo compartido (`lib/kyora/`): compilar **las dos apps** (`compilarAdmin.bat` y `compilarHera.bat`), porque HERA depende de ese código.
- Servidor: el SQL nuevo debe ser **idempotente y no destructivo**; todo lo destructivo va aparte y con confirmación. Ejecutar `hera.sql` en Supabase antes de entregar una versión de HERA que lo necesite.
- Secretos: no subir `.env`, las claves de la app móvil, APK, `.venv` ni cachés (ya están en `.gitignore`); el directorio temporal de Supabase no debe versionarse.
- Documentación: si cambia el comportamiento, actualizar el documento correspondiente.

**Para integrar**

- Pull Request hacia la rama de destino con fusión *merge*.
- Proteger `main` (decisión de Gustavo): PR obligatorio y pruebas en verde.
- Publicar la rama `hera` en `origin` para que tenga copia fuera de la PC.

**Para escalar a más iniciativas o personas**

1. Una rama por iniciativa y carpeta propia en mayúsculas dentro de la plataforma (`lib/KYORA`, `lib/HERA`), convención elegida por Gustavo para ubicarlas fácil. En Windows, Git no detecta cambios solo de mayúsculas; mantenerla estable evita conflictos y funcionaría igual en Linux o en CI.
2. Integración continua con `pytest`, `ruff`, `flutter analyze` y `flutter test`; hoy no existe.
3. Convención de etiquetas `vMAJOR.MINOR.PATCH`.
4. Cuando el esquema deje de cambiar a diario, pasar a migraciones numeradas.
5. Límite operativo actual: 5 cuentas de visitante, solo Android; escalar más allá exige revisar capacidad del plan de Supabase.

## 8. Fuentes y enlaces

Cada fuente indica de dónde se obtuvo la información y qué secciones de este documento la usan. «Directa» significa que se leyó el contenido; «Inferida» significa que se dedujo de nombres, tamaños o estructura.

| Fuente | Ubicación | Tipo | Usada en |
|---|---|---|---|
| Contexto general del proyecto | `docs/` (General-Kyora-Context) | Directa | 1, 2, 3, 4, 5.3, 6.7, 7.2 |
| Guía de uso de Kyora | `docs/` (GUIA_KYORA) | Directa | 2.2, 5.1 |
| Documento base histórico | `docs/` (kyoraBase), primeras 60 líneas | Directa, parcial | 1 (visión y fases) |
| Puente PC↔móvil | `docs/` (Bridge-PC-Mobile), apartados 1 a 10 | Directa, parcial | 2.2, 2.3, 6.5 |
| Cambios de la reducción | `docs/` (Changes-New-Day) | Indexada, resumen leído en el contexto | 3.3 |
| Checklist del MVP | raíz del repositorio | Directa | 1 (alcance), 3 |
| README de Mobile (v. 20/12) | `platform/mobile/` | Directa | 3.2 (HERA), 4, 5.1, 7.4 |
| Dependencias y flavors de Mobile | `platform/mobile/pubspec.yaml` | Directa | 4 |
| Arranque y estado de HERA | `platform/mobile/lib/` (main, hera/main, hera/app, hera/state, hera/ui) | Directa, parcial | 3.2 |
| Chat familiar compartido | `platform/mobile/lib/kyora/data/` (hera_chat) | Directa, parcial | 3.2, 6.1 |
| Estructura de carpetas de Mobile y Desktop | Listados recursivos del repositorio | Directa (nombres y tamaños) | 5.1, 4 |
| Contenido de los módulos de Desktop | `platform/desktop/kyora/` | Inferida (por nombres y tamaños) salvo `core/actions` y `control/server`, leídos | 2.1, 2.2, 4, 5.1 |
| Registro de acciones | `platform/desktop/kyora/core/` | Directa | 2.1 |
| Servidor de control por Wi-Fi | `platform/desktop/kyora/control/` | Directa | 2.2, 6.5 |
| README del servidor (v. 20/12) | `server/supabase/` | Directa | 6.1, 6.2, 6.6 |
| Modelo de datos | `server/supabase/` (MODELO), versión del 28/11 | Directa | 6.1, 6.3, 6.4, 6.7 |
| SQL del chat familiar | `server/supabase/` (hera.sql) | Directa, primera parte | 3.2, 6.1, 6.3 |
| Resto de SQL (esquema, puente, calendario) | `server/supabase/` | Inferida (por nombres, tamaños y documentación) | 6.1 |
| Edge Function de cuentas | `server/supabase/functions/admin-users` | Descrita en MODELO, código no leído | 6.1 |
| Scripts de compilación y arranque | `docs/scripts/` | Directa en la compilación de HERA; el resto, inferida | 5.1, 7.4 |
| Bocetos de HERA | `docs/Kyora Mobile Screen Sketches - HERA Initiative/` | Solo nombres de archivo; imágenes no vistas | 3.2 |
| Configuración y ramas de Git | `.git` (HEAD, config, referencias de ramas y etiquetas) | Directa | 7.1, 7.2 |
| Reglas de exclusión de Git | `.gitignore` | Directa | 6.2, 7.4 |
| Credenciales (`.env` y claves de la app) | Servidor y Mobile | **No abiertas** a propósito | — |
| Respuestas de Gustavo | Conversación del 20/12/2026 | Directa | 3.2, 6.4, 7.2, 7.3, 7.4 |

**Notas de fiabilidad**

- Las cifras de pruebas (533 de 535 en Desktop, 843 en Mobile) son las del 28/11/2026 según el contexto general; no se volvieron a ejecutar.
- El propósito de las ramas `desktop-development`, `mobile-development` y `kyora-testing-phase` se dedujo de sus nombres y lo confirmó Gustavo; el flujo de la sección 7.3 es la forma propuesta de usarlas.
- El canje del código de 6 dígitos en HERA se tomó del README; no se probó.
- Nada se compiló ni se ejecutó durante la redacción de este documento.
