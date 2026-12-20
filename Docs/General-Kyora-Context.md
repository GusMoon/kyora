# Kyora · Contexto general del proyecto

> Estado al 28 de noviembre de 2026, **después de la reducción** descrita en [`Changes-New-Day.md`](Changes-New-Day.md) (rama `limpieza/new-day`).
> La versión anterior de este documento, con Merida, KyraFamily, las tareas y la IA, está en la etiqueta de git `respaldo-2026-11-28`.

## Índice

1. [Qué es Kyora](#1-qué-es-kyora)
2. [El ecosistema](#2-el-ecosistema)
3. [Decisiones](#3-decisiones)
4. [Stack](#4-stack)
5. [Kyora, la PC](#5-kyora-la-pc)
6. [Mobile, el móvil](#6-kyra-el-móvil)
7. [Backend](#7-backend)
8. [Datos: dónde vive cada cosa](#8-datos-dónde-vive-cada-cosa)
9. [Seguridad](#9-seguridad)
10. [Diseño](#10-diseño)
11. [Scripts y puesta en marcha](#11-scripts-y-puesta-en-marcha)
12. [Calidad](#12-calidad)
13. [Estado, pendientes y problemas conocidos](#13-estado-pendientes-y-problemas-conocidos)
14. [Mapa del repositorio](#14-mapa-del-repositorio)
15. [Glosario](#15-glosario)

---

## 1. Qué es Kyora

Un entorno personal de Gustavo: un escritorio para Windows 11 y su app de Android, unidos por Supabase. La visión original (`kyoraBase.md`) es un asistente tipo JARVIS por fases; hoy el proyecto se concentra en **chat, música, configuración, contraseñas y diseño visual**, sobre el escritorio de la PC.

**Principio rector:** toda función de la PC es una **acción con nombre** (`modulo.accion`) que la interfaz invoca; así otras entradas (móvil, voz, IA) podrían llamar a las mismas.

## 2. El ecosistema

```
 ┌──────────────────────┐        ┌──────────────────────────────┐        ┌──────────────────────┐
 │ KYORA (PC, Windows)  │◄──────►│ SUPABASE                     │◄──────►│ KYRA (Android)       │
 │ Python + PySide6     │ HTTPS  │ Postgres + RLS · Auth        │ HTTPS  │ Flutter · Kyora Mobile  │
 │ ventanas, buscador,  │  WS    │ Storage · Realtime           │  WS    │ chat, música, nube,  │
 │ notas, chat, música  │        │ Edge Functions · pg_cron     │        │ contraseñas, inicio  │
 └──────────────────────┘        └──────────────────────────────┘        └──────────────────────┘
```

- Una sola cuenta de administrador desde la PC y el móvil.
- Lo local primero: cada mensaje se guarda antes de enviarse; las contraseñas se cifran en el teléfono.

## 3. Decisiones

### 3.1 Reducción del 28/11/2026

| Tema | Decisión |
|---|---|
| PC | Se conserva el escritorio (ventanas, escritorios, buscador, explorador, notas, Wi‑Fi, Bluetooth, energía, calendario local, clima), chat, música, configuración y visual. Se quitan las **tareas**. |
| Móvil | Solo **Kyora Mobile**: chat, música, configuración, contraseñas, Inicio, launcher, apps, gestos, clima y la Nube completa. |
| Archivado | IA local, avatar y Segundo Cerebro (`ideas/ia`); voz (`ideas/voz`). |
| Retirado | Merida, KyraFamily, chat familiar y privado, calendario compartido, finanzas, alarmas, hábitos, recordatorios, mejoras y contactos. |
| Cuentas | Se dejan de desarrollar; no se elimina su código de servidor ni sus tablas. |
| Nube | Se vacía `cloud/`, se conserva la lógica. |
| Carpetas | `Family` pasó a `Platform`. |

### 3.2 Arquitectura (vigentes)

| # | Decisión | Por qué | Alternativa descartada |
|---|---|---|---|
| D1 | Un backend común (Supabase) para PC y móvil. | Postgres, Auth, archivos y tiempo real sin servidor propio; el plan gratuito basta *(motivo en parte inferido)*. | Servidor propio. |
| D2 | Todo en Python para la PC. | Lógica e interfaz en un lenguaje y un proceso. | Tauri/Rust y pywebview (primeras versiones del proyecto). |
| D3 | PySide6 (Qt). | Transparencia real, pintura propia y señales entre hilos. | Interfaz web. |
| D4 | Acciones con nombre en un registro (`core/actions.py`). | Una sola puerta de entrada para cada función. | Llamadas directas desde los widgets. |
| D5 | Monolito modular; lo de Windows tras `system/`. | Mantenible por una persona y adaptable. | Servicios separados. |
| D6 | Gestor de ventanas propio, mosaico de máximo 3 por escritorio (ideas de GlazeWM). | Control total y menos ruido. | Usar GlazeWM; 4 divisiones; pizarrón libre. |
| D7 | Atajos con `Ctrl+Shift`; la tecla Windows queda bloqueada. | No chocan con los atajos de las apps *(motivo inferido)*. | `Win+…`. |
| D8 | El gancho del teclado, en un proceso aparte. | Las teclas llegaban hasta 2 s tarde con la interfaz ocupada. | Dentro de Qt. |
| D9 | Salida segura: cierre limpio, atajo de emergencia y rescate. | Windows nunca queda sin barra ni ventanas. | — |
| D10 | Notas en archivos `.md`. | Texto portable, sin base de datos. | SQLite. |
| D11 | Supabase: RLS en todo; funciones RPC para la lógica; `schema.sql` único e idempotente. | La base impone las reglas. | Filtrar solo en la app; migraciones versionadas. |
| D12 | El dispositivo crea el id del mensaje. | Reintentar no duplica. | Id del servidor. |
| D13 | Borrar del servidor solo tras confirmar la recepción, 24 h después. | No perder archivos y no llenar el plan gratuito. | Borrar por antigüedad. |
| D14 | Bóveda cifrada en el dispositivo (PBKDF2 + AES-GCM), sin recuperación. | Supabase nunca ve las contraseñas. | Cifrado en el servidor. |
| D15 | Sin Firebase: avisos locales. | Menos dependencias; se acepta no avisar con la app cerrada. | FCM. |
| D16 | Flutter, un solo flavor `admin` con el identificador de siempre. | La app instalada se actualiza encima. | Quitar los flavors (cambiaría el nombre del APK). |
| D17 | `vaciado.sql` separado de `schema.sql`, sin `CASCADE` y con confirmación. | Lo destructivo no ocurre por repetir la instalación. | Borrar dentro de `schema.sql`. |

## 4. Stack

| Parte | Tecnología |
|---|---|
| PC | Python 3.12 (`Platform\Desktop\.venv`), PySide6 6.12 (Essentials y Addons), pywin32, psutil, websockets, yt-dlp + yt-dlp-ejs + FFmpeg, pypdfium2, winrt (Bluetooth), Open-Meteo, pytest y ruff. |
| Móvil | Flutter 3.47+ (Dart 3.13.7), `supabase_flutter`, `just_audio` y `just_audio_background`, `audio_session`, `video_player`, `shared_preferences`, `flutter_local_notifications`, `cryptography`, `file_picker`, `image_picker`, `url_launcher`, `http`; Kotlin propio. |
| Backend | PostgreSQL de Supabase, Auth, Storage, Realtime, Edge Functions (Deno), `pg_cron` y `pg_net`. |

## 5. Kyora, la PC

Entrada: `kyora/__main__.py` → `kyora/app.py`, que une interfaz, gestor de ventanas, atajos y acciones. Instancia única. Los hilos de Windows hablan con la interfaz por señales de Qt.

| Módulo | Qué hace | Código (`Platform/Desktop/kyora/`) |
|---|---|---|
| Gestor de ventanas y escritorios | Mosaico de 3, ventanas en espera, escritorios con holograma, arrastre a huecos. | `wm/`, `ui/switcher.py`, `ui/dropzones.py` |
| Escritorio de Kyora (HUD) | Solo la **torre** holográfica (abajo a la izquierda, animada): cada nivel es una función. Un clic en un nivel divide la pantalla: el nivel pasa a ser la pieza principal, con sus tarjetas y el detalle a la derecha. 1 funciones básicas (Música, Notas, accesos), 2 chat (Claude, móvil), 3 almacenamiento (Server y carpetas), 4 configuración (hora, equipo, ajustes y **interruptores para encender y apagar cada sección de Kyora**). Fondo sin bordes y tramado (sin franjas). | `ui/hudscreen.py`, `ui/desk_scene.py`, `ui/desk_levels.py`, `ui/desk_levels_data.py`, `ui/desk_model.py`, `ui/iso_ink.py`, `ui/dither.py`, `core/sections.py` |
| Buscador | Ventanas, páginas web, apps, carpetas y archivos (`<`, `/`, `@`). Aloja notas, chat y fondos. | `ui/search*.py`, `search/` |
| Archivos | Árbol, vista previa y operaciones con Papelera y deshacer. | `directory/`, `ui/explorer/` |
| Notas | Un `.md` por nota, con barra de formato. | `notes/`, `ui/notes.py`, `core/mdfile.py` |
| Chat | Cola local, subida a Storage, Realtime, adjuntos hasta 50 MB. | `chat/`, `ui/chat.py` |
| Música | Listas de YouTube, escucha en *streaming*, MP3 y envío a quien elijas. | `music/`, `ui/musicpage.py` |
| Configuración | Atajos editables, ejecutables, fondos, rendimiento, páginas web y navegador. | `config.py`, `ui/configpage.py` |
| Equipo | Wi‑Fi, Bluetooth, volumen, brillo, energía, clima, calendario local. | `system/`, `ui/panels.py` |
| Fondos y colores | El acento sale del fondo de pantalla. | `ui/accent.py`, `ui/wallpaper*.py` |

**Familias de acciones:** `wm`, `desktop`, `search`, `notes`, `directory`, `files`, `chat`, `music`, `wifi`, `bluetooth`, `audio`, `display`, `system`, `power`, `app`, `wallpaper`, `config`, `state`, `hud`, `switcher`.

**Atajos principales:** `Ctrl+Shift+Espacio` (buscador), `Ctrl+Shift+` `N` (notas), `C` (chat), `M` (música), `W` (fondos), `H` (escritorio de Kyora), `E` (escritorio nuevo), `X` (energía); `Ctrl+Alt+Q` (cerrar) y `Ctrl+Alt+Shift+Q` (emergencia). Lista completa: `COMANDOS.md`. Un `config.json` antiguo descarta solo el atajo retirado de las tareas.

## 6. Mobile, el móvil

| Parte | Notas |
|---|---|
| Acceso | Solo administradores verificados. Si la sesión caduca, lo abierto sigue y Configuración lo avisa. |
| Inicio | Hora, clima, estado del teléfono, accesos y reproductor. |
| Launcher, apps y gestos | Opcional como pantalla de inicio; doble toque para apagar la pantalla. |
| Música | Canciones de la PC y del teléfono, álbumes, velocidad y tono. |
| Nube (en Configuración) | Uso del servidor, archivos, Vault (carpeta local) y **chat con la PC**. |
| Contraseñas (en Configuración) | Bóveda cifrada. |
| Usuarios (en Configuración) | Gestión de cuentas con `admin-users`. |

Código en `Platform/Mobile/lib/` (`data/`, `state/`, `ui/`, `models/`, `util/`); `data/chat_repository.dart` es quien habla con Supabase. Detalle: `Platform/Mobile/README.md`.

## 7. Backend

8 tablas (`profiles`, `conversations`, `messages`, `attachments`, `music_tracks`, `chat_commands`, `vault_meta`, `vault_entries`), 19 funciones SQL, el bucket `chat-files`, Realtime en mensajes, adjuntos y música, y dos Edge Functions (`admin-users`, `cleanup-expired`).

**La referencia completa es [`Server/supabase/MODELO.md`](../Server/supabase/MODELO.md)**: tablas, permisos, funciones, Storage y cómo aplicar los cambios.

## 8. Datos: dónde vive cada cosa

| Lugar | Contenido |
|---|---|
| `%APPDATA%\Kyora\` | `config.json`, `chat.sqlite`, `chat.env` (opcional), `music.json`, `music_sync.json`, `cookies.txt` (opcional), `kyora.log` |
| `Documentos\Notas Kyora\` | Notas |
| Restos que Kyora ya no usa (no se borran) | `%APPDATA%\Kyora\tasks.db`, `brain.json`, la carpeta del Segundo Cerebro y `Documentos Kyora` (IA) |
| Supabase | Ver §7. |
| Teléfono | Preferencias, carpeta de música y carpeta Vault. |
| Nunca en git | `.env`, `Platform/Mobile/env.json`, `.venv`, compilados y APKs. |

## 9. Seguridad

- RLS en las 8 tablas; `is_admin()` exige rol y verificación.
- Registro público apagado; cuentas solo con `admin-users`; del código solo se guarda el hash.
- Contraseñas cifradas en el dispositivo.
- El proxy de audio de la música solo escucha en `127.0.0.1`.
- Acciones destructivas con segunda pulsación; los archivos de la PC van a la Papelera.
- Problemas abiertos: §13 y `MODELO.md`.

## 10. Diseño

Norma en [`DISEÑO.md`](DISEÑO.md): grafito `#08090B`, cuadrícula, esquinas rectas, un solo acento sacado del fondo, rojo solo para avisar, Space Grotesk 15 px para leer e IBM Plex Mono 12 px para rótulos, y el efecto holograma de aparición. Mobile usa el mismo lenguaje (estilo «Cyber»).

## 11. Scripts y puesta en marcha

| Script (`scripts/`) | Para qué |
|---|---|
| `Kyora\Kyora.vbs` | Abrir Kyora sin consola. |
| `Kyora\iniciar_kyora.bat`, `cerrar_kyora.bat`, `rescate_kyora.bat`, `actualizar_kyora.bat` | Depurar, cerrar, rescatar, actualizar. |
| `Kyora\instalar_inicio.bat`, `quitar_inicio.bat` | Arranque con Windows. |
| `Kyora\probar_chat.bat` | Probar el chat. |
| `Mobile\preparar_movil.bat`, `compilar_movil.bat`, `compilar_admin.bat`, `iniciar_movil.bat` | App del móvil. |

Entorno de la PC:

```
cd Platform\Desktop
py -3.12 -m venv .venv
.venv\Scripts\python.exe -m pip install -r requirements-dev.txt
```

Si usas el arranque automático, vuelve a ejecutar `instalar_inicio.bat` después del renombrado.

## 12. Calidad

Resultados del 28/11/2026:

| Ámbito | Resultado | Fallos (ya existían antes) |
|---|---|---|
| PC (`pytest`) | 533 pasan, 2 fallan | Dos de `test_search_preview.py` (foco de ventana). A veces Qt se cae al ejecutarse sin pantalla. |
| PC (`ruff`) | 21 avisos | Los mismos 21 que antes. |
| Móvil (`flutter test`) | 843 pasan, 5 omitidas, 7 fallan | `cyber_style_test.dart` no compila (usa funciones que no existen); 5 de `section_motion_test` y 1 de `section_host_test`. |
| Móvil (`flutter analyze`) | errores solo en `cyber_style_test.dart` y 3 avisos | Sí. |
| Base de datos | 16 comprobaciones en un Postgres embebido | — |
| Edge Functions | reglas probadas con `node --test` (7) | No se ejecutaron en Deno. |

**No se compiló el APK** (falta el SDK de Android): los cambios de Kotlin, Gradle y manifiesto están sin compilar. Tampoco se probó en un teléfono, ni se abrió Kyora en el escritorio, ni se tocó el Supabase real.

Antes de la reducción la app del móvil **no compilaba** (faltaba un `import` en `ui/cyber/cyber_mosaic.dart`); ya está corregido.

## 13. Estado, pendientes y problemas conocidos

### Pendiente de hacer a mano

1. Seguir `MODELO.md`, «Aplicar los cambios» (respaldo, desplegar funciones, instalar apps, Storage, `vaciado.sql`, `schema.sql`).
2. Compilar e instalar Kyora Mobile; desinstalar KyraFamily.
3. Revisar la rama `limpieza/new-day` y fusionarla en `main`.

### Problemas conocidos

| Problema | Nota |
|---|---|
| El bloqueo tras 5 códigos fallidos nunca actúa. | `claim_account` (ver `MODELO.md`). |
| No hay pantalla para canjear el código: las cuentas nuevas no se verifican y los visitantes no tienen app. | Consecuencia de retirar KyraFamily con las cuentas congeladas. |
| `chat_commands` no la usa ninguna app. | Se conservó por decisión; se puede retirar. |
| Queda código sin uso en el móvil (`remembered_account.dart`, `claimAccount`, ramas sin estilo Cyber y algunos widgets). | Limpieza opcional. |
| `COMANDOS.md` aún describe «ejes» y un mapa de ventanas que se retiraron antes. | Anterior a esta reducción. |
| `supabase/.temp/linked-project.json` (y dos copias bajo `Server/`) están versionados. | Conviene quitarlos de git. |
| `DISEÑO.md` conserva filas históricas de funciones retiradas; `kyoraBase.md` y `adiciones.txt` son históricos. | No describen el estado actual. |

## 14. Mapa del repositorio

```
kyora/
├── Docs/                  Contexto, guía, comandos, diseño, cambios (e históricos)
├── Platform/
│   ├── Kyora/             PC: kyora/ (core, wm, system, ui, search, directory, notes, chat, music), tests/, tools/
│   └── Mobile/              Móvil: lib/, android/, test/, assets/
├── Server/supabase/       schema.sql · vaciado.sql · MODELO.md · cleanup.sql · functions/ · endpoints.md
├── scripts/               Kyora/ y Mobile/
└── globalAssets/          Fuentes e imágenes de marca
```

### Ramas y etiquetas

| Nombre | Contiene |
|---|---|
| `respaldo-2026-11-28` (etiqueta) y `respaldo/2026-11-28` | Todo, antes de la reducción. |
| `ideas/ia` | Ese mismo estado, para recuperar la IA local, el avatar y el Segundo Cerebro. |
| `ideas/voz` | Ese mismo estado, para recuperar la voz de Mobile y sus herramientas de entrenamiento. |
| `limpieza/new-day` | El proyecto reducido. |

## 15. Glosario

| Término | Significado |
|---|---|
| **Kyora** | La aplicación de Windows. |
| **Mobile / Kyora Mobile** | La app de Android. |
| **Administrador / visitante (`intern`)** | Los dos roles de cuenta. |
| **Acción** | Función con nombre del catálogo de la PC. |
| **Mosaico** | Hasta 3 ventanas visibles por escritorio. |
| **En espera** | Ventana o mensaje que aún no se muestra o no se ha enviado. |
| **Vault** | La carpeta del teléfono que se ve en la Nube. No es la bóveda. |
| **Bóveda** | El almacén cifrado de contraseñas. |
| **RLS / RPC** | Seguridad por fila de Postgres / función llamada desde la app. |
