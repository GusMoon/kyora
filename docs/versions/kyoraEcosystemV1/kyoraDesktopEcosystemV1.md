# kyoraDesktopEcosystemV1 · Funciones del escritorio (versión 1)

> Versión 1 del ecosistema · Base: rama `main`, commit `61d4526` («Kyora v1: repositorio completo»).
> Carpeta del código en `main`: `Platform/Desktop/` (en el disco se llamará `platform/desktop/` tras el renombrado).
> Solo cuenta lo aprobado y subido a `main`. HERA y los cambios de la rama `hera` van en la versión 2.
> Escrito para: Gustavo y quien mantenga el proyecto después. Cada módulo describe sus funciones, los atributos que reciben y el nombre de la acción con la que se invocan.

## Índice

- [Parte 1 · Explicación general](#parte-1--explicación-general)
  - [1. Núcleo de acciones: el panel de botones de Kyora](#1-núcleo-de-acciones-el-panel-de-botones-de-kyora)
  - [2. Gestor de ventanas: el orden de tus ventanas](#2-gestor-de-ventanas-el-orden-de-tus-ventanas)
  - [3. Windows y sistema: lo que controlas desde Kyora](#3-windows-y-sistema-lo-que-controlas-desde-kyora)
  - [4. Buscador: encontrar cualquier cosa](#4-buscador-encontrar-cualquier-cosa)
  - [5. Explorador de archivos y Server: tus carpetas y tus archivos compartidos](#5-explorador-de-archivos-y-server-tus-carpetas-y-tus-archivos-compartidos)
  - [6. Chat y Server: mensajes entre la PC y el móvil](#6-chat-y-server-mensajes-entre-la-pc-y-el-móvil)
  - [7. Puente con Claude Code: hablar con Claude desde el móvil](#7-puente-con-claude-code-hablar-con-claude-desde-el-móvil)
  - [8. Música: listas de YouTube en tu PC y tu móvil](#8-música-listas-de-youtube-en-tu-pc-y-tu-móvil)
  - [9. Notas: escribir como en un documento sencillo](#9-notas-escribir-como-en-un-documento-sencillo)
  - [10. Control por Wi-Fi: el móvil maneja la PC](#10-control-por-wi-fi-el-móvil-maneja-la-pc)
  - [11. Configuración: elegir cómo funciona Kyora](#11-configuración-elegir-cómo-funciona-kyora)
  - [12. Interfaz: cómo se ve Kyora](#12-interfaz-cómo-se-ve-kyora)
  - [13. Ciclo de la aplicación: arrancar y salir sin problemas](#13-ciclo-de-la-aplicación-arrancar-y-salir-sin-problemas)
- [Parte 2 · Parte técnica](#parte-2--parte-técnica)
- [Cómo leer este documento](#cómo-leer-este-documento)
- [Módulo 1 · Núcleo de acciones (`core/`)](#módulo-1--núcleo-de-acciones-core)
- [Módulo 2 · Gestor de ventanas y escritorios (`wm/`)](#módulo-2--gestor-de-ventanas-y-escritorios-wm)
- [Módulo 3 · Windows y sistema (`system/`)](#módulo-3--windows-y-sistema-system)
- [Módulo 4 · Buscador unificado (`search/` y `ui/search*.py`)](#módulo-4--buscador-unificado-search-y-uisearchpy)
- [Módulo 5 · Explorador de archivos y Server (`directory/` y `ui/explorer/`)](#módulo-5--explorador-de-archivos-y-server-directory-y-uiexplorer)
- [Módulo 6 · Chat y Server (`chat/`)](#módulo-6--chat-y-server-chat)
- [Módulo 7 · Puente con Claude Code (`chat/puente.py`, `chat/hooks_setup.py`, `chat/claude_notify.py`)](#módulo-7--puente-con-claude-code-chatpuentepy-chathooks_setuppy-chatclaude_notifypy)
- [Módulo 8 · Música (`music/`)](#módulo-8--música-music)
- [Módulo 9 · Notas (`notes/`)](#módulo-9--notas-notes)
- [Módulo 10 · Control por Wi-Fi (`control/`)](#módulo-10--control-por-wi-fi-control)
- [Módulo 11 · Configuración (`config.py` y `ui/configpage.py`)](#módulo-11--configuración-configpy-y-uiconfigpagepy)
- [Módulo 12 · Interfaz (`ui/`)](#módulo-12--interfaz-ui)
- [Módulo 13 · Ciclo de la aplicación (`app.py`, `__main__.py`)](#módulo-13--ciclo-de-la-aplicación-apppy-__main__py)
- [Pruebas](#pruebas)
- [Lo que queda fuera de esta versión](#lo-que-queda-fuera-de-esta-versión)

## Parte 1 · Explicación general

Esta parte explica, sin tecnicismos, qué hace cada pieza del escritorio de Kyora en la versión 1. La parte técnica viene después.

### 1. Núcleo de acciones: el panel de botones de Kyora
Cada cosa que Kyora puede hacer tiene un nombre, como «subir volumen» o «enviar un mensaje». Así el escritorio, los atajos de teclado y el control desde el móvil usan siempre las mismas órdenes. Si apagas una sección en Configuración, sus órdenes dejan de funcionar. También aquí viven los atajos de teclado, los comandos que aparecen en el buscador y la forma de guardar las notas.

### 2. Gestor de ventanas: el orden de tus ventanas
Kyora puede acomodar tus ventanas en mosaico, con hasta tres por escritorio. Puedes crear escritorios virtuales, pasar de uno a otro, cerrar, minimizar o mandar una ventana a otro escritorio. Con la vista previa cambias de ventana sin perder de vista lo que haces.

### 3. Windows y sistema: lo que controlas desde Kyora
Desde Kyora puedes subir o bajar el volumen, encender o apagar el Bluetooth, ver y conectar redes Wi-Fi, cambiar el brillo, ver cuánto procesador y memoria usa la PC, consultar el clima, cambiar el fondo de pantalla, abrir programas y apagar, reiniciar o suspender el equipo.

### 4. Buscador: encontrar cualquier cosa
Escribes y Kyora busca entre ventanas abiertas, apps, carpetas, archivos y páginas web. Si escribes `<` busca solo apps, `/` solo carpetas y `@` solo archivos. Al elegir un resultado, se abre.

### 5. Explorador de archivos y Server: tus carpetas y tus archivos compartidos
Puedes navegar por las carpetas de la PC, crear, renombrar, mover y duplicar archivos, y enviarlos a la papelera. Si te equivocas, deshacer revierte la última acción. El Server es el espacio donde guardas archivos para compartirlos con el móvil.

### 6. Chat y Server: mensajes entre la PC y el móvil
Escribes o mandas un archivo al móvil y Kyora lo guarda primero en su cola local y después lo envía. Si falla la red, se reintenta solo, y no se duplica el mensaje. Puedes ver el historial, abrir archivos recibidos y saber qué dispositivos están conectados.

### 7. Puente con Claude Code: hablar con Claude desde el móvil
Desde el móvil puedes mandar una petición a Claude que trabaja en la PC. La PC la recoge, la ejecuta y responde. Kyora también te avisa cuando Claude Code necesita una respuesta o un permiso.

### 8. Música: listas de YouTube en tu PC y tu móvil
Kyora descarga canciones de listas de YouTube y las guarda como MP3. Puedes enviarlas al móvil, y cada canción se sube una sola vez.

### 9. Notas: escribir como en un documento sencillo
Las notas se guardan como texto con formato (negrita, cursiva, listas, títulos). Cada nota es un archivo aparte, así que se puede abrir en cualquier editor.

### 10. Control por Wi-Fi: el móvil maneja la PC
Desde el móvil puedes mover el cursor, escribir, cambiar de ventana o subir el volumen, siempre que estén en la misma red y el móvil tenga la clave de emparejamiento. Solo se permiten las órdenes de una lista autorizada.

### 11. Configuración: elegir cómo funciona Kyora
Aquí cambias opciones, atajos de teclado, el navegador predeterminado y qué secciones están encendidas.

### 12. Interfaz: cómo se ve Kyora
Es la parte visual: la pantalla principal, los colores (un acento tomado de tu fondo de pantalla), las fuentes y los íconos.

### 13. Ciclo de la aplicación: arrancar y salir sin problemas
Kyora se abre, se cierra y se reinicia desde aquí. Tiene una salida limpia con `Ctrl+Alt+Q` y una salida de emergencia con `Ctrl+Alt+Shift+Q` por si algo se traba. Si la pantalla queda rara, un script de rescate devuelve la barra y las ventanas.

## Parte 2 · Parte técnica

## Cómo leer este documento

- **Módulo:** carpeta de `kyora/` que agrupa una responsabilidad.
- **Función:** algo que el módulo hace para el usuario o para otra parte del ecosistema.
- **Acción:** nombre con el que la función se registra en el núcleo (`core/actions.py`). Toda acción devuelve `{ok: true, data}` o `{ok: false, error: {code, message}}`. Los códigos son `unknown_action`, `section_off`, `bad_payload` e `internal`.
- **Atributos:** datos que la función recibe. Solo se listan los que están confirmados en el código de `main`.

---

## Módulo 1 · Núcleo de acciones (`core/`)

Archivos: `core/actions.py`, `core/chords.py`, `core/commands.py`, `core/layout.py`, `core/ring.py`, `core/animation.py`, `core/mdfile.py`, `core/calendar_grid.py`, `core/winkey.py`, `core/hotkey_edit.py`.

### Función 1.1 · Registrar una acción
- **Qué hace:** da un nombre único a una función para que el resto del programa, los atajos y el control del móvil la llamen igual.
- **Atributos:** nombre (`"modulo.funcion"`), función a ejecutar, marca de «destructiva».
- **Resultado:** `{ok: true, data}` o error con código.

### Función 1.2 · Compuerta de secciones
- **Qué hace:** si una sección está apagada en Configuración, sus acciones responden `section_off` sin ejecutarse.
- **Atributos:** sección de la acción, estado encendido o apagado.

### Función 1.3 · Atajos de teclado
- **Qué hace:** convierte combinaciones como `Ctrl+Shift+…` en acciones. La tecla Windows queda bloqueada.
- **Atributos:** combinación, acción, ámbito (global o de una ventana).
- **Archivos:** `core/chords.py`, `core/winkey.py`, `system/hotkeys.py`, `system/keyproc.py` (gancho de teclado en proceso aparte, para no sufrir retrasos).

### Función 1.4 · Editar atajos
- **Acciones:** `config.set_hotkeys`, `config.reset_hotkeys`.
- **Atributos:** lista de combinaciones y acción asociada.

### Función 1.5 · Comandos de la aplicación
- **Qué hace:** lista de comandos que aparecen en el buscador y en el control del móvil (`core/commands.py`).

### Función 1.6 · Notas en Markdown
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
- **Acciones:** `wm.move_window`, `wm.place_window`.
- **Atributos:** ventana, zona destino (mitad, tercio o esquina).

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
- **Datos que devuelve:** uso de CPU y memoria, disco, batería y tiempo encendido (`system/stats.py`).

### Función 3.6 · Clima
- **Qué hace:** consulta Open-Meteo con la ubicación aproximada por IP (`system/weather.py`).

### Función 3.7 · Fondo de pantalla
- **Acciones:** `wallpaper.set`, `wallpaper.mode`.
- **Atributos:** ruta de imagen, modo de ajuste.

### Función 3.8 · Abrir programas y scripts
- **Acciones:** `app.run_script`, `search.launch`.
- **Atributos:** ruta del programa o script, argumentos.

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

## Módulo 5 · Explorador de archivos y Server (`directory/` y `ui/explorer/`)

Archivos: `directory/service.py`, `directory/ops.py`, `directory/places.py`, `directory/search.py`, `directory/selection.py`, `directory/undo.py`, `ui/files_panel.py`, `ui/explorer/*`.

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
- **Acciones:** `directory.undo`.
- **Atributos:** ninguno; deshace la última operación registrada.

### Función 5.6 · Abrir
- **Acciones:** `directory.open`, `directory.open_with`, `directory.resolve`.
- **Atributos:** ruta, programa para abrirla (en «abrir con»).

### Función 5.7 · Buscar en carpetas
- **Acciones:** `directory.search`, `directory.stop_search`, `directory.cancel`.
- **Atributos:** carpeta raíz, texto a buscar.

---

## Módulo 6 · Chat y Server (`chat/`)

Archivos: `chat/service.py`, `chat/client.py`, `chat/realtime.py`, `chat/store.py`, `chat/categories.py`, `chat/env.py`, `chat/check.py`.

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

## Módulo 7 · Puente con Claude Code (`chat/puente.py`, `chat/hooks_setup.py`, `chat/claude_notify.py`)

### Función 7.1 · Recibir peticiones del móvil
- **Qué hace:** el móvil deja una fila en Supabase; la PC la recoge y la ejecuta en Claude Code.
- **Atributos:** texto de la petición, proyecto, estado.

### Función 7.2 · Responder a Claude Code
- **Qué hace:** hilo de reanudación con `claude -p --resume`.
- **Atributos:** identificador de sesión.

### Función 7.3 · Avisos de Claude Code
- **Hooks:** `Stop`, `PermissionRequest`, `SessionStart`, `UserPromptSubmit`, `SessionEnd`.
- **Qué hace:** los instala y los avisa en la PC (`chat/hooks_setup.py`, `chat/claude_notify.py`).

---

## Módulo 8 · Música (`music/`)

Archivos: `music/service.py`, `music/ytdlp.py`, `music/sync.py`, `music/proxy.py`.

### Función 8.1 · Listas de YouTube
- **Acciones:** `music.playlists`, `music.songs`.
- **Atributos:** dirección de la lista.

### Función 8.2 · Descargar canciones
- **Acciones:** `music.download`, `music.cancel`.
- **Atributos:** lista de canciones, carpeta de destino.
- **Herramientas:** yt-dlp y FFmpeg. Si falta FFmpeg, `music.install_ffmpeg` lo instala.

### Función 8.3 · Transmitir una canción
- **Acción:** `music.stream`.
- **Atributos:** identificador de la canción.

### Función 8.4 · Enviar al móvil
- **Acción:** `music.recipients`.
- **Atributos:** destinatario. El MP3 se sube una sola vez; cada canción por destinatario es una fila.

### Función 8.5 · Cookies de YouTube
- **Acción:** `music.save_cookies`.
- **Atributos:** archivo de cookies.

### Función 8.6 · Panel de música
- **Acción:** `music.panel`.
- **Qué hace:** abre el panel con listas y reproducción.

---

## Módulo 9 · Notas (`notes/`)

Archivos: `notes/service.py`, `notes/store.py`, `ui/notes.py`.

### Función 9.1 · Crear, guardar y borrar notas
- **Acciones:** `notes.list`, `notes.create`, `notes.save`, `notes.delete`.
- **Atributos:** título, cuerpo en Markdown, identificador.

### Función 9.2 · Dar formato
- **Qué hace:** barra de formato con negrita, cursiva, tachado, enlace, título, lista y cita.

---

## Módulo 10 · Control por Wi-Fi (`control/`)

Archivos: `control/server.py`, `control/protocol.py`, `control/typing.py`.

### Función 10.1 · Emparejar y autenticar
- **Qué hace:** WebSocket en el puerto `47821` con reto HMAC-SHA256.
- **Atributos:** clave de emparejamiento, respuesta al reto.

### Función 10.2 · Enviar acciones desde el móvil
- **Qué hace:** el móvil pide acciones de la lista permitida; la PC las ejecuta a través del núcleo de acciones.
- **Atributos:** nombre de la acción, datos de la acción.

### Función 10.3 · Escribir texto a distancia
- **Qué hace:** `control/typing.py` envía texto a la ventana activa con SendInput.
- **Atributos:** cadena de texto.

---

## Módulo 11 · Configuración (`config.py` y `ui/configpage.py`)

### Función 11.1 · Opciones generales
- **Acción:** `config.set_option`.
- **Atributos:** clave de la opción, valor.

### Función 11.2 · Atajos web
- **Acción:** `config.set_web_shortcuts`.
- **Atributos:** nombre del atajo, dirección.

### Función 11.3 · Navegador predeterminado
- **Acción:** `config.set_default_browser`.
- **Atributos:** programa del navegador.

### Función 11.4 · Secciones encendidas o apagadas
- **Qué hace:** cada sección (chat, música, notas, buscador, control, etc.) se enciende o apaga; una sección apagada corta sus acciones con `section_off`.

---

## Módulo 12 · Interfaz (`ui/`)

Archivos principales: `ui/app.py`, `ui/hud.py`, `ui/hudscreen.py`, `ui/hud_backdrop.py`, `ui/wallpapers.py`, `ui/wallpaper_bg.py`, `ui/wallpaper_mode.py`, `ui/musicpage.py`, `ui/musicpill.py`, `ui/server_view.py`, `ui/server_model.py`, `ui/hologram.py`, `ui/desk_scene.py`, `ui/desk_models.py`, `ui/desk_info.py`, `ui/desknotice.py`, `ui/wifi_panel.py`, `ui/powerscreen.py`, `ui/dock.py`, `ui/bar.py`, `ui/gauges.py`, `ui/theme.py`, `ui/fonts.py`, `ui/glyphs.py`, `ui/icons.py`.

### Función 12.1 · Pantalla principal (HUD)
- **Qué hace:** pantalla con el reactor, la fecha, las estadísticas, el clima y los accesos.
- **Acción:** `hud.toggle`.

### Función 12.2 · Pantalla del Server
- **Qué hace:** lista de archivos del Server, con enviar, abrir y borrar.
- **Acción:** `server.toggle`.

### Función 12.3 · Vista de música
- **Qué hace:** reproductor y listas dentro de la pantalla principal.
- **Acciones:** `page.toggle`, `music.panel`.

### Función 12.4 · Tema y acento
- **Qué hace:** color de acento tomado del fondo de pantalla; grafito `#08090B`; estilo holograma (`ui/accent.py`, `ui/theme.py`).

---

## Módulo 13 · Ciclo de la aplicación (`app.py`, `__main__.py`)

### Función 13.1 · Arrancar y cerrar
- **Acciones:** `app.quit`, `app.release`, `app.restart`.
- **Atributos:** ninguno.
- **Seguridad:** cierre limpio con `Ctrl+Alt+Q`; salida de emergencia con `Ctrl+Alt+Shift+Q`; script de rescate que devuelve la barra y las ventanas.

### Función 13.2 · Estado general
- **Acción:** `state.get`.
- **Datos:** escritorio actual, ventanas, secciones encendidas y estado de conexión.

---

## Pruebas

- Carpeta `Platform/Desktop/tests/` con unos 60 archivos (`pytest`), y calidad con `ruff`.
- Módulos con prueba propia: `chat`, `control`, `directory`, `music`, `notes`, `wm`, `search`, `system`, `ui`.

## Lo que queda fuera de esta versión

- HERA y su administración de cuentas (V2).
- Cualquier cambio que solo exista en otras ramas (por ejemplo `desktop-development` o `hera`).
- Tareas, hábitos, finanzas y mejoras en la PC: retirados en `main` (commit `4cc5622`); las cuentas generales quedan congeladas, sin eliminar su código ni sus tablas.
