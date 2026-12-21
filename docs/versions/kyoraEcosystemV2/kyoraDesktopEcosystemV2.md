# kyoraDesktopEcosystemV2 · Funciones del escritorio (versión 2)

> Versión 2 del ecosistema · Base: rama `main`, commit `18e9a35`. Incluye todo lo que hay en `main` desde la V1 (`61d4526`).
> Carpeta del código: `platform/desktop/` (minúscula, tras el renombrado del 21/12/2026).
> Solo cuenta lo aprobado y subido a `main`. Lo que cambió entre V1 y V2 está en [kyoraEcosystemLogV2.md](kyoraEcosystemLogV2.md).
> Escrito para: Gustavo y quien mantenga el proyecto después. Cada módulo describe sus funciones, los atributos que reciben y el nombre de la acción con la que se invocan.

## Índice

- [Parte 1 · Explicación general](#parte-1--explicación-general)
  - [1. Núcleo de acciones: el panel de botones de Kyora](#1-núcleo-de-acciones-el-panel-de-botones-de-kyora)
  - [2. Gestor de ventanas: el orden de tus ventanas](#2-gestor-de-ventanas-el-orden-de-tus-ventanas)
  - [3. Windows y sistema: lo que controlas desde Kyora](#3-windows-y-sistema-lo-que-controlas-desde-kyora)
  - [4. Buscador: encontrar cualquier cosa](#4-buscador-encontrar-cualquier-cosa)
  - [5. Explorador de archivos y Server: tus carpetas y el servidor](#5-explorador-de-archivos-y-server-tus-carpetas-y-el-servidor)
  - [6. Chat y Server: mensajes entre la PC y el móvil](#6-chat-y-server-mensajes-entre-la-pc-y-el-móvil)
  - [7. Puente con Claude Code y proyectos](#7-puente-con-claude-code-y-proyectos)
  - [8. Música: listas de YouTube](#8-música-listas-de-youtube)
  - [9. Notas: textos con formato](#9-notas-textos-con-formato)
  - [10. Control por Wi-Fi y del escritorio](#10-control-por-wi-fi-y-del-escritorio)
  - [11. Configuración: elegir cómo funciona Kyora](#11-configuración-elegir-cómo-funciona-kyora)
  - [12. Escritorio de una pantalla: todo en un solo lugar](#12-escritorio-de-una-pantalla-todo-en-un-solo-lugar)
  - [13. Familia en la PC: hablar con tu familia desde el escritorio](#13-familia-en-la-pc-hablar-con-tu-familia-desde-el-escritorio)
  - [14. Interfaz general: cómo se ve Kyora](#14-interfaz-general-cómo-se-ve-kyora)
  - [15. Ciclo de la aplicación: arrancar y salir](#15-ciclo-de-la-aplicación-arrancar-y-salir)
- [Parte 2 · Parte técnica](#parte-2--parte-técnica)
- [Cómo leer este documento](#cómo-leer-este-documento)
- [Módulo 1 · Núcleo de acciones (`core/`)](#módulo-1--núcleo-de-acciones-core)
- [Módulo 2 · Gestor de ventanas y escritorios (`wm/`)](#módulo-2--gestor-de-ventanas-y-escritorios-wm)
- [Módulo 3 · Windows y sistema (`system/`)](#módulo-3--windows-y-sistema-system)
- [Módulo 4 · Buscador unificado (`search/` y `ui/search*.py`)](#módulo-4--buscador-unificado-search-y-uisearchpy)
- [Módulo 5 · Explorador de archivos y Server (`directory/`, `ui/explorer/`, `ui/files_panel.py`)](#módulo-5--explorador-de-archivos-y-server-directory-uiexplorer-uifiles_panelpy)
- [Módulo 6 · Chat y Server (`chat/`)](#módulo-6--chat-y-server-chat)
- [Módulo 7 · Puente con Claude Code y proyectos (`chat/puente.py`, `chat/projects.py`, `chat/hooksSetup.py`, `chat/claudeNotify.py`)](#módulo-7--puente-con-claude-code-y-proyectos-chatpuentepy-chatprojectspy-chathookssetuppy-chatclaudenotifypy)
- [Módulo 8 · Música (`music/`, `ui/musicPanel.py`, `ui/musicpage.py`, `ui/musicpill.py`)](#módulo-8--música-music-uimusicpanelpy-uimusicpagepy-uimusicpillpy)
- [Módulo 9 · Notas (`notes/`, `ui/notes.py`)](#módulo-9--notas-notes-uinotespy)
- [Módulo 10 · Control por Wi-Fi y del escritorio (`control/`)](#módulo-10--control-por-wi-fi-y-del-escritorio-control)
- [Módulo 11 · Configuración (`config.py`, `ui/configpage.py`, `ui/deskOptions.py`)](#módulo-11--configuración-configpy-uiconfigpagepy-uideskoptionspy)
- [Módulo 12 · Escritorio de una pantalla (nuevo en V2)](#módulo-12--escritorio-de-una-pantalla-nuevo-en-v2)
- [Módulo 13 · Familia en la PC (nuevo en V2)](#módulo-13--familia-en-la-pc-nuevo-en-v2)
- [Módulo 14 · Interfaz general (`ui/`)](#módulo-14--interfaz-general-ui)
- [Módulo 15 · Ciclo de la aplicación (`app.py`, `__main__.py`)](#módulo-15--ciclo-de-la-aplicación-apppy-__main__py)
- [Pruebas](#pruebas)
- [Lo que queda fuera de esta versión](#lo-que-queda-fuera-de-esta-versión)

## Parte 1 · Explicación general

Esta parte explica, sin tecnicismos, qué hace cada pieza del escritorio de Kyora en la versión 2. La parte técnica viene después.

### 1. Núcleo de acciones: el panel de botones de Kyora
Cada función de Kyora tiene un nombre y se llama igual desde el escritorio, los atajos y el móvil. En esta versión puedes elegir qué secciones están encendidas desde Configuración, en lugar de la torre de niveles que había antes. Los atajos de teclado y los comandos viven aquí.

### 2. Gestor de ventanas: el orden de tus ventanas
Acomoda ventanas en mosaico, hasta tres por escritorio, y permite colocar una ventana en un lugar exacto de la pantalla. Puedes crear y cambiar escritorios virtuales y cambiar de ventana con vista previa.

### 3. Windows y sistema: lo que controlas desde Kyora
Volumen, Bluetooth, Wi-Fi, brillo, estadísticas del equipo, clima, fondo de pantalla, abrir programas y partes de Windows como tareas o unidades, y apagar, reiniciar o suspender.

### 4. Buscador: encontrar cualquier cosa
Busca en ventanas, apps, carpetas, archivos y páginas web. Los prefijos `<`, `/` y `@` limitan la búsqueda.

### 5. Explorador de archivos y Server: tus carpetas y el servidor
Navegas, creas, renombras, mueves y duplicas archivos, y todo lo que borras pasa por la papelera. El panel del Server, que se abre con `Ctrl+Shift+C`, muestra lo que tienes guardado para el móvil; doble clic abre un archivo.

### 6. Chat y Server: mensajes entre la PC y el móvil
Mandas mensajes y archivos, reintentas los que fallaron y revisas el historial. Ves qué dispositivos están conectados.

### 7. Puente con Claude Code y proyectos
Cada proyecto de Claude es una carpeta de tu repositorio. Desde el móvil mandas peticiones y la PC las ejecuta, y Kyora te avisa de los permisos que Claude pida.

### 8. Música: listas de YouTube
Buscas listas, descargas canciones, las mandas al móvil y las reproduces. En la pantalla principal, la columna derecha muestra las listas y lo que suena.

### 9. Notas: textos con formato
Crear, guardar y borrar notas, con negrita, cursiva, listas y títulos.

### 10. Control por Wi-Fi y del escritorio
El móvil manda órdenes a la PC de forma segura. Kyora ahora entiende qué ventana tienes enfocada, y si es un navegador o una app concreta, muestra atajos adecuados a esa app. Las televisiones también aparecen en la cuadrícula del control, y puedes presentar tu pantalla en una tele.

### 11. Configuración: elegir cómo funciona Kyora
Opciones generales, atajos, navegador predeterminado y el área Escritorio, donde eliges las secciones encendidas y las apps que aparecen en la pantalla principal.

### 12. Escritorio de una pantalla: todo en un solo lugar
Ya no hay niveles ni torres. Todo está en una pantalla: a la izquierda, la fecha, accesos rápidos, el Server y las carpetas; en el centro, un reactor con un holograma que cambia según lo que estés viendo (imágenes, audio, documentos, música o familia); a la derecha, la música y el chat familiar. El fondo de pantalla se ve oscurecido con un efecto de onda suave.

### 13. Familia en la PC: hablar con tu familia desde el escritorio
Ves a cada persona con sus mensajes sin leer, les escribes, les mandas archivos de hasta 25 MB y abres el mapa para ver dónde están quienes comparten su ubicación. Un mensaje se marca como leído solo cuando el escritorio está a la vista.

### 14. Interfaz general: cómo se ve Kyora
La pantalla principal, los colores, el estilo de holograma, el efecto de vidrio y los íconos.

### 15. Ciclo de la aplicación: arrancar y salir
Se abre, se cierra y se reinicia. Tiene salida limpia y salida de emergencia, y un modo de rescate que devuelve la pantalla si algo se queda raro.

## Parte 2 · Parte técnica

## Cómo leer este documento

- **Módulo:** carpeta de `kyora/` que agrupa una responsabilidad.
- **Función:** algo que el módulo hace para el usuario o para otra parte del ecosistema.
- **Acción:** nombre con el que la función se registra en el núcleo (`core/actions.py`). Toda acción devuelve `{ok: true, data}` o `{ok: false, error: {code, message}}`. Los códigos son `unknown_action`, `section_off`, `bad_payload` e `internal`.
- **Atributos:** datos que la función recibe. Solo se listan los confirmados en el código de `main`.
- **Nuevo en V2:** marca las funciones que no existían en la V1.

---

## Módulo 1 · Núcleo de acciones (`core/`)

Archivos: `core/actions.py`, `core/chords.py`, `core/commands.py`, `core/layout.py`, `core/ring.py`, `core/animation.py`, `core/mdfile.py`, `core/calendar_grid.py`, `core/winkey.py`, `core/hotkey_edit.py`, `core/sections.py` (nuevo).

### Función 1.1 · Registrar una acción
- **Qué hace:** da un nombre único a una función para que el resto del programa, los atajos y el control del móvil la llamen igual.
- **Atributos:** nombre (`"modulo.funcion"`), función a ejecutar, marca de «destructiva».

### Función 1.2 · Compuerta de secciones
- **Qué hace:** si una sección está apagada en Configuración, sus acciones responden `section_off` sin ejecutarse.
- **Atributos:** sección de la acción, estado encendido o apagado.

### Función 1.3 · Secciones encendidas o apagadas (nuevo en V2)
- **Acciones:** `config.sections`, `config.set_section`.
- **Qué hace:** lista las secciones y cambia su estado. Lo que estaba en la torre de niveles pasa a estos interruptores.
- **Atributos:** nombre de la sección, activa o no.

### Función 1.4 · Atajos de teclado
- **Qué hace:** convierte combinaciones como `Ctrl+Shift+…` en acciones. La tecla Windows queda bloqueada.
- **Atributos:** combinación, acción, ámbito (global o de una ventana).
- **Archivos:** `core/chords.py`, `core/winkey.py`, `system/hotkeys.py`, `system/keyproc.py` (gancho de teclado en proceso aparte).

### Función 1.5 · Editar atajos
- **Acciones:** `config.set_hotkeys`, `config.reset_hotkeys`.
- **Atributos:** lista de combinaciones y acción asociada.

### Función 1.6 · Comandos de la aplicación
- **Qué hace:** lista de comandos que aparecen en el buscador y en el control del móvil (`core/commands.py`).

### Función 1.7 · Notas en Markdown
- **Qué hace:** lee y escribe un archivo `.md` por nota (`core/mdfile.py`).

---

## Módulo 2 · Gestor de ventanas y escritorios (`wm/`)

Archivos: `wm/manager.py`, `system/win32.py`, `system/snap.py`, `ui/switcher.py`.

### Función 2.1 · Enfocar una ventana
- **Acciones:** `wm.focus`, `wm.focus_next`, `wm.activate`, `wm.refocus`.
- **Atributos:** identificador de ventana, sentido (siguiente o anterior).

### Función 2.2 · Maximizar, minimizar y cerrar
- **Acciones:** `wm.maximize`, `wm.minimize`, `wm.minimize_window`, `wm.close`, `wm.close_window`, `wm.close_all`.
- **Atributos:** identificador de ventana (opcional; si falta, la ventana activa).

### Función 2.3 · Colocar ventanas en mosaico
- **Qué hace:** máximo 3 ventanas por escritorio. Usa `SetWindowPos` y DWM.
- **Acciones:** `wm.move_window`, `wm.place_window`, `wm.place_rect` (nuevo en V2).
- **Atributos:** ventana, zona destino (mitad, tercio o esquina). `wm.place_rect` recibe un rectángulo exacto.

### Función 2.4 · Escritorios virtuales
- **Acciones:** `desktop.create`, `desktop.rename`, `desktop.switch`, `desktop.step`, `desktop.close`, `desktop.close_current`, `desktop.overview_hide`, `wm.send_to_desktop`.
- **Atributos:** nombre del escritorio, índice o sentido, ventana a mover.

### Función 2.5 · Cambiar de ventana con vista previa
- **Acciones:** `switcher.toggle`, `switcher.pick`.
- **Atributos:** elección dentro de la lista de ventanas abiertas.

---

## Módulo 3 · Windows y sistema (`system/`)

Archivos: `system/audio.py`, `system/bluetooth.py`, `system/wifi.py`, `system/wlan.py`, `system/display.py`, `system/stats.py`, `system/weather.py`, `system/wallpaper.py`, `system/launch.py`, `system/shell.py`, `system/browsers.py`, `system/events.py`.

### Función 3.1 · Volumen
- **Acción:** `audio.set`.
- **Atributos:** nivel (0 a 100) o silencio.

### Función 3.2 · Bluetooth
- **Acciones:** `bluetooth.status`, `bluetooth.set`.
- **Atributos:** estado deseado (encendido o apagado).

### Función 3.3 · Wi-Fi
- **Acciones:** `wifi.networks`, `wifi.connect`, `wifi.disconnect`.
- **Atributos:** red (nombre), contraseña si la red la pide.

### Función 3.4 · Brillo
- **Acción:** `display.set_brightness`.
- **Atributos:** nivel de brillo.

### Función 3.5 · Estadísticas del equipo
- **Acción:** `system.stats`.
- **Datos que devuelve:** uso de CPU y memoria, disco, batería, tiempo encendido, equipo y procesos principales (`system/stats.py`).

### Función 3.6 · Clima
- **Qué hace:** consulta Open-Meteo con la ubicación aproximada por IP (`system/weather.py`).

### Función 3.7 · Fondo de pantalla
- **Acciones:** `wallpaper.set`, `wallpaper.mode`.
- **Atributos:** ruta de imagen, modo de ajuste. El fondo se usa también como base del escritorio (ver Módulo 12).

### Función 3.8 · Abrir programas y scripts
- **Acciones:** `app.run_script`, `search.launch`, `system.open` (nuevo en V2).
- **Atributos:** ruta del programa o script, argumentos. `system.open` abre una parte de Windows (tareas, unidades o fotos).

### Función 3.9 · Energía
- **Acciones:** `power.menu`, `system.shutdown`, `system.restart`, `system.sleep`, `app.restart`.
- **Atributos:** ninguno, salvo confirmación en el menú.

---

## Módulo 4 · Buscador unificado (`search/` y `ui/search*.py`)

Archivos: `search/apps.py`, `search/folders.py`, `search/files_index.py`, `search/text.py`, `search/web.py`, `ui/search.py`, `ui/search_list.py`, `ui/search_tree.py`.

### Función 4.1 · Buscar
- **Acciones:** `search.query`, `search.open`, `search.close`, `search.toggle`, `search.open_mode`.
- **Atributos:** texto, modo (prefijo `<` apps, `/` carpetas, `@` archivos, o sin prefijo para todo).
- **Resultado:** lista con ventanas, páginas web, apps, carpetas y archivos.

### Función 4.2 · Abrir un resultado
- **Acción:** `search.launch`.
- **Atributos:** tipo de resultado y ruta o identificador.

---

## Módulo 5 · Explorador de archivos y Server (`directory/`, `ui/explorer/`, `ui/files_panel.py`)

Archivos: `directory/service.py`, `directory/ops.py`, `directory/places.py`, `directory/search.py`, `directory/selection.py`, `directory/undo.py`, `ui/explorer/*`.

### Función 5.1 · Listar carpetas y unidades
- **Acciones:** `files.roots`, `files.children`, `directory.places`, `directory.prefs`, `directory.set_prefs`.
- **Atributos:** ruta, preferencias de vista.

### Función 5.2 · Anclar carpetas
- **Acciones:** `directory.pin`, `directory.unpin`.
- **Atributos:** ruta de la carpeta.

### Función 5.3 · Crear, renombrar y duplicar
- **Acciones:** `directory.create_folder`, `directory.create_file`, `directory.rename`, `directory.duplicate`.
- **Atributos:** ruta padre, nombre nuevo.

### Función 5.4 · Mover y enviar a la papelera
- **Acciones:** `directory.transfer`, `directory.recycle`.
- **Atributos:** lista de rutas, carpeta destino (para mover).
- **Regla:** nada se borra de forma definitiva sin pasar por la papelera.

### Función 5.5 · Deshacer
- **Acción:** `directory.undo`.
- **Atributos:** ninguno; deshace la última operación registrada.

### Función 5.6 · Abrir
- **Acciones:** `directory.open`, `directory.open_with`, `directory.resolve`.
- **Atributos:** ruta, programa para abrirla (en «abrir con»).

### Función 5.7 · Buscar en carpetas
- **Acciones:** `directory.search`, `directory.stop_search`, `directory.cancel`.
- **Atributos:** carpeta raíz, texto a buscar.

### Función 5.8 · Panel del Server en el escritorio
- **Acción:** `server.toggle` (`Ctrl+Shift+C`).
- **Qué hace:** muestra el espacio, las carpetas y los archivos del servidor. Un doble clic abre el archivo.
- **Atributos:** categoría (imágenes, audio, vídeo, documentos), archivo seleccionado.

---

## Módulo 6 · Chat y Server (`chat/`)

Archivos: `chat/service.py`, `chat/client.py`, `chat/realtime.py`, `chat/store.py`, `chat/categories.py`, `chat/env.py`, `chat/check.py`, `chat/mobileEnv.py`, `chat/claudeNotify.py`, `chat/hooksSetup.py`.

### Función 6.1 · Enviar un mensaje o archivo
- **Acción:** `chat.send`.
- **Atributos:** texto o archivo, destinatario. El dispositivo crea el UUID del mensaje, así que reintentar no lo duplica.
- **Estados:** `pending` (guardado en la cola local) y `sent` (confirmado por Supabase).

### Función 6.2 · Reintentar y borrar
- **Acciones:** `chat.retry`, `chat.delete`, `chat.remove_cloud`, `chat.clean`.
- **Atributos:** identificador del mensaje.

### Función 6.3 · Historial
- **Acciones:** `chat.history`, `chat.older`, `chat.reload`, `chat.refresh`.
- **Atributos:** cantidad de mensajes, mensaje de referencia para cargar más antiguos.

### Función 6.4 · Archivos del chat
- **Acciones:** `chat.fetch_attachment`, `chat.reveal`, `chat.open_folder`.
- **Atributos:** identificador del archivo; el archivo se descarga la primera vez.

### Función 6.5 · Dispositivos conectados
- **Acción:** `chat.devices`.
- **Datos:** estado de cada dispositivo. Latido cada 30 s; «en línea» si el último latido tiene menos de 90 s y no hubo despedida.

### Función 6.6 · Categorías del Server
- **Qué hace:** agrupa los archivos por tipo (`chat/categories.py`).

---

## Módulo 7 · Puente con Claude Code y proyectos (`chat/puente.py`, `chat/projects.py`, `chat/hooksSetup.py`, `chat/claudeNotify.py`)

### Función 7.1 · Recibir peticiones del móvil
- **Qué hace:** el móvil deja una fila en Supabase; la PC la recoge y la ejecuta en Claude Code.
- **Atributos:** texto de la petición, proyecto, estado.

### Función 7.2 · Proyectos de Claude (nuevo en V2)
- **Acción:** `claude.projects`.
- **Qué hace:** lista los proyectos (carpetas del repositorio) y su sesión. Un chat por proyecto.
- **Atributos:** ruta del proyecto, nombre, sesión activa.

### Función 7.3 · Responder a Claude Code
- **Qué hace:** hilo de reanudación con `claude -p --resume`.
- **Atributos:** identificador de sesión.

### Función 7.4 · Avisos de Claude Code
- **Hooks:** `Stop`, `PermissionRequest`, `SessionStart`, `UserPromptSubmit`, `SessionEnd`.
- **Qué hace:** los instala y los avisa en la PC (`chat/hooksSetup.py`, `chat/claudeNotify.py`).

---

## Módulo 8 · Música (`music/`, `ui/musicPanel.py`, `ui/musicpage.py`, `ui/musicpill.py`)

Archivos: `music/service.py`, `music/ytdlp.py`, `music/sync.py`, `music/proxy.py`.

### Función 8.1 · Listas de YouTube
- **Acciones:** `music.playlists`, `music.songs`.
- **Atributos:** dirección de la lista.

### Función 8.2 · Descargar canciones
- **Acciones:** `music.download`, `music.cancel`, `music.install_ffmpeg`.
- **Atributos:** lista de canciones, carpeta de destino.
- **Herramientas:** yt-dlp y FFmpeg. `music.install_ffmpeg` lo instala si falta.

### Función 8.3 · Transmitir una canción
- **Acción:** `music.stream`.
- **Atributos:** identificador de la canción.

### Función 8.4 · Enviar al móvil
- **Acción:** `music.recipients`.
- **Atributos:** destinatario. El MP3 se sube una sola vez; cada canción por destinatario es una fila.

### Función 8.5 · Cookies de YouTube
- **Acción:** `music.save_cookies`.
- **Atributos:** archivo de cookies.

### Función 8.6 · Panel de música en el escritorio (nuevo en V2)
- **Acción:** `music.panel`.
- **Qué hace:** en la columna derecha, las listas de la PC, las canciones de la lista elegida (reproducir o enviar) y los controles de lo que suena (pausa, anterior, siguiente). Recuerda la última lista en `desk.playlist`.

---

## Módulo 9 · Notas (`notes/`, `ui/notes.py`)

Archivos: `notes/service.py`, `notes/store.py`.

### Función 9.1 · Crear, guardar y borrar notas
- **Acciones:** `notes.list`, `notes.create`, `notes.save`, `notes.delete`.
- **Atributos:** título, cuerpo en Markdown, identificador.

### Función 9.2 · Dar formato
- **Qué hace:** barra de formato con negrita, cursiva, tachado, enlace, título, lista y cita.

---

## Módulo 10 · Control por Wi-Fi y del escritorio (`control/`)

Archivos: `control/server.py`, `control/protocol.py`, `control/typing.py`, `control/context.py` (nuevo), `control/uia.py` (nuevo), `control/profiles/` (nuevo: `browser.py`, `shortcuts.py`).

### Función 10.1 · Emparejar y autenticar
- **Qué hace:** WebSocket en el puerto `47821` con reto HMAC-SHA256.
- **Atributos:** clave de emparejamiento, respuesta al reto.

### Función 10.2 · Enviar acciones desde el móvil
- **Qué hace:** el móvil pide acciones de la lista permitida (`DESK_KEYS`); la PC las ejecuta a través del núcleo de acciones.
- **Atributos:** nombre de la acción, datos de la acción.

### Función 10.3 · Escribir texto a distancia
- **Qué hace:** `control/typing.py` envía texto a la ventana activa con SendInput.
- **Atributos:** cadena de texto.

### Función 10.4 · Contexto de la ventana activa (nuevo en V2)
- **Qué hace:** `control/context.py` y `control/uia.py` leen la ventana enfocada con accesibilidad (UI Automation): en un navegador, la página y su barra de direcciones.
- **Atributos:** título de la ventana, programa, dirección de la página.

### Función 10.5 · Atajos por programa (nuevo en V2)
- **Qué hace:** `control/profiles/shortcuts.py` y `control/profiles/browser.py` dan atajos distintos según el programa enfocado.
- **Atributos:** programa, acción del atajo.

### Función 10.6 · Cuadrícula de dispositivos y presentación (nuevo en V2)
- **Qué hace:** la cuadrícula del control del móvil muestra la PC y las televisiones. Presentar usa Transmitir y el espejo.
- **Atributos:** dispositivo, nivel, acción.

---

## Módulo 11 · Configuración (`config.py`, `ui/configpage.py`, `ui/deskOptions.py`)

### Función 11.1 · Opciones generales
- **Acción:** `config.set_option`.
- **Atributos:** clave de la opción, valor.

### Función 11.2 · Atajos web
- **Acción:** `config.set_web_shortcuts`.
- **Atributos:** nombre del atajo, dirección.

### Función 11.3 · Navegador predeterminado
- **Acción:** `config.set_default_browser`.
- **Atributos:** programa del navegador.

### Función 11.4 · Escritorio en Configuración (nuevo en V2)
- **Qué hace:** el área «Escritorio» tiene los interruptores de secciones y las apps destacadas (`apps.featured`, `apps.search`, `apps.feature`, `apps.unfeature`). La búsqueda usa ↑, ↓, Enter y Esc.
- **Atributos:** nombre de la app, destacada o no.

---

## Módulo 12 · Escritorio de una pantalla (nuevo en V2)

Archivos: `ui/deskCore.py`, `ui/deskCorePaint.py`, `ui/deskGrid.py`, `ui/deskSide.py`, `ui/hudPanel.py`, `ui/hudscreen.py`, `ui/hud_backdrop.py`, `ui/holoModels.py`, `ui/holoArt.py`, `ui/hologram.py`, `ui/dither.py`, `ui/glass.py`, `ui/assets/hologram/`.

Sustituye a la torre de cuatro niveles de la versión intermedia: todo vive en una sola pantalla.

### Función 12.1 · Reactor central
- **Qué hace:** dibuja el reactor con sus tres piezas en arco. Sin rellenos negros; con un velo azul tenue al pasar el cursor.
- **Atributos:** tamaño de la pantalla, cursor, estado de cada pieza.

### Función 12.2 · Holograma según lo que se mira
- **Qué hace:** el holograma del centro cambia según lo que está abierto: imágenes, audio, vídeo, documentos, carpetas, música o familia. En reposo muestra la PC (nombre, tiempo encendida, procesos).
- **Atributos:** categoría activa, archivo elegido (si es una foto, se convierte en holograma).

### Función 12.3 · Columna izquierda (`deskSide.py`)
- **Qué hace:** fecha grande con su aro; accesos a Wi-Fi, Bluetooth, volumen (la rueda sube y baja, el clic silencia), Fotos, Notas, Buscar, Configuración y Energía; archivos del Server; carpetas de la PC.
- **Acciones que usa:** `wifi.networks`, `bluetooth.set`, `audio.set`, `search.open`, `config.*`, `power.menu`.

### Función 12.4 · Columna derecha
- **Qué hace:** música arriba (Módulo 8) y familia abajo (Módulo 13).

### Función 12.5 · Rejilla del escritorio (`deskGrid.py`)
- **Qué hace:** calcula el lugar de cada columna y de la ventana del mapa según el tamaño de la pantalla. La escala se limita entre 0,86 y 1,75.
- **Atributos:** ancho y alto de la pantalla.

### Función 12.6 · Fondo y onda (`hud_backdrop.py`)
- **Qué hace:** fondo de pantalla oscurecido y teñido de azul, puntos unidos, anillos concéntricos y una onda lenta cada 12 s, solo con el escritorio a la vista.
- **Atributos:** fondo de pantalla, intensidad de luz.

### Función 12.7 · Modelos holográficos (`holoModels.py`)
- **Qué hace:** diez modelos (imágenes, audio, documentos, etc.) que se dibujan a partir de los datos de cada categoría.

---

## Módulo 13 · Familia en la PC (nuevo en V2)

Archivos: `family/service.py`, `family/tiles.py`, `ui/familyPanel.py`, `ui/familyMap.py`.

### Función 13.1 · Lista de hilos y mensajes
- **Acciones:** `family.refresh`, `family.open`, `family.close`, `family.read`.
- **Qué hace:** muestra cada persona con sus no leídos y su último mensaje. Se marca como leído solo cuando el escritorio está a la vista.
- **Atributos:** persona (miembro), identificador del hilo.
- **Tablas:** `hera_threads` (función), `hera_messages`, `hera_mark_read` (función). Relectura cada 15 s, y Realtime en `realtime:kyora-family`.

### Función 13.2 · Enviar mensaje o archivo
- **Acciones:** `family.send`, `family.file`, `family.retry`.
- **Atributos:** persona, texto (hasta 4000 caracteres), ruta del archivo (hasta 25 MB, bucket `hera-files`).
- **Regla:** el mensaje se crea con un UUID en el dispositivo, así que reintentar no lo duplica.

### Función 13.3 · Mapa de ubicaciones
- **Qué hace:** ventana grande al centro con OpenStreetMap oscurecido; arrastrar y rueda para el zoom; un marcador por persona que comparte.
- **Atributos:** latitud, longitud, precisión (±m), batería, hora de la última ubicación (tabla `locations`).
- **Cuadros:** se guardan en disco (`tiles.py`) y muestran el crédito «© OpenStreetMap».

### Función 13.4 · Aviso de mensajes nuevos
- **Qué hace:** al llegar un mensaje nuevo, el servicio avisa al escritorio para que lo muestre. Es un evento interno; no es una acción que llame el móvil.

---

## Módulo 14 · Interfaz general (`ui/`)

Archivos principales: `ui/app.py`, `ui/hud.py`, `ui/bar.py`, `ui/dock.py`, `ui/gauges.py`, `ui/fonts.py`, `ui/glyphs.py`, `ui/icons.py`, `ui/theme.py`, `ui/accent.py`, `ui/wallpapers.py`, `ui/wallpaper_bg.py`, `ui/wallpaper_mode.py`, `ui/wifi_panel.py`, `ui/powerscreen.py`, `ui/popcard.py`, `ui/desknotice.py`, `ui/desk_info.py`, `ui/doc_excerpt.py`, `ui/server_view.py`, `ui/server_model.py`.

### Función 14.1 · Pantalla principal (HUD)
- **Acción:** `hud.toggle`.
- **Qué hace:** abre o cierra la pantalla principal.

### Función 14.2 · Vista de música
- **Acción:** `page.toggle`.
- **Qué hace:** reproductor y listas dentro de la pantalla principal.

### Función 14.3 · Tema y acento
- **Qué hace:** color de acento tomado del fondo de pantalla; grafito `#08090B`; estilo holograma; vidrio y dithering (`ui/glass.py`, `ui/dither.py`).

### Función 14.4 · Estado general
- **Acción:** `state.get`.
- **Datos:** escritorio actual, ventanas, secciones encendidas y estado de conexión.

---

## Módulo 15 · Ciclo de la aplicación (`app.py`, `__main__.py`)

### Función 15.1 · Arrancar, cerrar y reiniciar
- **Acciones:** `app.quit`, `app.release`, `app.restart`.
- **Seguridad:** cierre limpio con `Ctrl+Alt+Q`; salida de emergencia con `Ctrl+Alt+Shift+Q`; script de rescate que devuelve la barra y las ventanas.

### Función 15.2 · Rescate
- **Qué hace:** `python -m kyora --rescue` devuelve la pantalla y las ventanas si algo quedó raro.

---

## Pruebas

- Carpeta `platform/desktop/tests/` con unos 75 archivos (`pytest`), y calidad con `ruff`.
- Última medición: 668 pruebas en verde (21/12/2026), también después de renombrar las carpetas a minúscula.

## Lo que queda fuera de esta versión

- Cambios que solo existan en ramas que no sean `main`.
- Las ramas `ideas/ia` e `ideas/voz`, archivadas.
