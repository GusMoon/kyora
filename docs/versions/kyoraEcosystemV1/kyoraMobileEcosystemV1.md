# kyoraMobileEcosystemV1 · Funciones de Kyora Mobile (versión 1)

> Versión 1 del ecosistema · Base: rama `main`, commit `61d4526` («Kyora v1: repositorio completo»).
> Carpeta del código en `main`: `Platform/Mobile/` (en el disco se llamará `platform/mobile/` tras el renombrado). El código está en `lib/` sin subcarpeta `kyora/`; esa separación llega con HERA en la versión 2.
> Solo cuenta lo aprobado y subido a `main`. HERA queda para la versión 2.
> Escrito para: Gustavo y quien mantenga el proyecto después. Cada módulo lista sus funciones, los atributos de sus datos y dónde está el código.

## Índice

- [Parte 1 · Explicación general](#parte-1--explicación-general)
  - [1. Acceso y cuentas: quién entra](#1-acceso-y-cuentas-quién-entra)
  - [2. Inicio y estado: cómo está todo de un vistazo](#2-inicio-y-estado-cómo-está-todo-de-un-vistazo)
  - [3. Chat: escribir a la PC](#3-chat-escribir-a-la-pc)
  - [4. Contactos: tus personas](#4-contactos-tus-personas)
  - [5. Música: tus canciones](#5-música-tus-canciones)
  - [6. Calendario: tu agenda](#6-calendario-tu-agenda)
  - [7. Notas: tus textos](#7-notas-tus-textos)
  - [8. Archivos y Server: tus archivos en dos lados](#8-archivos-y-server-tus-archivos-en-dos-lados)
  - [9. Bóveda de contraseñas: guardar claves con seguridad](#9-bóveda-de-contraseñas-guardar-claves-con-seguridad)
  - [10. Control del escritorio: manejar la PC desde el móvil](#10-control-del-escritorio-manejar-la-pc-desde-el-móvil)
  - [11. Configuración: ajustar la app](#11-configuración-ajustar-la-app)
  - [12. Bloqueo: proteger una app](#12-bloqueo-proteger-una-app)
  - [13. Avisos: lo que Kyora te avisa](#13-avisos-lo-que-kyora-te-avisa)
  - [14. Clima y sistema: el tiempo y tu teléfono](#14-clima-y-sistema-el-tiempo-y-tu-teléfono)
  - [15. Voz: dictar y preguntar la hora](#15-voz-dictar-y-preguntar-la-hora)
  - [16. Utilidades: piezas que usan todas las pantallas](#16-utilidades-piezas-que-usan-todas-las-pantallas)
- [Parte 2 · Parte técnica](#parte-2--parte-técnica)
- [Cómo leer este documento](#cómo-leer-este-documento)
- [Módulo 1 · Acceso y cuentas (`ui/login_page.dart`, `ui/auth_gate.dart`, `data/account_backend.dart`, `data/role_cache.dart`, `state/users_controller.dart`, `ui/users_panel.dart`)](#módulo-1--acceso-y-cuentas-uilogin_pagedart-uiauth_gatedart-dataaccount_backenddart-datarole_cachedart-stateusers_controllerdart-uiusers_paneldart)
- [Módulo 2 · Inicio y estado (`ui/mobile_shell.dart`, `ui/status/reactor_panel.dart`, `ui/status/status_icons.dart`, `ui/home/section_badge.dart`, `ui/widgets/app_backdrop.dart`, `ui/widgets/device_shell.dart`, `state/system_controller.dart`, `state/presence_beat.dart`, `state/server_controller.dart`, `data/system_info.dart`, `data/server_stats.dart`)](#módulo-2--inicio-y-estado-uimobile_shelldart-uistatusreactor_paneldart-uistatusstatus_iconsdart-uihomesection_badgedart-uiwidgetsapp_backdropdart-uiwidgetsdevice_shelldart-statesystem_controllerdart-statepresence_beatdart-stateserver_controllerdart-datasystem_infodart-dataserver_statsdart)
- [Módulo 3 · Chat (`ui/chat/chat_section.dart`, `state/chat_controller.dart`, `data/chat_repository.dart`, `data/chat_backend.dart`, `models/message.dart`)](#módulo-3--chat-uichatchat_sectiondart-statechat_controllerdart-datachat_repositorydart-datachat_backenddart-modelsmessagedart)
- [Módulo 4 · Contactos (`ui/chat/contacts_pane.dart`, `state/contacts_controller.dart`, `data/contacts_store.dart`, `data/contacts_source.dart`, `data/contact_links.dart`)](#módulo-4--contactos-uichatcontacts_panedart-statecontacts_controllerdart-datacontacts_storedart-datacontacts_sourcedart-datacontact_linksdart)
- [Módulo 5 · Música (`ui/music/music_section.dart`, `ui/music/disc_ring.dart`, `ui/music/deck_math.dart`, `ui/music/top_bar_player.dart`, `ui/music_actions.dart`, `ui/album_options.dart`, `ui/cover_picker.dart`, `state/music_controller.dart`, `state/player_controller.dart`, `state/local_music_controller.dart`, `state/cloud_controller.dart`, `data/music_store.dart`, `data/music_backend.dart`, `data/audio_engine.dart`, `data/just_audio_engine.dart`, `data/background_playback.dart`, `data/cover_store.dart`, `data/favorites_store.dart`, `data/duration_cache.dart`, `models/track.dart`, `models/album_entry.dart`)](#módulo-5--música-uimusicmusic_sectiondart-uimusicdisc_ringdart-uimusicdeck_mathdart-uimusictop_bar_playerdart-uimusic_actionsdart-uialbum_optionsdart-uicover_pickerdart-statemusic_controllerdart-stateplayer_controllerdart-statelocal_music_controllerdart-statecloud_controllerdart-datamusic_storedart-datamusic_backenddart-dataaudio_enginedart-datajust_audio_enginedart-databackground_playbackdart-datacover_storedart-datafavorites_storedart-dataduration_cachedart-modelstrackdart-modelsalbum_entrydart)
- [Módulo 6 · Calendario (`ui/calendar/calendar_section.dart`, `ui/calendar/agenda_panes.dart`, `ui/calendar/event_editor.dart`, `state/agenda_controller.dart`, `state/event_controller.dart`, `state/calendar_list_controller.dart`, `data/agenda_store.dart`, `data/event_store.dart`, `data/alarm_scheduler.dart`, `data/calendar_list_store.dart`, `models/event.dart`, `models/agenda.dart`)](#módulo-6--calendario-uicalendarcalendar_sectiondart-uicalendaragenda_panesdart-uicalendarevent_editordart-stateagenda_controllerdart-stateevent_controllerdart-statecalendar_list_controllerdart-dataagenda_storedart-dataevent_storedart-dataalarm_schedulerdart-datacalendar_list_storedart-modelseventdart-modelsagendadart)
- [Módulo 7 · Notas (`ui/notes/notes_section.dart`, `state/notes_controller.dart`, `data/note_store.dart`, `models/note.dart`)](#módulo-7--notas-uinotesnotes_sectiondart-statenotes_controllerdart-datanote_storedart-modelsnotedart)
- [Módulo 8 · Archivos y Server (`ui/server/server_section.dart`, `ui/server/file_navigator.dart`, `ui/server/server_model.dart`, `state/cloud_controller.dart`, `state/server_controller.dart`, `data/cloud_files.dart`, `data/server_stats.dart`, `ui/move_sheet.dart`, `ui/folder_settings.dart`, `ui/image_viewer.dart`)](#módulo-8--archivos-y-server-uiserverserver_sectiondart-uiserverfile_navigatordart-uiserverserver_modeldart-statecloud_controllerdart-stateserver_controllerdart-datacloud_filesdart-dataserver_statsdart-uimove_sheetdart-uifolder_settingsdart-uiimage_viewerdart)
- [Módulo 9 · Bóveda de contraseñas (`ui/passwords_page.dart`, `ui/vault_actions.dart`, `ui/vault_viewers.dart`, `state/passwords_controller.dart`, `state/vault_controller.dart`, `data/password_vault.dart`, `data/vault_source.dart`, `data/fs_vault.dart`)](#módulo-9--bóveda-de-contraseñas-uipasswords_pagedart-uivault_actionsdart-uivault_viewersdart-statepasswords_controllerdart-statevault_controllerdart-datapassword_vaultdart-datavault_sourcedart-datafs_vaultdart)
- [Módulo 10 · Control del escritorio (`ui/control/control_section.dart`, `ui/control/arc_layout.dart`, `ui/control/arc_keyboard.dart`, `ui/control/control_panels.dart`, `state/control_controller.dart`, `data/control_link.dart`, `data/bridge_backend.dart`, `state/bridge_controller.dart`, `state/claude_controller.dart`, `ui/keyboard/kyora_keyboard.dart`, `ui/keyboard/split_keyboard.dart`)](#módulo-10--control-del-escritorio-uicontrolcontrol_sectiondart-uicontrolarc_layoutdart-uicontrolarc_keyboarddart-uicontrolcontrol_panelsdart-statecontrol_controllerdart-datacontrol_linkdart-databridge_backenddart-statebridge_controllerdart-stateclaude_controllerdart-uikeyboardkyora_keyboarddart-uikeyboardsplit_keyboarddart)
- [Módulo 11 · Configuración (`ui/config/config_section.dart`, `ui/config/gestures_panel.dart`, `ui/settings_rows.dart`, `data/gesture_settings.dart`, `data/dock_store.dart`, `state/dock_controller.dart`, `data/app_icons_store.dart`, `state/app_icons_controller.dart`, `ui/apps/app_grid.dart`, `ui/apps/icon_picker.dart`, `ui/widgets/quick_apps.dart`)](#módulo-11--configuración-uiconfigconfig_sectiondart-uiconfiggestures_paneldart-uisettings_rowsdart-datagesture_settingsdart-datadock_storedart-statedock_controllerdart-dataapp_icons_storedart-stateapp_icons_controllerdart-uiappsapp_griddart-uiappsicon_pickerdart-uiwidgetsquick_appsdart)
- [Módulo 12 · Bloqueo (`ui/lock/lock_screen.dart`, `ui/lock/app_lock_settings.dart`, `state/app_lock_controller.dart`, `data/app_lock_store.dart`)](#módulo-12--bloqueo-uilocklock_screendart-uilockapp_lock_settingsdart-stateapp_lock_controllerdart-dataapp_lock_storedart)
- [Módulo 13 · Avisos (`ui/notices/notice_layer.dart`, `state/notice_center.dart`, `data/local_notifier.dart`, `data/phone_notifications.dart`)](#módulo-13--avisos-uinoticesnotice_layerdart-statenotice_centerdart-datalocal_notifierdart-dataphone_notificationsdart)
- [Módulo 14 · Clima y sistema (`state/weather_controller.dart`, `data/weather_service.dart`, `data/weather_store.dart`, `data/system_info.dart`)](#módulo-14--clima-y-sistema-stateweather_controllerdart-dataweather_servicedart-dataweather_storedart-datasystem_infodart)
- [Módulo 15 · Voz (`voice/voice_assistant.dart`, `voice/voice_intent.dart`, `voice/spanish_time.dart`, `ui/voice/voice_button.dart`, `state/dictation.dart`, `data/speech_input.dart`, `data/speaker.dart`)](#módulo-15--voz-voicevoice_assistantdart-voicevoice_intentdart-voicespanish_timedart-uivoicevoice_buttondart-statedictationdart-dataspeech_inputdart-dataspeakerdart)
- [Módulo 16 · Utilidades compartidas (`util/`, `theme.dart`, `config.dart`, `main.dart`)](#módulo-16--utilidades-compartidas-util-themedart-configdart-maindart)
- [Pruebas](#pruebas)
- [Lo que queda fuera de esta versión](#lo-que-queda-fuera-de-esta-versión)

## Parte 1 · Explicación general

Esta parte explica, sin tecnicismos, qué hace cada pieza de Kyora Mobile en la versión 1. La parte técnica viene después.

### 1. Acceso y cuentas: quién entra
Entras con tu usuario y contraseña. Solo el administrador entra a Kyora; la app comprueba que tu cuenta tenga ese rol. Desde aquí también se administran las cuentas de visitante.

### 2. Inicio y estado: cómo está todo de un vistazo
La pantalla principal muestra el reactor, con la PC y el servidor, y pequeños íconos de conexión, batería y espacio libre. Sabes si la PC está encendida y conectada.

### 3. Chat: escribir a la PC
Mandas mensajes y archivos. Si no hay red, el mensaje se guarda y sale cuando vuelva la conexión, sin duplicarse. Llega en tiempo real y puedes abrir el historial.

### 4. Contactos: tus personas
Una lista aparte del chat, con nombres y datos de contacto, que puedes enlazar con una conversación.

### 5. Música: tus canciones
Reproduces las canciones con controles en la pantalla y en la notificación, aunque salgas de la app. Los álbumes se ven en un disco 3D y puedes marcar favoritas.

### 6. Calendario: tu agenda
Creas eventos con título, fecha, hora y color. Puedes ver la agenda deslizando entre días o semanas, y Kyora te avisa a la hora que elijas.

### 7. Notas: tus textos
Las notas se guardan en tu teléfono como «cápsulas» con páginas. Conservas un historial de versiones y puedes subir una nota al servidor.

### 8. Archivos y Server: tus archivos en dos lados
Puedes ver los archivos del teléfono y los del servidor, subirlos, bajarlos, moverlos y abrir fotos o PDF.

### 9. Bóveda de contraseñas: guardar claves con seguridad
Las contraseñas se guardan cifradas con una clave maestra que solo tú conoces. Si la olvidas, no hay forma de recuperarlas.

### 10. Control del escritorio: manejar la PC desde el móvil
Con un teclado curvo y una cuadrícula puedes elegir ventanas, abrir apps, subir el volumen o escribir en la PC. También puedes mandar peticiones a Claude.

### 11. Configuración: ajustar la app
Activas o apagas gestos, cambias las apps del inicio y eliges qué aparece abajo en la pantalla.

### 12. Bloqueo: proteger una app
Puedes pedir una clave antes de abrir la app que elijas.

### 13. Avisos: lo que Kyora te avisa
Los avisos aparecen arriba de la pantalla. Como no hay servicio de notificaciones de Google, con la app cerrada solo llegan los avisos programados.

### 14. Clima y sistema: el tiempo y tu teléfono
Muestra el clima de tu zona y datos del teléfono, como batería y red.

### 15. Voz: dictar y preguntar la hora
Puedes dictar texto y pedir la hora en español.

### 16. Utilidades: piezas que usan todas las pantallas
Dan formato a fechas y tamaños, permiten elegir archivos y ajustan los colores de las carátulas.

## Parte 2 · Parte técnica

## Cómo leer este documento

- **Módulo:** carpeta de `lib/` que agrupa una responsabilidad (`data/`, `models/`, `state/`, `ui/`, `util/`).
- **Función:** algo que la app hace para el usuario.
- **Atributos:** campos de los modelos (`lib/models/`) que la función lee o escribe.
- **Controlador:** clase de `lib/state/` que une la pantalla con los datos.
- **Respaldo:** clase de `lib/data/` que habla con Supabase, el almacenamiento local o el sistema.

---

## Módulo 1 · Acceso y cuentas (`ui/login_page.dart`, `ui/auth_gate.dart`, `data/account_backend.dart`, `data/role_cache.dart`, `state/users_controller.dart`, `ui/users_panel.dart`)

### Función 1.1 · Iniciar sesión
- **Qué hace:** entra con el correo y la contraseña de Supabase Auth. Con sesión guardada, entra directo.
- **Atributos:** correo, contraseña, sesión.

### Función 1.2 · Comprobar el rol
- **Qué hace:** solo entra como administrador quien tiene `role = 'admin'` y `verified = true` (función `is_admin()`). El rol se guarda en caché (`role_cache.dart`).
- **Atributos:** rol, marca de verificado.

### Función 1.3 · Administrar cuentas de visitante
- **Qué hace:** crea, lista y quita cuentas. Actualmente lo usa la administración; la app de familia (HERA) llega en la versión 2.
- **Atributos:** correo, nombre visible, rol.

---

## Módulo 2 · Inicio y estado (`ui/mobile_shell.dart`, `ui/status/reactor_panel.dart`, `ui/status/status_icons.dart`, `ui/home/section_badge.dart`, `ui/widgets/app_backdrop.dart`, `ui/widgets/device_shell.dart`, `state/system_controller.dart`, `state/presence_beat.dart`, `state/server_controller.dart`, `data/system_info.dart`, `data/server_stats.dart`)

### Función 2.1 · Ver el estado del ecosistema
- **Qué hace:** muestra el reactor con PC y servidor, y los iconos de estado (conexión, batería, almacenamiento).
- **Atributos:** estado de conexión de la PC (`presence.dart`), uso de almacenamiento (`server_stats.dart`), batería y red del teléfono (`system_info.dart`).

### Función 2.2 · Latido de presencia
- **Qué hace:** envía un latido cada 30 s; «en línea» si el último latido tiene menos de 90 s.
- **Atributos:** identificador del dispositivo, marca de tiempo, despedida (`bye`).

### Función 2.3 · Navegar entre secciones
- **Qué hace:** cada sección tiene su pantalla y su movimiento (`ui/widgets/section_motion.dart`).
- **Atributos:** sección activa, orientación horizontal fija.

---

## Módulo 3 · Chat (`ui/chat/chat_section.dart`, `state/chat_controller.dart`, `data/chat_repository.dart`, `data/chat_backend.dart`, `models/message.dart`)

### Función 3.1 · Enviar mensaje o archivo
- **Qué hace:** guarda el mensaje en la cola local y después lo envía. El móvil crea el UUID del mensaje, así que reintentar no lo duplica.
- **Atributos del mensaje (`models/message.dart`):** `id`, texto, `fileName`, `mimeType`, `sizeBytes`, `storagePath`, `width`, `height`, `durationMs`, `thumbPath`, `localPath`, `uploaded`.
- **Estados:** `pending` y `sent`.

### Función 3.2 · Recibir mensajes en tiempo real
- **Qué hace:** Realtime de Supabase para los mensajes nuevos; avisa en la app.
- **Atributos:** identificador del mensaje y de la conversación.

### Función 3.3 · Ver el historial
- **Qué hace:** carga los mensajes más recientes y, al subir, los anteriores.
- **Atributos:** cantidad, mensaje de referencia.

### Función 3.4 · Abrir o descargar un archivo del chat
- **Qué hace:** descarga la primera vez y guarda la ruta local.
- **Atributos:** `localPath`, `thumbPath`, `storagePath`.

---

## Módulo 4 · Contactos (`ui/chat/contacts_pane.dart`, `state/contacts_controller.dart`, `data/contacts_store.dart`, `data/contacts_source.dart`, `data/contact_links.dart`)

### Función 4.1 · Ver y enlazar contactos
- **Qué hace:** lista de contactos y su enlace con un chat o una persona (Contactos va aparte del chat).
- **Atributos:** nombre, número o correo, enlace al chat.

---

## Módulo 5 · Música (`ui/music/music_section.dart`, `ui/music/disc_ring.dart`, `ui/music/deck_math.dart`, `ui/music/top_bar_player.dart`, `ui/music_actions.dart`, `ui/album_options.dart`, `ui/cover_picker.dart`, `state/music_controller.dart`, `state/player_controller.dart`, `state/local_music_controller.dart`, `state/cloud_controller.dart`, `data/music_store.dart`, `data/music_backend.dart`, `data/audio_engine.dart`, `data/just_audio_engine.dart`, `data/background_playback.dart`, `data/cover_store.dart`, `data/favorites_store.dart`, `data/duration_cache.dart`, `models/track.dart`, `models/album_entry.dart`)

### Función 5.1 · Reproducir una canción
- **Qué hace:** reproduce en segundo plano con controles de la notificación.
- **Atributos de la canción (`models/track.dart`):** `uri`, `name`, `sizeBytes`, `modified`, duración (desde caché), carátula (`cover_store.dart`).
- **Motor:** `just_audio` con `audio_session` (`just_audio_engine.dart`).

### Función 5.2 · Ordenar por álbum y favoritas
- **Qué hace:** el disco 3D muestra los álbumes; las favoritas se guardan aparte.
- **Atributos:** `album_entry` (nombre del álbum, pistas), lista de favoritas.

### Función 5.3 · Mover o borrar canciones
- **Qué hace:** mover una canción cambia su álbum; borrarla la quita del móvil y del servidor.
- **Atributos:** canción, álbum destino.

### Función 5.4 · Recibir música de la PC
- **Qué hace:** la PC envía MP3 al móvil; la app los guarda y los agrupa.
- **Atributos:** nombre, tamaño, carpeta local.

---

## Módulo 6 · Calendario (`ui/calendar/calendar_section.dart`, `ui/calendar/agenda_panes.dart`, `ui/calendar/event_editor.dart`, `state/agenda_controller.dart`, `state/event_controller.dart`, `state/calendar_list_controller.dart`, `data/agenda_store.dart`, `data/event_store.dart`, `data/alarm_scheduler.dart`, `data/calendar_list_store.dart`, `models/event.dart`, `models/agenda.dart`)

### Función 6.1 · Crear un evento
- **Qué hace:** abre el editor con los datos del evento y lo guarda en el almacén local.
- **Atributos (`models/event.dart`):** `id`, `title`, `description`, `startsAt`, `endsAt`, `allDay`, `calendar`, `color`, `createdAt`, `updatedAt`, `deletedAt`, `syncedAt`.

### Función 6.2 · Ver la agenda
- **Qué hace:** deslizando entre pestañas (día, semana o lista), con tarjetas que muestran la hora.
- **Atributos:** rango de fechas, calendario al que pertenece cada evento.

### Función 6.3 · Avisar a una hora
- **Qué hace:** programa una alarma local para el evento.
- **Atributos:** `startsAt`, minutos de antelación.

### Función 6.4 · Calendarios
- **Qué hace:** lista de calendarios que se pueden encender o apagar.
- **Atributos:** nombre, color, visibilidad.

---

## Módulo 7 · Notas (`ui/notes/notes_section.dart`, `state/notes_controller.dart`, `data/note_store.dart`, `models/note.dart`)

### Función 7.1 · Crear y editar una nota
- **Qué hace:** almacén local con «cápsulas» (cada nota) y páginas.
- **Atributos (`models/note.dart`):** `id`, `title`, `body`, `pages` (lista de páginas), `uploaded`.

### Función 7.2 · Historial de versiones
- **Qué hace:** guarda las versiones anteriores de cada nota.
- **Atributos:** versión, fecha de cambio.

### Función 7.3 · Subir una nota al servidor
- **Qué hace:** sube la nota como Markdown; la opción «Subir/Actualizar/Quitar» la controla el usuario.
- **Atributos:** `uploaded`, ruta en el servidor.

---

## Módulo 8 · Archivos y Server (`ui/server/server_section.dart`, `ui/server/file_navigator.dart`, `ui/server/server_model.dart`, `state/cloud_controller.dart`, `state/server_controller.dart`, `data/cloud_files.dart`, `data/server_stats.dart`, `ui/move_sheet.dart`, `ui/folder_settings.dart`, `ui/image_viewer.dart`)

### Función 8.1 · Explorar archivos del servidor
- **Qué hace:** LOCAL ⇄ SERVIDOR, con carpetas a la izquierda y vista en el centro.
- **Atributos:** carpeta, nombre, tamaño, fecha de modificación.

### Función 8.2 · Subir y descargar
- **Qué hace:** sube al bucket privado con carpeta por dueño; la copia local se queda en el teléfono.
- **Atributos:** ruta origen, ruta destino, tamaño.

### Función 8.3 · Mover y organizar
- **Qué hace:** mover a otra carpeta o crear carpetas.
- **Atributos:** carpeta destino, nombre de la carpeta.

### Función 8.4 · Ver imágenes y PDF
- **Qué hace:** visor de imágenes y PDF nativo.
- **Atributos:** ruta local o del servidor.

### Función 8.5 · Ver el estado del servidor
- **Qué hace:** muestra espacio usado y las últimas actividades.
- **Atributos:** bytes usados, bytes libres.

---

## Módulo 9 · Bóveda de contraseñas (`ui/passwords_page.dart`, `ui/vault_actions.dart`, `ui/vault_viewers.dart`, `state/passwords_controller.dart`, `state/vault_controller.dart`, `data/password_vault.dart`, `data/vault_source.dart`, `data/fs_vault.dart`)

### Función 9.1 · Guardar una contraseña
- **Qué hace:** cifra con AES-GCM; la clave sale de PBKDF2-SHA-256 (600 000 iteraciones). No hay recuperación.
- **Atributos:** título, usuario, contraseña cifrada, nota.

### Función 9.2 · Abrir la bóveda
- **Qué hace:** pide la contraseña maestra cada vez que se abre.
- **Atributos:** contraseña maestra (no se guarda).

### Función 9.3 · Carpeta Vault
- **Qué hace:** guarda archivos cifrados en el dispositivo (`fs_vault.dart`).
- **Atributos:** nombre, tamaño, ruta cifrada.

---

## Módulo 10 · Control del escritorio (`ui/control/control_section.dart`, `ui/control/arc_layout.dart`, `ui/control/arc_keyboard.dart`, `ui/control/control_panels.dart`, `state/control_controller.dart`, `data/control_link.dart`, `data/bridge_backend.dart`, `state/bridge_controller.dart`, `state/claude_controller.dart`, `ui/keyboard/kyora_keyboard.dart`, `ui/keyboard/split_keyboard.dart`)

### Función 10.1 · Conectar con la PC
- **Qué hace:** WebSocket en la red local (puerto `47821`) con reto HMAC-SHA256.
- **Atributos:** dirección de la PC, clave de emparejamiento, estado de conexión.

### Función 10.2 · Mandar acciones a la PC
- **Qué hace:** el arco de botones envía acciones de la lista permitida; la PC las ejecuta.
- **Atributos:** nombre de la acción, datos.

### Función 10.3 · Escribir a la PC desde el teléfono
- **Qué hace:** teclado propio que envía el texto a la ventana activa de la PC.
- **Atributos:** texto, tecla especial.

### Función 10.4 · Peticiones a Claude Code
- **Qué hace:** deja una petición en Supabase; la PC la recoge y responde en el puente.
- **Atributos:** texto de la petición, proyecto, estado (pendiente o respondida).

---

## Módulo 11 · Configuración (`ui/config/config_section.dart`, `ui/config/gestures_panel.dart`, `ui/settings_rows.dart`, `data/gesture_settings.dart`, `data/dock_store.dart`, `state/dock_controller.dart`, `data/app_icons_store.dart`, `state/app_icons_controller.dart`, `ui/apps/app_grid.dart`, `ui/apps/icon_picker.dart`, `ui/widgets/quick_apps.dart`)

### Función 11.1 · Gestos
- **Qué hace:** interruptores de gestos (dos dedos en Archivos, Música y Notas).
- **Atributos:** gesto, sección, activo o no.

### Función 11.2 · Apps y accesos
- **Qué hace:** cuadrícula de apps del teléfono, con íconos y accesos rápidos.
- **Atributos:** nombre de la app, paquete, ícono elegido.

### Función 11.3 · Muelle
- **Qué hace:** apps y accesos fijos abajo de la pantalla.
- **Atributos:** lista ordenada de accesos.

---

## Módulo 12 · Bloqueo (`ui/lock/lock_screen.dart`, `ui/lock/app_lock_settings.dart`, `state/app_lock_controller.dart`, `data/app_lock_store.dart`)

### Función 12.1 · Bloquear una app
- **Qué hace:** pide una clave antes de abrir la app elegida.
- **Atributos:** app, clave (cifrada en el dispositivo).

---

## Módulo 13 · Avisos (`ui/notices/notice_layer.dart`, `state/notice_center.dart`, `data/local_notifier.dart`, `data/phone_notifications.dart`)

### Función 13.1 · Mostrar un aviso
- **Qué hace:** avisos arriba de la pantalla; con la app cerrada, sólo los programados (sin Firebase).
- **Atributos:** título, texto, sección de origen, hora.

---

## Módulo 14 · Clima y sistema (`state/weather_controller.dart`, `data/weather_service.dart`, `data/weather_store.dart`, `data/system_info.dart`)

### Función 14.1 · Consultar el clima
- **Qué hace:** clima por Open-Meteo con la ubicación aproximada.
- **Atributos:** temperatura, condición, hora de actualización.

---

## Módulo 15 · Voz (`voice/voice_assistant.dart`, `voice/voice_intent.dart`, `voice/spanish_time.dart`, `ui/voice/voice_button.dart`, `state/dictation.dart`, `data/speech_input.dart`, `data/speaker.dart`)

- **Estado:** la voz se archivó en la rama `ideas/voz` (commit `a739c5e`). Los archivos siguen en `lib/voice/` de `main`; no forman parte del producto actual.
- **Funciones presentes:** dictado a texto y lectura de la hora en español.

---

## Módulo 16 · Utilidades compartidas (`util/`, `theme.dart`, `config.dart`, `main.dart`)

- **Utilidades:** `format.dart` (tamaños y fechas), `picker.dart` (selector de archivos), `pixel_art.dart`, `cover_color.dart`, `cover_tint.dart`, `app_command.dart`.
- **Arranque:** `main.dart` abre la app de administración. No hay flavor `hera` en esta versión.

---

## Pruebas

- Carpeta `Platform/Mobile/test/` con unos 70 archivos (`flutter test`), y calidad con `flutter analyze`.
- Módulos con prueba propia: `chat`, `calendar`, `music`, `notes`, `server`, `passwords`, `control`, `config`, `lock`, `notices`, `voice`, `weather`.

## Lo que queda fuera de esta versión

- HERA (app de familia y amigos, flavor `hera`, `lib/hera/`, `hera_messages`, `hera-files`) → versión 2.
- Cualquier cambio que solo exista en otras ramas (`mobile-development`, `hera`).
