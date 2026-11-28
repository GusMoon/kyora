# Kyora · Contexto general del proyecto

> Fecha de la lectura: 28 de noviembre de 2026 · Rama `main` · último commit `a83348a` (17/11/2026).
> Este documento resume **todo el ecosistema** (PC, móvil, web, backend y scripts), las **decisiones** tomadas y su motivo, y el **estado real** del código. Sirve para que cualquier persona (o agente de IA) entienda el proyecto sin leer los 300 y tantos archivos.
> Fuentes: el código del repositorio y los documentos de `Docs/`, `Server/supabase/` y `scripts/`. Donde algo viene de un documento antiguo o no está documentado, se indica.

---

## Índice

1. [Qué es Kyora](#1-qué-es-kyora)
2. [El ecosistema de un vistazo](#2-el-ecosistema-de-un-vistazo)
3. [Decisiones de arquitectura](#3-decisiones-de-arquitectura)
4. [Stack tecnológico por componente](#4-stack-tecnológico-por-componente)
5. [Kyora · la PC (Python + Qt)](#5-kyora--la-pc-python--qt)
6. [Kyra · la app del móvil (Flutter)](#6-kyra--la-app-del-móvil-flutter)
7. [Merida · la consola web (TypeScript + Vite)](#7-merida--la-consola-web-typescript--vite)
8. [Backend: Supabase](#8-backend-supabase)
9. [Datos: dónde vive cada cosa](#9-datos-dónde-vive-cada-cosa)
10. [Seguridad y privacidad](#10-seguridad-y-privacidad)
11. [Diseño visual](#11-diseño-visual)
12. [Scripts y puesta en marcha](#12-scripts-y-puesta-en-marcha)
13. [Calidad y pruebas](#13-calidad-y-pruebas)
14. [Estado del proyecto y hoja de ruta](#14-estado-del-proyecto-y-hoja-de-ruta)
15. [Discrepancias y deuda técnica detectadas](#15-discrepancias-y-deuda-técnica-detectadas)
16. [Mapa del repositorio](#16-mapa-del-repositorio)
17. [Glosario](#17-glosario)

---

## 1. Qué es Kyora

**Kyora** es un entorno personal para Windows 11, pensado para Gustavo, que aspira a ser un agente tipo "JARVIS": controla el ordenador, organiza el trabajo y se conecta con el móvil. Hoy tiene tres piezas que comparten un mismo backend:

| Pieza | Nombre | Qué es |
|---|---|---|
| Escritorio | **Kyora** | Shell de Windows hecho en Python: gestor de ventanas en mosaico, buscador, tareas, notas, explorador de archivos, música, chat, IA local y avatar. |
| Móvil | **Kyra** | App Android en Flutter con el chat, la música que manda la PC, tareas, calendario, finanzas, contraseñas y más. Sale en dos variantes: **KyraAdmin** y **KyraFamily**. |
| Web | **Merida** | Consola web local (navegador) con tareas, calendario, bóveda de contraseñas, finanzas, mejoras, música, nube, chat y chat familiar con llamadas. |

El nombre es parte del concepto: **Kyra** (la de la familia y el móvil) y **Merida** (la consola web) son de la misma familia visual y funcional que Kyora.

### Fases del proyecto (de `Docs/kyoraBase.md`)

| Fase | Meta | Estado |
|---|---|---|
| **1** | Control y accesos de la interfaz para mejorar el flujo de trabajo en el ordenador. | **En curso** (es lo que se construye). |
| 2 | Chat entre ordenador y móvil: documentos, archivos, recordatorios, mensajes y comandos en ambos sentidos. | Avanzada: el chat PC↔móvil ya funciona con Supabase. |
| 3 | Reconocimiento de movimiento por cámara para manejar el PC sin ratón. | No iniciada. |
| 4 | Modelos de IA para voz, dictado y comandos por voz. | No iniciada (hay IA de texto local, ver §5.9). |
| 5 | Modelos de IA que responden peticiones y manipulan el ordenador. | No iniciada. |

**Principio rector:** toda función de Kyora es una **acción con nombre** que la interfaz invoca. Móvil, voz e IA deben llamar al mismo catálogo de acciones, para no reescribir nada.

**Criterio de "Fase 1 terminada":** Gustavo puede pasar una jornada normal sin abrir el Explorador de Windows, gestionando archivos, tareas y notas, organizando ventanas, moviéndose entre escritorios y consultando el estado del equipo.

---

## 2. El ecosistema de un vistazo

```
 ┌──────────────────────┐         ┌─────────────────────────────────────┐         ┌──────────────────────┐
 │ KYORA (PC, Windows)  │         │ SUPABASE (un solo proyecto)         │         │ KYRA (Android)       │
 │ Python + PySide6     │◄───────►│ Postgres + RLS · Auth · Storage     │◄───────►│ Flutter              │
 │ WM, buscador, tareas │  HTTPS  │ Realtime (WebSocket) · Edge Funcs   │  HTTPS  │ KyraAdmin / KyraFam. │
 │ chat, música, IA     │  WS     │ pg_cron (limpieza cada hora)        │  WS     │ chat, música, HUD    │
 └─────────┬────────────┘         └──────────────▲──────────────────────┘         └──────────────────────┘
           │ 127.0.0.1                           │ HTTPS / WS
 ┌─────────▼────────────┐                        │
 │ Servicio de música   │                        │
 │ (Python, :5190)      │                        │
 └─────────▲────────────┘                        │
           │ 127.0.0.1                           │
 ┌─────────┴────────────┐                        │
 │ MERIDA (navegador)   │────────────────────────┘
 │ TypeScript + Vite    │
 │ :5180                │
 └──────────────────────┘
```

Principios que cruzan todo el ecosistema:

- **Una sola cuenta del administrador** entra desde la PC, el móvil y Merida. Cada fila de datos lleva `owner_id`, y la seguridad por fila (RLS) de Postgres lo hace cumplir.
- **Las credenciales no viajan a ningún cliente.** La PC y Merida leen la URL y la clave pública (anon) de `Server/supabase/.env`; las contraseñas se escriben en pantalla.
- **Lo local primero.** La PC guarda cada mensaje en SQLite antes de enviarlo; el móvil tiene su bandeja "en espera"; Merida cifra sus contraseñas en el navegador.

---

## 3. Decisiones de arquitectura

Cada decisión indica **qué se eligió**, **por qué** y **qué se descartó**. Cuando el motivo no está escrito en el repositorio, se marca como *(motivo inferido)*.

### 3.1 Estructura general

| # | Decisión | Por qué | Descartado / notas |
|---|---|---|---|
| D1 | **Un ecosistema con tres clientes y un backend común** (PC, móvil, web). | Gustavo entra con la misma cuenta desde todos lados y ve los mismos datos. | Un backend propio por cliente habría duplicado lógica. |
| D2 | **Núcleo y interfaz separados** (Kyora). La interfaz solo muestra y captura; el núcleo tiene la lógica. | Permite reutilizar las acciones desde el móvil, la voz o la IA. | Interfaz con lógica mezclada (lo que se quiso evitar). |
| D3 | **Acciones con nombre** (`tasks.create`, `wm.move`, `chat.send`…) en un registro (`kyora/core/actions.py`). | Principio rector de la Fase 1: una sola puerta de entrada para interfaz, atajos, móvil, voz e IA. Las destructivas piden confirmación. | Llamar funciones directamente desde cada widget. |
| D4 | **Monolito modular** (Kyora): cada módulo (tasks, directory, chat, music…) con sus acciones y sin depender de los demás. | Mantenible para una sola persona sin la complejidad de microservicios. | Microservicios locales. |
| D5 | **Capa de adaptación al sistema operativo** (`kyora/system/`, `win32.py`). | Todo lo específico de Windows queda tras interfaces, para portar a otro SO escribiendo un adaptador. | Acoplar la lógica a `pywin32`. |
| D6 | **Backend único en Supabase** (PC, móvil y web). | Un solo proyecto con Postgres, autenticación, almacenamiento de archivos y tiempo real. El plan gratuito basta. | *(motivo inferido)* Evitar tener que montar un servidor propio. |
| D7 | **Servidores locales solo en `127.0.0.1`** (servicio de música de Merida, IA con Ollama, proxy de audio de Kyora). | Nada del equipo queda expuesto a la red. Los servicios piden un token por sesión. | Servidores escuchando en la red local. |
| D8 | **Clientes que entregan, nunca bloquean.** Las tareas pesadas corren en hilos (descargas, copias, búsquedas, envíos) y avisan por señales. | La interfaz no se congela; principio de rendimiento del `kyoraBase.md`. | Trabajo pesado en el hilo de la interfaz. |

### 3.2 Kyora (PC)

| # | Decisión | Por qué | Descartado / notas |
|---|---|---|---|
| D9 | **Todo en Python 3.14** (lógica e interfaz). El entorno es `Family\Kyora\.venv`. | Lógica e interfaz en un mismo lenguaje y un mismo proceso (`kyoraBase.md`, cambio de la v1.1 y v1.2). | **Tauri/Rust** (stack de la v1.0, descartado en la v1.1). El motivo exacto no se documenta; *(motivo inferido: mucho trabajo para un solo desarrollador)*. |
| D10 | **PySide6 (Qt)** para la interfaz. | Ventanas con transparencia real (marco, barra, buscador), pintura propia con `QPainter` y señales seguras entre hilos. | **pywebview** (HTML/CSS/JS), descartado en la v1.2 porque obligaba a mezclar dos lenguajes. |
| D11 | **Gestor de ventanas propio** (`kyora/wm/`), inspirado en GlazeWM (Rust, GPL-3.0: se toman las ideas, no el código). | Mosaico de 3 ventanas por escritorio, con el resto en espera. Control total del comportamiento. | Usar GlazeWM como programa externo. |
| D12 | **Mosaico máximo de 3 ventanas por escritorio.** Nunca 4. | Regla fijada en el proyecto (`kyoraBase.md`, §4.5): se busca menos ruido visual y foco. | Pizarrón libre (quitado el 26/10), mosaico con ejes 2×2 y la división en 4 (quitados en octubre, `adiciones.txt`). |
| D13 | **Escritorios propios de Kyora**, con el escritorio de Kyora detrás de las ventanas en lugar del de Windows. | El escritorio de Kyora muestra el reactor con la hora, las apps y los escritorios. | Usar el escritorio nativo de Windows. |
| D14 | **Atajos con `Ctrl+Shift`** (la tecla Windows queda bloqueada). Los `Alt+…` quedan para las apps. | Según `adiciones.txt` (27/10), todos los atajos pasan a `Ctrl+Shift+tecla`. *(Motivo inferido: la tecla Windows abre el menú de Inicio y dependía del gancho de teclado; `Ctrl+Shift` no choca con las apps.)* | Atajos con `Win+` (usados del 22/10 al 26/10). |
| D15 | **El gancho de teclado vive en su propio proceso** (`system/keyproc.py`). | Las teclas llegaban hasta 2 s tarde cuando la interfaz estaba ocupada (24/10). | Gancho dentro del proceso de Qt. |
| D16 | **Ocultar la barra de tareas de Windows** y **apagar el acoplado de ventanas de Windows** mientras Kyora está abierta; devolverlo todo al cerrar. | Kyora necesita el control de la pantalla. | Dejar Windows gestionar las ventanas. |
| D17 | **Seguridad de salida**: cierre limpio, atajo de emergencia (`Ctrl+Alt+Shift+Q`) y `rescate_kyora.bat` / `--rescue`. | Si Kyora falla, el usuario nunca se queda sin barra de tareas ni ventanas ocultas. Es un requisito del `kyoraBase.md` (§3, punto 5). | Ninguna: es obligatorio por diseño. |
| D18 | **Configuración en `%APPDATA%\Kyora\config.json`** con versión (`CONFIG_VERSION = 30`). Si la versión es antigua, se guarda como `config.old.json` y se crea uno nuevo. | Los valores por defecto nuevos se aplican sin pisar lo que el usuario ya tenía (se ofrecen una sola vez los atajos nuevos). | Migraciones automáticas complejas. |
| D19 | **Modo ligero** (`light_mode`): sin holograma ni borde luminoso en las ventanas. | Pensado para equipos con poca memoria; baja el consumo sin quitar funciones. | — |

### 3.3 Datos locales de Kyora

| # | Decisión | Por qué | Descartado / notas |
|---|---|---|---|
| D20 | **Tareas en SQLite** (`tasks.db`). | Relacional (subtareas, etiquetas, cronómetro) y sin servidor. | Archivos JSON. |
| D21 | **Notas en archivos `.md`** (una por nota, en `Documentos\Notas Kyora`). | Mismo criterio que el Segundo Cerebro (D22). *(Motivo inferido: el texto queda portable y legible con cualquier editor.)* Los metadatos son un encabezado mínimo. | Base de datos para notas. |
| D22 | **Segundo Cerebro solo con archivos `.md`, sin base de datos** (`kyora/brain/`). Está **oculto** en la interfaz, pero su lógica se conserva. | Mismo criterio que las notas; el índice (Soma, Núcleo) se calcula al vuelo, sin archivos de índice. | Base de datos o índices persistentes. |
| D23 | **Chat local en `chat.sqlite`**: cada mensaje se guarda **antes** de enviarse, como "en espera". | Sin internet no se pierde nada; al volver, se envía solo. | Enviar y esperar confirmación. |
| D24 | **Editor de notas con `QTextEdit`** que guarda Markdown. | Qt lo trae, sin web. TipTap (web) quedó descartado con la pila Python. | TipTap, descartado por ser web. |
| D25 | **Estado de tareas: cuatro estados** (pendiente, en proceso, en revisión, finalizada), sin prioridad ni checklist. | Decisión de Gustavo del 22/10/2026. | "Sin estados" (se cambió). |

### 3.4 Backend (Supabase)

| # | Decisión | Por qué | Descartado / notas |
|---|---|---|---|
| D26 | **Una sola cuenta de administrador** con varios dispositivos. Los demás usuarios son **visitantes** (rol `intern`) que solo reciben música o chatean en privado (Kyra/Merida). | Modelo familiar: el administrador es Gustavo y el resto de la familia son visitantes. | — |
| D27 | **Sin registro público.** Las cuentas las crea el administrador con la Edge Function `admin-users`; el correo es `usuario@kyra.local` (dominio inventado, nunca se usa). | Nadie puede darse de alta por su cuenta. No hace falta correo real ni verificación por email. | Registro público de Supabase (apagado). |
| D28 | **Código de 6 dígitos de un solo uso** para verificar cada cuenta nueva; se guarda solo su **hash** (`sha256(código + id)`), caduca a las 72 h y tiene límite de intentos. | Verificación sin correo y sin que el código quede en la base de datos. | Guardar el código en claro. |
| D29 | **Seguridad por fila (RLS)** en todas las tablas. Cada fila tiene `owner_id = auth.uid()`; el rol admin se comprueba con la función `is_admin()` (`security definer`). | La base de datos impone las reglas aunque un cliente se salte la lógica. | Filtrar solo en la aplicación. |
| D30 | **Funciones RPC como "endpoints"** (`POST /rest/v1/rpc/<nombre>`) para la lógica del chat, la música, las cuentas y la familia; **PostgREST directo** solo para CRUD sencillo (tareas, etiquetas, comandos). | Las RPC encapsulan reglas (idempotencia, `auth.uid()`, validaciones) en un solo lugar. El CRUD simple no necesita lógica. | Todo por PostgREST (menos control) o todo por Edge Functions (más latencia y despliegue). |
| D31 | **El esquema es un único `schema.sql` idempotente** (se puede ejecutar varias veces sin error). | Se pega entero en el SQL Editor de Supabase (`Server/supabase/README.md`). *(Motivo inferido: sencillez para un solo administrador.)* | Migraciones versionadas con la CLI de Supabase (no se usan). |
| D32 | **Envíos idempotentes**: el dispositivo genera el `uuid` del mensaje. | Si se reintenta un envío (sin internet, corte), no se duplica. | IDs generados por el servidor. |
| D33 | **Confirmación de recepción** (`received_at`) antes de borrar. | Un archivo no se borra del servidor hasta que el destinatario confirma que ya lo tiene guardado. | Borrar por tiempo sin confirmar. |
| D34 | **Limpieza automática a las 24 h** (Edge Function `cleanup-expired` + `pg_cron` cada hora). | Evita llenar el plan gratuito de almacenamiento. El chat familiar caduca a las 24 h sin esperar confirmación. | Guardar todo para siempre. |
| D35 | **Conflictos resueltos por `updated_at`** (trigger `sync_guard`: gana el cambio más reciente). Las novedades se bajan con un cursor `synced_at`. | Tareas editadas desde PC, móvil y Merida. Simple y predecible. | Resolución manual de conflictos. |
| D36 | **Tiempo real con Supabase Realtime** (WebSocket) en mensajes, adjuntos, llamadas y conversaciones privadas. | Llegada inmediata sin consultar cada pocos segundos. | Sondeo periódico. |
| D37 | **Notificaciones sin Firebase.** En Kyra son notificaciones locales (solo con la app en segundo plano); en Merida, notificaciones del navegador con la pestaña abierta. | Evitar Firebase y Web Push. Se asume la limitación de no avisar con la app cerrada. | Firebase Cloud Messaging / Web Push (no se usan). |
| D38 | **Las llamadas son WebRTC**, señalizadas en `family_call_signals`, sin servidor TURN. | Llamadas entre dispositivos sin coste de un servidor de medios. | Servidor de medios. Limitación: en algunas redes estrictas no conectan. |

### 3.5 Móvil (Kyra)

| # | Decisión | Por qué | Descartado / notas |
|---|---|---|---|
| D39 | **Flutter** para Android. | Un solo código para las dos variantes. El código nativo se limita a `MainActivity.kt` (guardar música con MediaStore) y `KyraNotificationListener.kt`. iOS no está previsto todavía. | — |
| D40 | **Dos variantes (flavors) de la misma app**: `KyraAdmin` (`com.kyora.kyora_chat`) y `KyraFamily` (`com.kyora.kyora_chat.family`). | Se instalan a la vez en el mismo teléfono, cada una con su sesión. La familia no ve las herramientas de administración. | Una sola app con roles. |
| D41 | **KyraAdmin puede ser launcher** (pantalla de inicio). KyraFamily nunca. | El administrador usa Kyra como pantalla principal del teléfono. | — |
| D42 | **Bandeja "en espera" y reintentos** para el chat. | Mismo principio que la PC (D23): nada se pierde sin conexión. | — |
| D43 | **Lectura en voz alta de notificaciones** (KyraAdmin, con permiso de notificaciones de Android). | Uso con la pantalla apagada (accesibilidad y comodidad). | — |
| D44 | **Estilo visual propio** (HUD sci-fi, "cyber-brutalista" en KyraFamily). | Ver §11. | — |

### 3.6 Web (Merida)

| # | Decisión | Por qué | Descartado / notas |
|---|---|---|---|
| D45 | **TypeScript sin framework** (manipulación directa del DOM) con **Vite**. | Dependencias mínimas: solo `supabase-js` y las fuentes. | React/Vue *(motivo inferido: mantener la web ligera)*. |
| D46 | **Bóveda de contraseñas cifrada en el navegador** con **PBKDF2-SHA-256 (600 000 vueltas) + AES-GCM 256**. La clave no es exportable. | Supabase solo guarda texto cifrado. Si Supabase se viera comprometido, las contraseñas siguen protegidas. | Cifrado en el servidor (la clave pasaría por Supabase). |
| D47 | **Sin recuperación de la contraseña maestra**, por diseño. | Consecuencia directa de D46: si se olvida, la bóveda no se puede abrir. | Clave de recuperación (no existe). |
| D48 | **Servicio de música en Python** (`kyora/merida/server.py`, puerto 5190) para la música de YouTube. | Un navegador no puede leer las cookies del navegador ni bajar de YouTube. Reutiliza el mismo motor que Kyora. | Hacerlo en el navegador (imposible por las restricciones de seguridad). |
| D49 | **Consola web portátil** (`usb/`) con su propio Node, Python y FFmpeg. | Se puede llevar en un USB y abrir en cualquier PC Windows de 64 bits sin instalar nada. No guarda credenciales. | — |

### 3.7 IA local (Kyora)

| # | Decisión | Por qué | Descartado / notas |
|---|---|---|---|
| D50 | **IA local con Ollama** y el modelo **`qwen3.5:4b`** (solo CPU). | Gustavo pidió una IA gratuita y local (memoria del proyecto). Los datos no salen del equipo. El modelo lo eligió él tras probarlo. | APIs de pago en la nube. |
| D51 | **Documentos generados en `%USERPROFILE%\Documentos Kyora`** y no en "Documentos". | Su carpeta "Documentos" está en OneDrive. | — |
| D52 | **El avatar se dibuja con código** (sin imágenes ni SVG). | Gustavo quiere un avatar propio basado en su referencia, sin archivos de imagen. | Imágenes o modelos 3D. |

Límites medidos del modelo (de la memoria del proyecto): las tareas de varios pasos fallan a menudo; corregir texto a veces cambia el sentido o el tiempo verbal; en documentos mete alguna palabra absurda. Las sumas de CSV las calcula el programa, no el modelo.

---

## 4. Stack tecnológico por componente

### 4.1 Kyora (PC)

| Capa | Tecnología | Versión / nota |
|---|---|---|
| Lenguaje | Python | 3.14 (`.venv`; el documento `kyoraBase.md` decía 3.12+). |
| Interfaz | PySide6 (Qt) + PySide6-Addons (audio y vídeo) | 6.12.0 |
| Windows | pywin32 (ventanas, atajos, Win32) | 312 |
| Procesos | psutil (CPU, RAM, disco, batería) | 7.2.2 |
| Chat en tiempo real | websockets (Supabase Realtime) | 17.4 |
| Música | yt-dlp + yt-dlp-ejs (desafío JS de YouTube) + FFmpeg (se instala con winget) | 2026.10.26 / 0.8.0 |
| Vista previa de PDF | pypdfium2 | 5.14.0 |
| Bluetooth | paquetes oficiales `winrt-*` (pywinrt) | 3.2.1 |
| Clima | Open-Meteo (API pública, por IP o por ciudad fija) | — |
| IA | Ollama en `127.0.0.1:11434` con `urllib` | modelo `qwen3.5:4b` |
| Pruebas y estilo | pytest, ruff | ver §13 |

### 4.2 Kyra (móvil)

| Capa | Tecnología |
|---|---|
| Framework | Flutter (SDK Dart `^3.13.7`) |
| Backend | `supabase_flutter` (auth, base de datos, Storage, Realtime) |
| Audio | `just_audio`, `just_audio_background`, `audio_session`, `video_player` |
| Archivos y multimedia | `image_picker`, `file_picker`, `path_provider`, `mime` |
| Local | `sqflite` (bandeja de espera), `shared_preferences` (ajustes, alarmas, cronómetro) |
| Avisos | `flutter_local_notifications`, `timezone`, `flutter_timezone` (sin Firebase) |
| Seguridad | `cryptography`, `cryptography_flutter`, `unorm_dart` (bóveda y contraseñas) |
| Nativo Android | `MainActivity.kt` (guardado de música con MediaStore), `KyraNotificationListener.kt` (lectura de notificaciones) |
| Pruebas | `flutter_test` y `sqflite_common_ffi` |

### 4.3 Merida (web)

| Capa | Tecnología |
|---|---|
| Lenguaje | TypeScript 7 (`tsc --noEmit`) |
| Empaquetado y desarrollo | Vite 8 |
| Backend | `@supabase/supabase-js` 2.x |
| Tipografías | `@fontsource` (Space Grotesk, IBM Plex Mono) |
| Pruebas | Vitest 5, jsdom |
| Música | el servicio Python de Kyora (`python -m kyora.merida`) |

### 4.4 Backend

| Componente | Tecnología |
|---|---|
| Base de datos | PostgreSQL de Supabase, con RLS, funciones SQL (`plpgsql` / `sql`) y triggers |
| Autenticación | Supabase Auth (correo y contraseña; registro público apagado) |
| Archivos | Supabase Storage (buckets `chat-files`, `family-files`) |
| Tiempo real | Supabase Realtime (`supabase_realtime` publication) |
| Funciones serverless | Edge Functions en Deno (`admin-users`, `cleanup-expired`) |
| Tareas programadas | `pg_cron` (cada hora) + `pg_net` |

---

## 5. Kyora · la PC (Python + Qt)

### 5.1 Arranque y procesos

- **Punto de entrada:** `Family/Kyora/kyora/__main__.py` → `kyora/app.py` (1 109 líneas): une la interfaz, el gestor de ventanas, los atajos y el catálogo de acciones.
- **Instancia única:** si Kyora ya está abierta, la segunda se niega ("Kyora ya está en marcha").
- **Hilos de Windows** (avisos, atajos, wifi, eventos) hablan con la interfaz solo por **señales de Qt** (`UiBridge`), que Qt entrega en el hilo principal.
- **Procesos aparte:** el gancho de teclado (`system/keyproc.py`) y el servicio de música de Merida (`kyora/merida/server.py`). Dentro del proceso principal, un proxy local de audio para el streaming.
- **Lanzadores:** `Scripts/Kyora/Kyora.vbs` (sin consola, uso diario) e `iniciar_kyora.bat` (con consola, para depurar). El arranque con Windows es una tarea programada (`tarea_inicio.ps1`, sin administrador).
- **Registro de errores:** `%APPDATA%\Kyora\kyora.log`.

### 5.2 Catálogo de acciones (`kyora/core/actions.py`)

Cada acción tiene un nombre `modulo.accion`. Las agrupa el prefijo. Estas son las familias registradas (la lista completa sale de `grep register` sobre `kyora/`):

| Familia | Qué hace | Ejemplos |
|---|---|---|
| `wm.*` | Gestor de ventanas: mover, cambiar de hueco, orientar, cerrar, mostrar 1/2/3, foco, reemplazar, aparcar. | `wm.move`, `wm.arrange`, `wm.show_count`, `wm.focus_next`, `wm.close` |
| `desktop.*` | Escritorios propios: crear, cambiar, renombrar, cerrar. | `desktop.create`, `desktop.step`, `desktop.close_current` |
| `search.*` | Buscador: abrir, consultar, lanzar, cambiar de modo (tareas, notas, chat…). | `search.toggle`, `search.open_mode`, `search.query` |
| `tasks.*`, `tags.*` | Tareas (SQLite), subtareas, etiquetas, cronómetro, estados. | `tasks.create`, `tasks.set_status`, `tasks.timer_start`, `tags.assign` |
| `notes.*` | Notas en `.md`. | `notes.create`, `notes.save`, `notes.delete` |
| `directory.*`, `files.*` | Explorador: abrir, copiar, mover, renombrar, papelera, búsqueda, deshacer, anclar lugares. | `directory.transfer`, `directory.recycle`, `directory.undo`, `files.children` |
| `chat.*` | Chat con Supabase: enviar, reintentar, historial, adjuntos, borrar. | `chat.send`, `chat.retry`, `chat.older`, `chat.save_attachment` |
| `music.*` | Música de YouTube: listas, descarga MP3, streaming, cookies, envío a destinatarios. | `music.playlists`, `music.download`, `music.stream`, `music.install_ffmpeg` |
| `wifi.*`, `bluetooth.*` | Ver, conectar, desconectar, encender/apagar. | `wifi.networks`, `bluetooth.set` |
| `audio.*`, `display.*` | Volumen y brillo. | `audio.set`, `display.set_brightness` |
| `system.*`, `power.*`, `app.*` | Estadísticas, apagar, reiniciar, suspender, salir de Kyora. | `system.stats`, `power.menu`, `app.release` |
| `wallpaper.*` | Fondo de pantalla; los colores de Kyora se recalculan a partir de él. | `wallpaper.set`, `wallpaper.mode` |
| `config.*` | Preferencias y atajos desde la interfaz. | `config.set_hotkeys`, `config.set_web_shortcuts` |
| `brain.*` | Segundo Cerebro (en disco, oculto en la interfaz). | `brain.create_note`, `brain.search` |
| `state.*`, `hud.*`, `switcher.*` | Estado del escritorio de Kyora, el reactor y el selector de ventanas. | `hud.toggle`, `switcher.toggle` |

Las acciones **destructivas** piden confirmación pulsando dos veces, sin ventanas de diálogo (regla de diseño, §11).

### 5.3 Gestor de ventanas (`kyora/wm/manager.py`, ~965 líneas)

- **Cada escritorio tiene su propio mosaico** de hasta **3 ventanas visibles**; las demás esperan en una lista. Una ventana nueva ocupa el lugar de la que tiene el foco.
- **Organizar:** `wm.arrange` cambia la orientación (arriba, abajo, a un lado), minimiza o cambia el reparto. La regla de 3 es fija.
- **Ventanas en espera:** las que no caben en las 3 visibles. Se ven en el aro de apps del escritorio de Kyora (`Ctrl+Shift+H`); un clic las trae. `Ctrl+Shift+R` reemplaza la ventana con foco por una en espera.
- **Ventanas que no caben** (apps con tamaño mínimo, como Calculadora o Fotos): Kyora detecta el tamaño mínimo y mueve la división para dar sitio.
- **Ventanas de un programa como administrador:** Windows no deja moverlas; Kyora lo avisa.
- **Escritorios:** `Ctrl+Shift+E` crea uno, `Ctrl+Shift+RePág/AvPág` cambia (con el holograma), `Ctrl+Shift+Alt+E` cierra el actual (sus ventanas pasan al anterior).
- **Solo el sistema operativo es de Windows:** el gestor habla con un objeto `system` (`kyora/system/win32.py`), por lo que se puede probar con uno falso (`tests/fakes.py`).

### 5.4 Escritorio de Kyora (HUD)

Sustituye el escritorio de Windows (ver D13). Muestra, en el centro, un **reactor**: el núcleo (hora, fecha y clima), un aro con las apps abiertas y otro con los escritorios. Se abre con `Ctrl+Shift+H`; `Esc` lo cierra. Las ventanas nuevas aparecen centradas, con el efecto holograma.

### 5.5 Buscador (`Ctrl+Shift+Espacio`)

Punto de entrada de casi todo. Busca en: ventanas, **páginas web** (las que el usuario añade), **apps** instaladas, **carpetas** y **archivos** (índice propio, `search/files_index.py`). Prefijos: `<` solo apps, `/` carpetas, `@` archivos. Desde el buscador se manejan también **tareas** (`Ctrl+Shift+T`, Kanban con `Ctrl+K`), **notas** (`Ctrl+Shift+N`), **chat** (`Ctrl+Shift+C`), **música** (`Ctrl+Shift+M`), **fondos** (`Ctrl+Shift+W`) y **configuración**. Tareas y notas nunca abren ventanas aparte.

### 5.6 Tareas (`kyora/tasks/`)

- **Modelo:** nombre, descripción, tiempo esperado, tiempo real, creación, actualización, entrega y finalización; subtareas (un solo nivel, con orden); etiquetas independientes; estado (pendiente, en proceso, en revisión, finalizada).
- **Cronómetro:** uno a la vez. El inicio queda guardado, así que sigue contando aunque Kyora se reinicie.
- **Interfaz:** tarjetas con barra de progreso; las subtareas como línea de tiempo (clic cambia de estado, arrastrar reordena, doble clic renombra); tablero Kanban.
- **Filtros:** etiqueta, fecha de entrega (hoy, semana, vencidas, sin fecha) y finalizadas.
- **Sincronización:** las mismas tareas se usan desde el móvil y Merida (tablas `tasks`, `tags`, `task_tags` en Supabase).

### 5.7 Notas (`kyora/notes/`)

- Un `.md` por nota en `Documentos\Notas Kyora`, con metadatos mínimos (creada, actualizada, color) y el título en la primera línea.
- Editor con barra de formato (negrita, cursiva, tachado, título, lista, cita, enlace) que guarda Markdown.
- Guardado seguro (archivo temporal y cambio de golpe) y borrado a la Papelera de Windows.

### 5.8 Explorador de archivos (`kyora/directory/` y `kyora/ui/explorer/`)

- **Estilo Nautilus:** árbol de carpetas, lugares anclados y vista previa.
- **Previsualización:** `.txt`, `.md`, código (`.py`, `.json`, `.gitignore`…), `.mp3`, `.mp4`, `.pdf`, `.png`, `.jpg`. Word queda fuera.
- **Operaciones:** crear, renombrar, abrir, copiar (duplicar en el mismo sitio o en otro), mover, borrar (**a la Papelera de Windows**; Kyora no tiene papelera propia), búsqueda, selección múltiple.
- **Conflictos de nombre** resueltos con diálogo, **progreso** en operaciones largas y **deshacer** (`directory.undo`).
- El acceso y su atajo actual están en `Docs/COMANDOS.md` (el documento `kyoraBase.md` describe una versión anterior, ver §15).

### 5.9 Chat (`kyora/chat/`)

- **Conexión:** Supabase con las credenciales de `Server/supabase/.env` (o `%APPDATA%\Kyora\chat.env`). Sin ellas, el chat no se conecta, pero Kyora funciona igual.
- **Envío:** cada mensaje se guarda en `chat.sqlite` como **en espera**; el hilo de envío sube primero los archivos a Storage y luego llama a la función `send_message`. Sin internet se reintenta solo.
- **Recepción:** conexión WebSocket a Realtime. Si se corta, reconecta con espera creciente y pide lo que se perdió (`list_messages` con `p_after`).
- **Confirmación:** cuando Kyora guarda un mensaje que llegó de otro dispositivo, llama a `confirm_messages_received`; esto permite que la limpieza automática borre el mensaje a las 24 h.
- **Interfaz:** conversación *General*, burbujas con hora y estado, adjuntos (fotos, archivos hasta 50 MB), "Descargar" en Descargas.

### 5.10 Música (`kyora/music/`)

- **Listas de YouTube** del usuario con sus cookies de navegador (`music.browser`, por defecto `chrome`). Si el navegador falla al leer las cookies (error DPAPI), se usa un `cookies.txt` exportado (`%APPDATA%\Kyora\cookies.txt` o `music.cookies_file`).
- **Escuchar sin bajar:** `Enter` reproduce en *streaming* a través de un **proxy local** en `127.0.0.1` que pide el audio a YouTube con las cabeceras de yt-dlp (QtMultimedia solo recibe 403 sin ellas). Si la canción ya está descargada, suena el MP3 local.
- **Descargar:** MP3 a 320 kbps con yt-dlp + FFmpeg, a la carpeta Música. "Descargar" baja las que faltan; "Reintentar" solo las fallidas.
- **Sincronización a Supabase** (`music/sync.py`): cada canción descargada se sube **una sola vez** a Storage (`<usuario>/music/<id>/…`) y se registra una fila en `music_tracks` por destinatario (Yo o un visitante). Pendientes en `music_sync.json`.

### 5.11 Servicio de música de Merida (`kyora/merida/`)

Proceso Python aparte que hace para Merida lo mismo que la página de Música de Kyora, con el mismo motor. Escucha solo en `127.0.0.1:5190`, responde solo a la página de Merida y exige un token que escribe al arrancar en `%APPDATA%\Kyora\merida_service.json`. Su configuración está en `%APPDATA%\Kyora\merida.json`.

### 5.12 Asistente de IA local (`kyora/ai/`, sin conectar al escritorio principal)

- `client.py`: habla con **Ollama** (`http://127.0.0.1:11434`), comprueba que está listo y entrega la respuesta a trozos. Modelo `qwen3.5:4b`, contexto de 8 192 tokens, respuesta reservada de 2 048.
- `prompts.py`: quién es la asistente y cómo se pide cada tarea.
- `documents.py`: lee archivos adjuntos (recortados a un 65 % del contexto) y guarda respuestas como Word o Markdown.
- `service.py`: historial, archivo adjunto, tareas y guardado.
- `kyora/ui/ai_chat.py`: ventana de prueba. Se abre con `python -m kyora.ai` o `Scripts\Kyora\probar_ia.bat`.
- **Estado:** funciona como ventana aparte; **aún no está integrada** en el escritorio ni en el buscador (ver §14).

### 5.13 Avatar de la asistente (`kyora/ui/avatar/`, `kyora/core/avatar_*.py`)

Ilustración anime **dibujada enteramente con código** (trazos `M L Q C Z` en `avatar_path.py`; movimiento en `avatar_motion.py`: respiración, parpadeo, mirada, boca y resplandor). Es la **única excepción** a la rúbrica de diseño (§11). Se anima a 12 cuadros por segundo en reposo y se detiene del todo cuando está oculto. Está pendiente de refinar (la memoria del proyecto lo deja para el final, después de la voz).

### 5.14 Ajustes del sistema, widgets y datos de equipo

- **Equipo:** `system/stats.py` (CPU, RAM, disco, batería), `system/weather.py` (clima por IP o ciudad fija), `system/wifi.py` y `system/wlan.py` (redes), `system/bluetooth.py` (estado y encendido), `system/audio.py`, `system/display.py`, `system/wallpaper.py`.
- **Escritorio de Kyora:** `ui/hudscreen.py`, `ui/reactor.py`, `ui/hologram.py`, `ui/hud.py`, `ui/fonts.py`.
- **Buscador:** `ui/search.py`, `ui/search_list.py`, `ui/search_tree.py`.
- **Configuración:** `ui/configpage.py`: secciones de Comandos (por sección o tecla), Ejecutables, Fondos, Rendimiento, Atajos editables (captura de la combinación con validación), Páginas web, Predeterminados (navegador) y Música.

### 5.15 Atajos por defecto (`kyora/config.py`)

Todos con `Ctrl+Shift`, salvo la salida de emergencia y el cierre a mano.

| Atajo | Acción |
|---|---|
| `Ctrl+Shift+Espacio` | Buscador |
| `Ctrl+Shift+T` / `N` / `C` | Tareas (Kanban) / notas / chat |
| `Ctrl+Shift+M` | Música |
| `Ctrl+Shift+W` | Fondos de pantalla |
| `Ctrl+Shift+H` | Escritorio de Kyora al frente |
| `Ctrl+Shift+X` | Apagar, reiniciar o suspender |
| `Ctrl+Shift+F` | Foco a la siguiente ventana |
| `Ctrl+Shift+R` | Reemplazar la ventana con foco |
| `Ctrl+Shift+Flechas` | Mover la ventana a su vecina |
| `Ctrl+Shift+Alt+Flechas` | Orientación / minimizar |
| `Ctrl+Shift+1/2/3` | Ver 1, 2 o 3 ventanas |
| `Ctrl+Shift+E` / `Ctrl+Shift+Alt+E` | Escritorio nuevo / cerrar el actual |
| `Ctrl+Shift+RePág/AvPág` | Escritorio anterior / siguiente |
| `Ctrl+Shift+Q` / `Alt+Ctrl+Shift+X` | Cerrar ventana / cerrar todas |
| `Ctrl+Alt+Q` | Cerrar Kyora (solo con `Alt` izquierdo; `AltGr+Q` escribe `@`) |
| `Ctrl+Alt+Shift+Q` | Salida de emergencia |

El listado completo y actualizado está en `Docs/COMANDOS.md`.

---

## 6. Kyra · la app del móvil (Flutter)

### 6.1 Variantes

| | **KyraAdmin** | **KyraFamily** |
|---|---|---|
| Quién entra | Solo cuentas de administrador (correo y contraseña). Cualquier otra se rechaza. | Miembros de la familia (nombre y contraseña). Las cuentas de administrador se rechazan. |
| Contenido | Todo: inicio, nube, chats privados y supervisión, reloj, contactos, finanzas, contraseñas, usuarios, voz. | Música, chat y ajustes, con diseño cyber-brutalista, 10 temas de color y modo oscuro. |
| Launcher | Sí (puede ser pantalla de inicio). | No. |
| Identificador | `com.kyora.kyora_chat` | `com.kyora.kyora_chat.family` |

La regla se aplica en `lib/ui/auth_gate.dart` según `lib/app_flavor.dart`. **Es una comprobación de la app**: el servidor es quien decide qué datos puede leer cada rol.

### 6.2 Funciones

- **Chat *General* con la PC:** historial, tiempo real, burbujas con hora y estado (*En espera*, enviado, error con *Reintentar*), fotos, archivos hasta 50 MB, mantener pulsado para copiar o borrar.
- **Chats privados 1 a 1** (tablas `dm_*`): cualquier cuenta verificada escribe a otra. "Borrar para mí" y "Vaciar chat" solo ocultan; solo el administrador borra de verdad.
- **Música:** las canciones que la PC envía llegan al teléfono; se guardan solas en la carpeta elegida (MediaStore, `MainActivity.kt`) o con "Guardar todas". Álbumes en cuadrícula, opciones en reactor, velocidad y tono (0,5× a 1,5×).
- **Inicio:** tablero con hora, clima por horas, estado del teléfono y accesos (Wi-Fi, Bluetooth, datos).
- **Calendario:** vistas Semana (por defecto) y Mes, pellizcando para cambiar. Eventos, tareas, recordatorios y hábitos. Realtime.
- **Reloj:** alarmas (suenan con la app cerrada, con permiso de alarmas exactas) y cronómetro con vueltas (sigue contando al salir).
- **Nube:** el Vault (carpeta elegida en Ajustes) se ve dentro de la app; exportar archivos, enviar a alguien, subir a la nube (`<tú>/cloud/`, hasta 50 MB).
- **Finanzas, Mejoras, Contraseñas, Contactos:** mismo estilo plano (cabecera `> TÍTULO`, filas con línea fina).
- **Teclado propio** de Kyra en toda la app (`TextInput.setInputControl`), con acentos y pad numérico.
- **Lectura de notificaciones en voz alta** (KyraAdmin, con la pantalla apagada).

### 6.3 Arquitectura del código (`Family/Kyra/lib/`)

| Carpeta | Contenido |
|---|---|
| `data/` | Contrato con Supabase. Un `*_backend.dart` (la interfaz real) y un `*_store.dart` (local), con `fake_*` para las pruebas. Ej.: `chat_repository.dart`, `chat_backend.dart`, `music_backend.dart`, `task_backend.dart`, `habit_backend.dart`, `password_vault.dart`, `reminder_scheduler.dart`, `alarm_scheduler.dart`. |
| `state/` | Controladores: `chat_controller.dart` (mensajes, bandeja en espera, reintentos, Realtime), `music_controller.dart`, `task_controller.dart`, `cloud_controller.dart`, `passwords_controller.dart`, etc. |
| `ui/` | Pantallas (`home_page.dart`, `chat_page.dart`, `music_page.dart`, `calendar_views.dart`, `login_page.dart`…) y `ui/widgets/` (piezas compartidas: `flat_form.dart`, `kyra_keyboard.dart`, `radial_menu.dart`, `disc_player.dart`…). |
| `models/` | Modelos: `message.dart`, `task.dart`, `track.dart`, `event.dart`, `habit.dart`, `finance.dart`… |
| `util/` | Formatos, agenda, portadas, colores del fondo. |
| `android/…/kotlin/` | `MainActivity.kt` (MediaStore, música) y `KyraNotificationListener.kt` (lectura de notificaciones). |

Las pruebas (`test/`, 69 archivos) usan `fake_backend.dart`, `fake_direct.dart`, `fake_admin.dart`, `fake_nube.dart` y `fake_engine.dart` para no tocar la red; `live_test.dart` es la prueba real contra Supabase y solo corre con `KYORA_LIVE=1`.

### 6.4 Límites conocidos (según su README)

- No guarda canciones con la app cerrada (se ponen al día al abrirla).
- No hay notificaciones con la app cerrada (sin Firebase).
- Los mensajes "en espera" no sobreviven a cerrar la app.
- No hay versión para iPhone.

---

## 7. Merida · la consola web (TypeScript + Vite)

### 7.1 Secciones

| Sección | Qué hace | Tecla |
|---|---|---|
| **Tareas** | Mismo flujo que la PC y el móvil (Pendiente, Haciendo, Revisión, Hecha), con todos los campos y el cronómetro. | `T` |
| **Calendario** | Día, semana y mes; eventos, tareas con entrega, recordatorios (avisan con la pestaña abierta) y hábitos de Kyra. | `K` |
| **Contraseñas** | Bóveda cifrada en el navegador (correo, usuario, contraseña, web, notas), generador, copiado que se borra solo y bloqueo automático. | `P` |
| **Finanzas** | Ingresos y gastos por mes, categorías, resumen y balance. | `F` |
| **Mejoras** | Lista de mejoras pendientes del proyecto (`feature_requests`). Genera un prompt en Markdown listo para pegar en el IDE. | `J` |
| **Música** | Recibidas (reproductor) y **Mis listas de YouTube** (con cookies del navegador). Decide a dónde va cada canción: Yo, un visitante o una carpeta de la PC. | `M` |
| **Nube** | Archivos del servidor (chat y canciones): filtros, miniaturas, abrir, descargar, eliminar. Muestra cuánto ocupa el proyecto frente al plan gratuito y avisa al 80 %. | `N` |
| **Chat** | *General* en tiempo real y pestaña **Familia**: mensajes que caducan a las 24 h y llamadas de voz o vídeo. | `C` |
| **Configuración** | Cuenta, métricas, efectos, atajos editables, avisos, moneda, fondo de pantalla, música y administración (usuarios). | `A` |

**`Ctrl+K`** abre la paleta de comandos (secciones, acciones, tareas, webs, y las contraseñas cuando la bóveda está abierta).

### 7.2 Piezas técnicas

- **`src/data/`:** un módulo por área que habla con Supabase (`tasks.ts`, `events.ts`, `agenda.ts`, `reminders.ts`, `habits.ts`, `vault.ts`, `finance.ts`, `improvements.ts`, `chat.ts`, `family-chat.ts`, `calls.ts`, `webrtc.ts`, `call-controller.ts`, `music.ts`, `users.ts`, `server.ts`, `cloud.ts`…).
- **`src/vault/crypto.ts`:** PBKDF2-SHA-256 (600 000 vueltas) + AES-GCM 256, con el id de la fila como dato asociado y formato `v1.` + base64 (ver D46).
- **`src/ui/`:** shell del mosaico 3×3, paleta de comandos, login, llamadas.
- **`src/styles/`:** un CSS por área (base, tokens, tareas, calendario, nube, chat, familia, configuración…).
- **`src/notify.ts`:** avisos del navegador. **`src/hotkeys.ts`:** atajos editables.
- **Servidor de música:** habla con `kyora/merida/server.py` por `POST /api/action/music.*` y `GET /api/events` (Server-Sent Events).

### 7.3 Portátil (`usb/`)

`npm run build:usb` genera una carpeta lista para copiar a un USB: incluye su propio Node, Python (con el servicio de música) y FFmpeg. **No guarda credenciales**; el script se detiene si encuentra un `.env`, un `chat.env`, un `cookies.txt` o la contraseña dentro de lo copiado. Sin credenciales, la música descarga y reproduce pero no sube a Supabase.

### 7.4 Limitaciones que el propio README admite

- No confirma "Recibido" en la música ni en el chat (lo hacen el móvil y la PC).
- No avisa con la pestaña cerrada (no hay Web Push).
- Lo que se borra (mensajes, archivos de la nube) sale de Supabase sin posibilidad de deshacer.
- Las llamadas no suenan con Merida cerrada y no hay servidor TURN.
- Las tareas se recargan al volver a la pestaña, no en tiempo real.

---

## 8. Backend: Supabase

El backend es un solo proyecto de Supabase. Todo el esquema está en `Server/supabase/schema.sql` (1 960 líneas, idempotente). La documentación de cada endpoint está en `Server/supabase/endpoints.md`.

### 8.1 Tablas

| Grupo | Tablas | Para qué |
|---|---|---|
| Cuentas | `profiles` | Rol (`admin` / `intern`), nombre de usuario, verificación por código, última conexión. Se crea sola con un trigger al registrar un usuario de Auth. |
| Chat PC/móvil | `conversations`, `messages`, `attachments` | Conversaciones (*General*), mensajes (`sender_device`, `status`, `received_at`, borrado suave) y adjuntos en Storage. |
| Música | `music_tracks` | Una fila por canción y destinatario (`recipient_id`, `received_at`). El MP3 se sube una vez. |
| Tareas | `tasks`, `tags`, `task_tags` | Mismas tareas que la PC, móvil y Merida. Sincronización por `updated_at` y `synced_at`. |
| Hábitos | `habits`, `habit_checks` | Hábitos de Kyra. |
| Comandos | `chat_commands` | Accesos rápidos (`/youtube` → URL), editables por el administrador. |
| Calendario | `events`, `reminders` | Eventos y recordatorios. |
| Bóveda | `vault_meta`, `vault_entries` | Solo texto cifrado (ver D46). |
| Finanzas | `finance_categories`, `finance_entries` | Ingresos y gastos. |
| Mejoras | `feature_requests` | Lista de mejoras de Merida y Kyra. |
| Chat familiar | `family_members`, `family_messages`, `family_attachments`, `family_calls`, `family_call_signals` | Grupo familiar con caducidad de 24 h y señalización WebRTC. |
| Chats privados | `dm_threads`, `dm_messages`, `dm_hidden_messages`, `dm_thread_state` | Conversaciones 1 a 1 (ocultar para mí, vaciar, no leídos). |

### 8.2 Funciones (RPC) principales

| Grupo | Funciones |
|---|---|
| Sistema de cuentas | `is_admin`, `handle_new_user`, `my_profile`, `username_available`, `claim_account`, `touch_presence`, `list_presence`, `list_recipients` |
| Chat | `ensure_default_conversation`, `send_message`, `list_messages`, `delete_message`, `confirm_messages_received`, `message_json` |
| Música | `add_music_track`, `list_music_tracks`, `confirm_track_received` |
| Tareas | `sync_guard` (trigger) |
| Chat familiar | `family_send_message`, `family_list_messages`, `family_message_json`, `family_members`, `add_family_member`, `remove_family_member`, `is_family_member` |
| Chats privados | `dm_directory`, `dm_open_thread`, `dm_list_threads`, `dm_list_messages`, `dm_send`, `dm_hide_message`, `dm_clear_thread`, `dm_mark_read`, `dm_admin_threads`, `dm_admin_messages`, `dm_admin_delete_message`, `dm_admin_delete_thread` |
| Estadísticas | `server_stats` (uso del plan gratuito, para la Nube de Merida) |

Convención visible en el esquema: los parámetros de las funciones llevan el prefijo `p_`, y las que devuelven adjuntos o relaciones lo hacen como JSON (`message_json`, `family_message_json`, `dm_thread_json`).

### 8.3 Almacenamiento (Storage)

| Bucket | Visibilidad | Límite | Ruta | Quién sube |
|---|---|---|---|---|
| `chat-files` | Privado | 50 MB por archivo | `<owner_id>/<conversación>/<mensaje>/<archivo>`, `<owner_id>/music/<id>/…`, `<owner_id>/cloud/…` | Solo el administrador (la política lo exige). |
| `family-files` | Privado | — | Adjuntos del chat familiar | Miembros de la familia. |

La primera carpeta de la ruta debe ser el `user.id` del dueño; es lo que comprueba la política.

### 8.4 Edge Functions

| Función | Qué hace | Cómo se protege |
|---|---|---|
| `admin-users` | Crear, cambiar rol, regenerar código y quitar cuentas de visitante. Devuelve el código de 6 dígitos una sola vez. | Exige JWT de un administrador verificado. El código se guarda con hash. Las reglas puras (`rules.ts`) son testables sin red. |
| `cleanup-expired` | Limpieza automática: borra mensajes y canciones confirmados y el chat familiar de más de 24 h, **archivos primero y filas después**. | Cabecera `x-cleanup-secret` (secreto `CLEANUP_SECRET`). Lo llama `pg_cron` cada hora. Nunca borra algo sin `received_at` (salvo el chat familiar). |

### 8.5 Tiempo real

La publicación `supabase_realtime` incluye `messages` y `attachments` en `schema.sql`. Esas dos tablas usan `replica identity full` para que los cambios y borrados traigan la fila completa. Kyra indica que el chat privado (`dm_*`) y los eventos también usan Realtime, pero no lo comprobé en el esquema de esta lectura.

### 8.6 Puesta en marcha (una sola vez)

1. Crear el proyecto en supabase.com (plan gratuito).
2. Ejecutar `schema.sql` completo en el SQL Editor.
3. Crear la cuenta del administrador en Authentication (*Auto Confirm User*) **antes** de que nadie se registre, y volver a ejecutar el esquema: los usuarios que existen pasan a ser administradores.
4. Desplegar las Edge Functions (`admin-users` con verificación de JWT; `cleanup-expired` con `--no-verify-jwt`) y definir `CLEANUP_SECRET`.
5. Programar `pg_cron` con `Server/supabase/cleanup.sql` (sustituir `TU_PROYECTO` y `TU_SECRETO`).
6. Apagar el registro público de Auth.

---

## 9. Datos: dónde vive cada cosa

### 9.1 En el equipo (Windows)

| Ruta | Contenido |
|---|---|
| `%APPDATA%\Kyora\config.json` | Ajustes y atajos. Si la versión es antigua, se renombra a `config.old.json`. |
| `%APPDATA%\Kyora\tasks.db` | Tareas (SQLite). |
| `%APPDATA%\Kyora\chat.sqlite` | Mensajes del chat, incluidos los pendientes de enviar. |
| `%APPDATA%\Kyora\chat.env` | Credenciales del chat (opcional; si existe, gana a `Server/supabase/.env`). |
| `%APPDATA%\Kyora\music.json`, `music_sync.json` | Estado de las descargas y de la sincronización con Supabase. |
| `%APPDATA%\Kyora\cookies.txt` | Cookies de YouTube exportadas (opcional). |
| `%APPDATA%\Kyora\merida.json`, `merida_service.json`, `merida\` | Ajustes, token y estado del servicio de música de Merida. |
| `%APPDATA%\Kyora\kyora.log` | Registro de errores. |
| `%USERPROFILE%\Documentos\Notas Kyora\` | Notas en `.md`. |
| `%USERPROFILE%\Documentos Kyora\` | Documentos generados por la IA. |
| Ruta elegida al primer arranque (nombre por defecto «Segundo Cerebro») | Segundo Cerebro en `.md`. |

### 9.2 En Supabase

Ver §8. Todo lo que se sube queda en la base de datos del proyecto; los archivos grandes (MP3, fotos, documentos) van a Storage.

### 9.3 En el móvil

`SharedPreferences` (ajustes, alarmas, cronómetro), `sqflite` (bandeja de mensajes en espera), carpeta de música elegida (MediaStore) y la carpeta Vault.

### 9.4 En el navegador (Merida)

La sesión se guarda en el propio navegador. El fondo de pantalla es temporal (dura mientras la sesión esté abierta). La bóveda se guarda cifrada en Supabase.

### 9.5 Lo que nunca se versiona

`.env`, `.env.*`, `Server/supabase/.env`, `Family/Kyra/env.json`, `*.apk`, `*.aab`, `.venv/`, `node_modules/`, `dist/`, `usb/runtime/`, `usb/web/`, `usb/app/`, cachés de pruebas y capturas de Playwright.

---

## 10. Seguridad y privacidad

| Riesgo | Medida |
|---|---|
| Acceso a datos de otra cuenta | RLS en todas las tablas; `owner_id = auth.uid()`. |
| Un visitante intenta ser admin | `is_admin()` (`security definer`) y la política de inserción exigen `role = 'admin' and verified`. |
| Registro de desconocidos | Registro público apagado; cuentas solo por `admin-users`. |
| Código de verificación robado | Se guarda su hash; caduca a las 72 h; límite de intentos (`code_attempts`, `code_locked`). |
| Contraseñas en Supabase | Solo texto cifrado en el navegador (PBKDF2 + AES-GCM); sin clave de recuperación. |
| Credenciales en el repositorio | `.env` en `.gitignore`. El `.env` local no se lee en este documento. |
| Servicios locales expuestos | Solo `127.0.0.1` y con token por sesión (música de Merida, proxy de audio). |
| Borrado accidental | Confirmación pulsando dos veces; borrado suave en el chat privado; la PC manda a la Papelera de Windows. |
| Archivos retenidos | Limpieza automática a las 24 h tras confirmación (o sin confirmación en el chat familiar). |
| Privacidad de la IA | Todo en local (Ollama). No sale nada a internet. |
| Datos del usuario en servicios externos | Las peticiones a terceros son las mínimas necesarias (YouTube para la música, Open-Meteo para el clima). |

Observación: el repositorio tiene **`supabase/.temp/linked-project.json` versionado** (ver §15). No contiene la clave, pero sí identifica el proyecto de Supabase; conviene quitarlo del control de versiones.

---

## 11. Diseño visual

Norma completa en `Docs/DISEÑO.md` (rúbrica obligatoria para cualquier cambio de interfaz).

### 11.1 Kyora (PC): HUD sci-fi limpio (26/11/2026)

- **Fondo:** grafito `#08090B` con cuadrícula grande (celdas de 128 px) y puntos muy tenues dentro de cada cuadro.
- **Formas:** esquinas **rectas** (el único redondeo: diales, botones circulares y el contorno de la ventana activa, como en Windows 11).
- **Color:** el **acento sale del fondo de pantalla** (el color que más ocupa la imagen). Los fondos y el texto son fijos (grafito, `#F3F4F6`, atenuado `#9AA1AC`). El acento solo se usa para lo activo, lo elegido y lo que tiene el foco. El rojo (`#FF6B6B`) solo para avisar.
- **Contraste:** 7:1 en el texto y 4,5:1 en lo atenuado.
- **Tipografía:** Space Grotesk 15 px para lo que se lee; IBM Plex Mono 12 px en mayúsculas solo para rótulos, teclas y horas. Las fuentes van dentro del proyecto (licencia OFL).
- **Movimiento:** holograma de Kyra para aparecer (360 ms) y desvanecer rápido (180 ms). La luz de la ventana activa se dibuja una vez, sin animación continua.
- **Medidores:** barras segmentadas, diales con marcas y reloj de esfera. Solo muestran datos reales.

### 11.2 Kyra (móvil)

Estilo HUD sci-fi con toques de *cyber-brutalism* (cuadrícula, filos finos, títulos condensados, etiquetas mono `/01`). El modo visitante (KyraFamily) tiene 10 temas de color y modo oscuro. Las piezas comunes están en `lib/ui/widgets/`.

### 11.3 Merida (web)

Mismo lenguaje HUD (sin nada redondeado, texto con efecto de hacking, holograma). Tokens en `src/styles/tokens.css`.

### 11.4 Excepción: el avatar

Es la única pieza que puede salirse del estilo plano: ilustración anime dibujada con código, con degradados y resplandor. Ver §5.13.

---

## 12. Scripts y puesta en marcha

### 12.1 Scripts de la PC (`Scripts/Kyora/`)

| Script | Para qué |
|---|---|
| `Kyora.vbs` | Abre Kyora sin consola (uso diario). |
| `iniciar_kyora.bat` | Abre Kyora con consola (depurar). `--no-taskbar` no oculta la barra de Windows. |
| `rescate_kyora.bat` | Devuelve ventanas y barra de tareas si Kyora se cerró mal. |
| `cerrar_kyora.bat` | Cierra Kyora a la fuerza y devuelve todo. |
| `actualizar_kyora.bat` | Cierra Kyora, instala dependencias, pasa las pruebas y la abre. Si algo falla, no abre una versión rota. |
| `instalar_inicio.bat` / `quitar_inicio.bat` | Arranque con Windows (tarea programada, sin administrador). Detalle en `ARRANQUE.md`. |
| `probar_chat.bat` | Prueba el chat: inicia sesión, muestra *General* y, con `--send`, manda un mensaje de prueba. |
| `probar_ia.bat` | Abre la ventana de la IA local (necesita Ollama). |

### 12.2 Scripts del móvil (`Scripts/Kyra/`)

| Script | Para qué |
|---|---|
| `preparar_movil.bat` | Crea `Family/Kyra/env.json` (URL y clave pública) y descarga los paquetes de Flutter. |
| `compilar_admin.bat`, `compilar_family.bat`, `compilar_movil.bat` | Generan `KyraAdmin.apk` y `KyraFamily.apk`. |
| `iniciar_movil.bat`, `iniciar_family.bat` | Ejecutan la app en un teléfono por USB. |

### 12.3 Scripts de Merida (`Scripts/Merida/`)

`iniciar_merida.bat`: arranca Merida (`http://127.0.0.1:5180`) y su servicio de música (`:5190`). La primera vez instala paquetes (necesita Node.js).

### 12.4 Requisitos

- **PC:** Windows 10/11 de 64 bits, Python 3.14 (`py -3.14`), FFmpeg (para la música), Ollama (para la IA), Node.js (para Merida).
- **Móvil:** Flutter 3, Java y el SDK de Android (para compilar).
- **Backend:** cuenta de Supabase (plan gratuito).

### 12.5 Reinstalar el entorno de Kyora

```
cd Family\Kyora
py -3.14 -m venv .venv
.venv\Scripts\python.exe -m pip install -r requirements-dev.txt
```

---

## 13. Calidad y pruebas

| Ámbito | Herramienta | Qué hay | Estado |
|---|---|---|---|
| Kyora | pytest + ruff | 54 archivos de prueba en `Family/Kyora/tests/` (wm, tareas, chat, música, notas, IA, avatar, HUD…). Usan `tests/fakes.py` para simular Windows. | **No ejecutadas en esta lectura.** |
| Kyra | flutter test + flutter analyze | 69 archivos en `Family/Kyra/test/`. Pruebas en vivo con `KYORA_LIVE=1`. | **No ejecutadas en esta lectura.** |
| Merida | Vitest + TypeScript | 33 archivos `.test.ts` en `Family/Merida/tests/` (bóveda, tareas, chat, admin, limpieza, paleta…). `npm run typecheck`. | **No ejecutadas en esta lectura.** |
| Backend | Pruebas de reglas puras | `admin-users/rules.ts` y `cleanup-expired/cutoff.ts` están separados para probarlos sin red. | — |

Principio de la casa (de `kyoraBase.md`): cada hito lo prueba Gustavo en su pantalla antes de seguir.

---

## 14. Estado del proyecto y hoja de ruta

### 14.1 Estado del repositorio (28/11/2026)

- **Rama:** `main`. **Último commit:** `a83348a` (17/11/2026, "Refactorizacion visual y agregacion del kyraFamily"). Hay 12 commits en total.
- **Cambios sin confirmar** (según `git status`): 42 archivos modificados, 9 borrados y 27 rutas nuevas sin seguimiento. Son la refactorización de la interfaz de Kyora (`hudscreen`, `reactor`, `hologram`, `hud`, `fonts`, `popcard`, `desknotice`, `windrag`), el **módulo de IA** (`kyora/ai/`, `ui/ai_chat.py`), el **avatar** (`ui/avatar/`, `core/avatar_*.py`) y sus pruebas. **El último commit no refleja el estado real del código.**

### 14.2 Estado por módulo

| Módulo | Estado |
|---|---|
| Gestor de ventanas y escritorios (PC) | Hecho y en uso. |
| Buscador y atajos (PC) | Hecho y en uso. |
| Tareas (PC, Kanban, cronómetro) | Hecho y en uso. Sincronizado con móvil y Merida. |
| Notas (PC) | Hecho y en uso. |
| Explorador de archivos (PC) | Hecho y en uso. |
| Chat PC↔móvil (Supabase) | Hecho y en uso. |
| Música (PC, descarga, streaming, envío al móvil) | Hecho y en uso. |
| Segundo Cerebro | Lógica hecha, **oculto** en la interfaz (decisión de Gustavo). |
| IA local (texto) | Funciona en una ventana aparte. **Sin integrar** en el escritorio ni en el buscador. |
| Avatar | En desarrollo. Pendiente: más fino y femenino, bordes delicados. Orden de Gustavo: después de la voz. |
| Voz (Fase 4) | No iniciada. |
| Reconocimiento de movimiento (Fase 3) | No iniciada. |
| Kyra (móvil) | Hecho en lo principal. Limitaciones en §6.4. |
| Merida (web) | Hecho en lo principal. Limitaciones en §7.4. |
| Limpieza automática (Supabase) | Hecha. Requiere programar `pg_cron` una vez. |

### 14.3 Pendientes que deja la documentación

- Integrar la IA local en el escritorio (ver `kyoraBase.md`, Fase 4/5).
- Voz (orden de Gustavo: después de la IA, antes del avatar final).
- Papelera propia de Kyora (fuera de la Fase 1: hoy se usa la de Windows).
- Emparejar Bluetooth, redes Wi-Fi de empresa (802.1X), Word y Office (fuera de la Fase 1).
- Notificaciones con la app cerrada (Kyra y Merida): hoy requieren Firebase o Web Push, que no se usan.
- Llamadas con servidor TURN (Merida).
- iPhone (Kyra).

---

## 15. Discrepancias y deuda técnica detectadas

Esta sección lista lo que no cuadra entre documentos, código y configuración. **No se han corregido** (solo se han anotado).

| # | Hallazgo | Dónde | Propuesta |
|---|---|---|---|
| 1 | Los atajos documentados cambiaron de `Win+…` a `Ctrl+Shift+…` (26-27/10). `kyoraBase.md` (v1.4) todavía describe `Win+…`. `GUIA_KYORA.md` mezcla ambos (por ejemplo, "Win+C" en la sección de atajos). | `Docs/kyoraBase.md`, `Docs/GUIA_KYORA.md` | Usar `config.py` y `COMANDOS.md` como fuente de verdad; actualizar `kyoraBase.md`. |
| 2 | `GUIA_KYORA.md` menciona la carpeta `mobile\`. La carpeta real es `Family\Kyra\`. | `Docs/GUIA_KYORA.md` (sección de Kyra) | Corregir la ruta. |
| 3 | Versión de Python: `kyoraBase.md` dice 3.12+; el entorno del proyecto usa 3.14. | `Docs/kyoraBase.md` | Actualizar. |
| 4 | `kyoraBase.md` sitúa el Directorio en el panel de arriba (`Win+E`). Según `adiciones.txt` (22/10) ese panel desapareció. | `Docs/kyoraBase.md` | Actualizar al estado real. |
| 5 | `supabase/.temp/linked-project.json` está **versionado** en Git (`git ls-files` lo lista), y `.gitignore` solo ignora `Server/supabase/.temp/`. | raíz del repositorio | Añadir `supabase/.temp/` a `.gitignore` y `git rm --cached`. |
| 6 | Existe también `Server/supabase/functions/supabase/.temp/linked-project.json` (ruta anidada, probablemente un error de la CLI). | `Server/supabase/functions/supabase/` | Revisar y borrar si es residuo. |
| 7 | `Family/Kyra/ENTREGA` está vacío. | `Family/Kyra/ENTREGA` | Borrar o completar. |
| 8 | El último commit no coincide con el estado de trabajo (42 modificados, 9 borrados, 27 nuevos sin seguimiento). | Git | Hacer un commit de la refactorización y del módulo de IA cuando Gustavo lo apruebe. |
| 9 | `Family/Kyora/tools/` y `scripts/Kyora/probar_ia.bat` están sin seguimiento (pruebas manuales de la IA). | repositorio | Decidir si se versionan. |
| 10 | Notas "legacy": `kyoraBase.md` describe la interfaz como PySide6 con un "marco", y hoy el diseño es un HUD con escritorio propio. | `Docs/kyoraBase.md` | Documentar la versión actual en `DISEÑO.md` (ya está allí) y marcar `kyoraBase.md` como histórico. |
| 11 | El Segundo Cerebro está oculto pero su código sigue activo (`brain.*` se registra en el catálogo). | `kyora/brain/`, `app.py` | Está previsto ("no borres su lógica"); documentar que es intencional. |
| 12 | La IA y el avatar no están integrados en la app principal; los tests nuevos (`test_ai*`, `test_avatar*`) están sin seguimiento. | `kyora/ai/`, `tests/` | Integrar o aislar antes del siguiente commit. |
| 13 | La música de YouTube depende de cookies del navegador; con Chrome falla a veces (DPAPI). Existe el respaldo de `cookies.txt`. | `kyora/music/`, `Docs/GUIA_KYORA.md` | Documentado; sin acción inmediata. |
| 14 | Hay dos familias de chat: el chat *General* y el familiar (`family_*`, de Merida), y el chat privado 1 a 1 (`dm_*`, de Kyra). El README de Kyra solo menciona `dm_*` y dice que el chat de grupo de Merida "sigue igual". | `Server/supabase/schema.sql`, READMEs | Documentar en `endpoints.md` cuál de los tres usa cada cliente. |
| 15 | Kyra README dice "41 pruebas"; hoy hay 69 archivos de prueba (el número de pruebas no se contó). | `Family/Kyra/README.md` | Actualizar la cifra al ejecutar `flutter test`. |

---

## 16. Mapa del repositorio

```
kyora/
├── .gitignore                      Secretos, cachés, APKs y binarios fuera de git
├── Docs/                           Documentación del proyecto
│   ├── General-Kyora-Context.md    ← este documento
│   ├── kyoraBase.md                Visión, fases, stack y arquitectura (v1.4, histórico en parte)
│   ├── GUIA_KYORA.md               Guía de uso diario de la PC
│   ├── COMANDOS.md                 Todos los atajos y cómo funciona cada pieza
│   ├── DISEÑO.md                   Rúbrica de diseño (norma obligatoria)
│   └── adiciones.txt               Registro cronológico de cambios pedidos por Gustavo
├── Family/
│   ├── Kyora/                      PC (Python + PySide6)
│   │   ├── kyora/                  Código
│   │   │   ├── app.py              Arranque, unión de todo, catálogo de acciones
│   │   │   ├── config.py           Configuración y atajos por defecto (CONFIG_VERSION 30)
│   │   │   ├── core/               Acciones, layout, animación, atajos, avatar (trazos y movimiento)
│   │   │   ├── wm/                 Gestor de ventanas y escritorios
│   │   │   ├── system/             Windows: audio, wifi, bluetooth, clima, hotkeys, keyproc…
│   │   │   ├── ui/                 Interfaz Qt: buscador, configuración, HUD, explorador, avatar, IA
│   │   │   ├── search/             Índices de apps, archivos y carpetas; páginas web
│   │   │   ├── tasks/              Tareas (SQLite)
│   │   │   ├── notes/              Notas en Markdown
│   │   │   ├── directory/          Operaciones de archivos y papelera
│   │   │   ├── chat/               Chat con Supabase (cola local, Realtime)
│   │   │   ├── music/              Música YouTube: descarga, streaming, sincronización
│   │   │   ├── merida/             Servicio de música para Merida (puerto 5190)
│   │   │   ├── brain/              Segundo Cerebro (oculto)
│   │   │   └── ai/                 IA local con Ollama (sin integrar)
│   │   ├── tests/                  54 archivos pytest
│   │   ├── tools/                  Scripts manuales para probar la IA
│   │   ├── requirements.txt        Dependencias de ejecución
│   │   ├── requirements-dev.txt    + pruebas y estilo
│   │   └── pytest.ini
│   ├── Kyra/                       Móvil (Flutter)
│   │   ├── lib/                    data/, state/, ui/, models/, util/, app_flavor.dart
│   │   ├── android/                Gradle, MainActivity.kt, KyraNotificationListener.kt
│   │   ├── test/                   69 archivos de prueba
│   │   ├── assets/fonts/           Fuentes
│   │   ├── pubspec.yaml            Dependencias y flavors
│   │   └── README.md               Guía de instalación y de uso
│   └── Merida/                     Consola web (TypeScript + Vite)
│       ├── src/                    data/, sections/, ui/, styles/, vault/, main.ts
│       ├── tests/                  35 archivos Vitest
│       ├── scripts/                build-usb.ts, check-live.ts
│       ├── usb/                    Versión portátil (generada)
│       ├── package.json            Scripts y dependencias
│       └── README.md               Guía de uso y de despliegue
├── Server/
│   └── supabase/
│       ├── schema.sql              Esquema completo (idempotente)
│       ├── cleanup.sql             Programación de la limpieza (pg_cron)
│       ├── endpoints.md            Contrato de endpoints (RPC, PostgREST, Storage, Realtime)
│       ├── README.md               Puesta en marcha del backend
│       ├── .env                    Credenciales locales (no versionado)
│       └── functions/
│           ├── admin-users/        Crear y gestionar cuentas (rules.ts + index.ts)
│           └── cleanup-expired/    Limpieza de 24 h (cutoff.ts + index.ts)
├── scripts/
│   ├── LEEME.md                    Explicación de cada script
│   ├── Kyora/                      Arranque, cierre, rescate, actualización, pruebas, IA
│   ├── Kyra/                       Compilación y ejecución del móvil
│   └── Merida/                     Arranque de Merida
├── supabase/.temp/                 (residuo versionado, ver §15)
└── globalAssets/                   Fuentes (Outfit, Space Grotesk) e imágenes de marca
```

---

## 17. Glosario

| Término | Significado |
|---|---|
| **Kyora** | La aplicación de escritorio para Windows (Python + Qt). |
| **Kyra** | La app Android (Flutter). Variantes: KyraAdmin y KyraFamily. |
| **Merida** | La consola web local (TypeScript + Vite). |
| **Administrador (`admin`)** | Gustavo. Única cuenta que escribe en el chat, sube música y crea cuentas. |
| **Visitante / pasante (`intern`)** | Cuenta de la familia. Recibe música y puede chatear en privado. |
| **Acción** | Función con nombre (`modulo.accion`) del catálogo de Kyora. Todas las interfaces la invocan igual. |
| **Mosaico** | Disposición de hasta 3 ventanas visibles por escritorio; el resto espera. |
| **En espera** | Ventana o mensaje que aún no se ha mostrado o enviado, en la cola local. |
| **Escritorio de Kyora** | El fondo de pantalla oscurecido con el reactor, que sustituye al escritorio de Windows. |
| **Reactor** | Anillo central del escritorio de Kyora (hora, apps y escritorios). |
| **HUD** | Estilo visual de consola sci-fi (líneas finas, rótulos técnicos, un solo acento). |
| **Holograma** | Efecto de aparición de Kyra y Kyora: parpadeo y franjas antes de quedar nítido. |
| **Acento** | Color de Kyora sacado del fondo de pantalla. |
| **RLS** | *Row Level Security*: seguridad por fila de Postgres que impide ver las filas de otro. |
| **RPC** | Función de base de datos que se llama desde la app (`POST /rest/v1/rpc/…`). |
| **Realtime** | Canal WebSocket de Supabase que avisa de cambios en tiempo real. |
| **Bucket** | Carpeta de archivos en Supabase Storage (`chat-files`, `family-files`). |
| **Edge Function** | Función serverless de Supabase (Deno). |
| **Ollama** | Programa que ejecuta modelos de IA en el propio equipo. |
| **Soma / Núcleo / Sinapsis / Axón** | Términos del Segundo Cerebro: índice de una neurona, índice de una dendrita, enlace entre notas y nota derivada. |
| **Corteza / Dendrita / Neurona** | Niveles del Segundo Cerebro: área, rama y nota principal. |
| **Impulso** | Idea rápida guardada como nota. |
| **Mejora** | Entrada de la lista de mejoras (`feature_requests`) que se trabaja desde Merida o Kyra. |
| **Vault (Kyra)** | Carpeta de almacenamiento del teléfono elegida por el usuario. Distinto de la bóveda de contraseñas. |
| **Bóveda** | Almacén cifrado de contraseñas (Merida y Kyra). |
