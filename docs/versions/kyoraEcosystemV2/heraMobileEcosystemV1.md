# heraMobileEcosystemV1 · Funciones de HERA (app familiar, versión 1)

> HERA es la primera versión de la app para familia y amigos. Se integra al ecosistema en la versión 2 (esta carpeta).
> Base: rama `hera`, subida a `main` en el commit `e33f605`. Código en `platform/mobile/lib/hera/`, flavor `hera`, identificador `com.kyora.hera`.
> Escrito para: Gustavo y quien mantenga el proyecto después. Cada módulo lista sus funciones, los atributos de sus datos y su código.

## Índice

- [Parte 1 · Explicación general](#parte-1--explicación-general)
  - [1. Entrar a HERA](#1-entrar-a-hera)
  - [2. Tu chat con el administrador](#2-tu-chat-con-el-administrador)
  - [3. Inicio: tus accesos](#3-inicio-tus-accesos)
  - [4. Archivos, fotos y descargas](#4-archivos-fotos-y-descargas)
  - [5. Música](#5-música)
  - [6. Recordatorios](#6-recordatorios)
  - [7. Tu ubicación](#7-tu-ubicación)
  - [8. Búsqueda](#8-búsqueda)
  - [9. Televisión](#9-televisión)
  - [10. Configuración](#10-configuración)
  - [11. Avisos](#11-avisos)
  - [12. Administración de cuentas](#12-administración-de-cuentas)
- [Parte 2 · Parte técnica](#parte-2--parte-técnica)
- [Cómo leer este documento](#cómo-leer-este-documento)
- [Módulo 1 · Acceso y cuenta (`ui/login.dart`, `state/heraState.dart`, `data/store.dart`)](#módulo-1--acceso-y-cuenta-uilogindart-stateherastatedart-datastoredart)
- [Módulo 2 · Hilo de chat (`ui/chat.dart`, `ui/messages.dart`, `state/chat.dart`, `state/messages.dart`)](#módulo-2--hilo-de-chat-uichatdart-uimessagesdart-statechatdart-statemessagesdart)
- [Módulo 3 · Inicio (`ui/home.dart`, `ui/shell.dart`, `ui/actions.dart`)](#módulo-3--inicio-uihomedart-uishelldart-uiactionsdart)
- [Módulo 4 · Archivos, imágenes y descargas (`ui/files.dart`, `ui/images.dart`, `ui/downloads.dart`, `ui/viewer.dart`, `ui/move.dart`, `ui/pin.dart`)](#módulo-4--archivos-imágenes-y-descargas-uifilesdart-uiimagesdart-uidownloadsdart-uiviewerdart-uimovedart-uipindart)
- [Módulo 5 · Música MP3 (`ui/music.dart`, `ui/song.dart`, `data/phoneLibrary.dart`)](#módulo-5--música-mp3-uimusicdart-uisongdart-dataphonelibrarydart)
- [Módulo 6 · Recordatorios (`ui/reminders.dart`, `ui/reminderEditor.dart`, `state/reminders.dart`)](#módulo-6--recordatorios-uiremindersdart-uiremindereditordart-stateremindersdart)
- [Módulo 7 · Ubicación compartida (`ui/location.dart`, `data/location.dart`, `state/location.dart`)](#módulo-7--ubicación-compartida-uilocationdart-datalocationdart-statelocationdart)
- [Módulo 8 · Búsqueda (`ui/search.dart`)](#módulo-8--búsqueda-uisearchdart)
- [Módulo 9 · Televisión (`lib/hera/ui/tv/`, `lib/kyora/data/tv/`)](#módulo-9--televisión-libherauitv-libkyoradatatv)
- [Módulo 10 · Configuración (`ui/config.dart`, `state/settings.dart`, `data/store.dart`)](#módulo-10--configuración-uiconfigdart-statesettingsdart-datastoredart)
- [Módulo 11 · Avisos y recordatorios locales (`data/store.dart`, `state/reminders.dart`)](#módulo-11--avisos-y-recordatorios-locales-datastoredart-stateremindersdart)
- [Módulo 12 · Administración de cuentas (lado de Supabase)](#módulo-12--administración-de-cuentas-lado-de-supabase)
- [Datos en Supabase (`docs/data/hera.sql`)](#datos-en-supabase-docsdataherasql)
- [Pruebas](#pruebas)
- [Lo que queda pendiente](#lo-que-queda-pendiente)

## Parte 1 · Explicación general

HERA es la app para la familia y los amigos. Cada persona tiene un solo chat con el administrador. Esta parte explica, sin tecnicismos, qué hace cada parte; la parte técnica viene después.

### 1. Entrar a HERA
Con tu usuario y contraseña. Si tu cuenta es nueva, el administrador te da un código de 6 dígitos que vence en 72 horas. Después de entrar, HERA funciona aunque no tengas red.

### 2. Tu chat con el administrador
Escribes mensajes, mandas fotos y archivos de hasta 25 MB, y ves lo que llega en tiempo real. Puedes borrar lo que tú mandaste. El administrador ve todos los chats, con los mensajes sin leer.

### 3. Inicio: tus accesos
Fichas grandes para ir a tus chats, música, fotos, archivos, búsqueda, recordatorios, la tele y la configuración.

### 4. Archivos, fotos y descargas
Ves tus archivos y los que te mandaron, los abres, los mueves y los fijas con un PIN si son privados.

### 5. Música
Escuchas los MP3 de tu teléfono y los que te mandaron por el chat.

### 6. Recordatorios
Escribes algo y eliges la hora. HERA te avisa con una alarma.

### 7. Tu ubicación
Puedes compartir dónde estás con el administrador, pausar o dejar de compartir, y borrar tu ubicación cuando quieras.

### 8. Búsqueda
Buscas en tus mensajes, archivos y fotos.

### 9. Televisión
Controlas televisores LG y Google TV desde el teléfono, y las enciendes con Wake-on-LAN si están en la misma red. HERA nunca controla la computadora.

### 10. Configuración
Modo sin conexión, sincronizar solo con Wi-Fi, carpeta de MP3, caché, avisos, PIN para los archivos y cerrar sesión.

### 11. Avisos
Te avisa de mensajes nuevos si la app está abierta o sonando en segundo plano. No hay notificaciones de Google, así que con la app cerrada no llegan.

### 12. Administración de cuentas
Lo hace el administrador desde Kyora: crea cuentas, cambia roles, regenera códigos y quita cuentas. Hay un límite de 5 cuentas de visitante.

## Parte 2 · Parte técnica

## Cómo leer este documento

- **Módulo:** carpeta de `lib/hera/` que agrupa una responsabilidad.
- **Función:** algo que la app hace para la persona de la familia o para el administrador.
- **Atributos:** campos que la función lee o escribe.
- **Tabla o función SQL:** dónde vive el dato en Supabase (`docs/data/hera.sql`).

---

## Módulo 1 · Acceso y cuenta (`ui/login.dart`, `state/heraState.dart`, `data/store.dart`)

### Función 1.1 · Iniciar sesión
- **Qué hace:** entra con usuario y contraseña. En cuentas nuevas pide además el código de 6 dígitos que entregó el administrador. Después funciona sin conexión.
- **Atributos:** usuario, contraseña, código de 6 dígitos (vigencia de 72 horas, de un solo uso).
- **Backend:** Supabase Auth; la función `admin-users` crea la cuenta y el código.

### Función 1.2 · Cambiar la contraseña
- **Qué hace:** la persona cambia su contraseña; el administrador puede fijarla (`admin_set_password`).
- **Atributos:** contraseña actual, contraseña nueva.
- **Tabla:** `account_passwords`.

### Función 1.3 · Cerrar sesión
- **Qué hace:** borra la sesión del teléfono; los datos locales se quedan hasta que se borren en Configuración.

---

## Módulo 2 · Hilo de chat (`ui/chat.dart`, `ui/messages.dart`, `state/chat.dart`, `state/messages.dart`)

Cada persona tiene **un único hilo** con el administrador.

### Función 2.1 · Enviar texto
- **Qué hace:** guarda el mensaje en la cola local y lo envía. El UUID lo crea el teléfono, así que reintentar no lo duplica.
- **Atributos:** `id`, `thread_id`, texto (hasta 4000 caracteres), `created_at`.
- **Tabla:** `hera_messages`.

### Función 2.2 · Enviar archivo o foto
- **Qué hace:** sube el archivo al bucket privado `hera-files`, en una carpeta por hilo.
- **Atributos:** nombre, tipo, tamaño (hasta 25 MB), ruta en el bucket.
- **Regla:** la restricción `own_file` impide colgar en un mensaje el archivo de otro hilo.

### Función 2.3 · Ver el historial y recibir mensajes
- **Qué hace:** carga el hilo y recibe los mensajes nuevos por Realtime (`replica identity full`).
- **Atributos:** identificador del hilo, cursor de la última carga.

### Función 2.4 · Marcar como leído
- **Qué hace:** marca los mensajes del hilo como leídos. Solo se hace con la función `hera_mark_read`.
- **Atributos:** identificador del hilo.
- **Regla:** nadie tiene permiso de modificar mensajes directamente.

### Función 2.5 · Borrar un mensaje propio
- **Qué hace:** borra solo lo que la persona envió.
- **Atributos:** identificador del mensaje.

### Función 2.6 · Lista de hilos del administrador
- **Qué hace:** el administrador ve cada visitante con su último mensaje y los no leídos.
- **Función SQL:** `hera_threads()` (invoker).
- **Atributos:** persona, último mensaje, cantidad sin leer.

---

## Módulo 3 · Inicio (`ui/home.dart`, `ui/shell.dart`, `ui/actions.dart`)

### Función 3.1 · Pantalla de inicio
- **Qué hace:** fichas con accesos a Todo, Chats, Música MP3, Imágenes, Archivos, Buscar, Recordatorios, TV y Configuración.
- **Atributos:** ficha, número de elementos nuevos.

### Función 3.2 · Acciones rápidas
- **Qué hace:** enviar, mover, fijar o compartir un elemento desde una lista.
- **Atributos:** elemento, acción.

---

## Módulo 4 · Archivos, imágenes y descargas (`ui/files.dart`, `ui/images.dart`, `ui/downloads.dart`, `ui/viewer.dart`, `ui/move.dart`, `ui/pin.dart`)

### Función 4.1 · Ver archivos
- **Qué hace:** lista de archivos de la persona y del hilo.
- **Atributos:** nombre, tamaño, fecha, tipo.

### Función 4.2 · Imágenes
- **Qué hace:** galería y visor de imágenes.
- **Atributos:** ruta, miniatura.

### Función 4.3 · Descargas
- **Qué hace:** lo recibido queda en una carpeta de descargas del teléfono.
- **Atributos:** ruta local, estado de la descarga.

### Función 4.4 · Mover y fijar
- **Qué hace:** mover a otra carpeta; fijar con PIN los archivos privados (PIN para abrirlos).
- **Atributos:** carpeta destino, PIN.

---

## Módulo 5 · Música MP3 (`ui/music.dart`, `ui/song.dart`, `data/phoneLibrary.dart`)

### Función 5.1 · Biblioteca de música
- **Qué hace:** busca los MP3 del teléfono y los que llegaron por el chat.
- **Atributos:** nombre, carpeta, duración, carátula.

### Función 5.2 · Reproducir
- **Qué hace:** reproduce y muestra la canción actual.
- **Atributos:** ruta, posición, estado (reproduciendo o en pausa).

### Función 5.3 · Sincronizar solo con Wi-Fi
- **Qué hace:** la sincronización de música y archivos respeta la opción «solo con Wi-Fi» de Configuración.

---

## Módulo 6 · Recordatorios (`ui/reminders.dart`, `ui/reminderEditor.dart`, `state/reminders.dart`)

### Función 6.1 · Crear un recordatorio
- **Qué hace:** texto y hora; avisa a esa hora con una alarma local.
- **Atributos:** título, fecha y hora, repetición.

### Función 6.2 · Editar o borrar
- **Qué hace:** cambia o quita un recordatorio pendiente.
- **Atributos:** identificador del recordatorio.

---

## Módulo 7 · Ubicación compartida (`ui/location.dart`, `data/location.dart`, `state/location.dart`)

### Función 7.1 · Compartir mi ubicación
- **Qué hace:** activa, pausa o deja de compartir la ubicación. Puede olvidarla para siempre.
- **Acciones SQL:** `location_start`, `location_stop`, `location_off`, `location_report`, `location_forget`.
- **Atributos:** latitud, longitud, precisión (±m), batería, hora del reporte (tabla `locations`).

### Función 7.2 · Ver a los demás
- **Qué hace:** el mapa de la PC y de HERA muestra a quien comparte.
- **Atributos:** persona, última posición, antigüedad del dato («hace 20 s»).

---

## Módulo 8 · Búsqueda (`ui/search.dart`)

### Función 8.1 · Buscar en la familia
- **Qué hace:** busca en mensajes, archivos e imágenes del teléfono.
- **Atributos:** texto, tipo de elemento.

---

## Módulo 9 · Televisión (`lib/hera/ui/tv/`, `lib/kyora/data/tv/`)

### Función 9.1 · Controlar un televisor
- **Qué hace:** controla televisores LG (webOS) y Google TV (Android TV con protobuf propio). Solo televisores; nunca la PC.
- **Atributos:** dirección, marca, tecla o comando.

### Función 9.2 · Encender con Wake-on-LAN
- **Qué hace:** envía el paquete mágico para encender la tele en la red local.
- **Atributos:** dirección MAC.

### Función 9.3 · Pantallas de TV
- **Qué hace:** TV de la familia con sus apps, sala y pestañas (`tvApps.dart`, `tvRoom.dart`, `tvTab.dart`, `tvOnly.dart`, `tvWidgets.dart`).
- **Atributos:** app, sala, pestaña.

---

## Módulo 10 · Configuración (`ui/config.dart`, `state/settings.dart`, `data/store.dart`)

### Función 10.1 · Modo sin conexión
- **Qué hace:** usa lo guardado en el teléfono cuando no hay red.
- **Atributos:** activo o no.

### Función 10.2 · Sincronizar solo con Wi-Fi
- **Atributos:** activo o no.

### Función 10.3 · Carpeta de MP3, caché y avisos
- **Atributos:** ruta de la carpeta, tamaño máximo de la caché, avisos activos.

### Función 10.4 · PIN para archivos
- **Atributos:** PIN (no se guarda en claro).

### Función 10.5 · Respaldo y cerrar sesión
- **Atributos:** ruta del respaldo. Cerrar sesión cierra la sesión del teléfono (la cuenta sigue existiendo en Supabase).

---

## Módulo 11 · Avisos y recordatorios locales (`data/store.dart`, `state/reminders.dart`)

### Función 11.1 · Avisar de mensajes nuevos
- **Qué hace:** avisa con la app abierta o escuchando en segundo plano. No hay notificaciones push (no hay Firebase).
- **Atributos:** persona, texto abreviado, hora.

---

## Módulo 12 · Administración de cuentas (lado de Supabase)

Lo usa la app de administrador (Kyora), no la app de la familia.

### Función 12.1 · Crear una cuenta de visitante
- **Acción:** `create` de la función `admin-users`.
- **Atributos:** nombre de usuario (se normaliza), rol `intern`, código de 6 dígitos de 72 horas.
- **Límite:** máximo 5 cuentas de visitante.

### Función 12.2 · Cambiar el rol
- **Acción:** `set_role`.
- **Atributos:** usuario, rol (`intern` o `admin`).

### Función 12.3 · Regenerar el código
- **Acción:** `regenerate_code`.
- **Atributos:** usuario; devuelve un código nuevo.

### Función 12.4 · Quitar una cuenta
- **Acción:** `remove`.
- **Atributos:** usuario.

---

## Datos en Supabase (`docs/data/hera.sql`)

| Objeto | Tipo | Para qué |
|---|---|---|
| `hera_messages` | tabla | Mensajes del hilo (texto, archivo, `read_at`) |
| `account_passwords` | tabla | Contraseñas de visitantes |
| `locations` | tabla | Últimas posiciones de quienes comparten |
| `location_tokens` | tabla | Tokens de ubicación |
| `hera-files` | bucket privado | Archivos por hilo, 25 MB por archivo |
| `hera_threads()` | función | Lista de hilos con último mensaje y no leídos |
| `hera_mark_read` | función | Marca los mensajes como leídos |
| `admin_credentials`, `admin_set_password` | funciones | Contraseñas de visitantes |
| `location_start/stop/report/off/forget` | funciones | Compartir la ubicación |

## Pruebas

- Carpeta `platform/mobile/test/hera/` (7 archivos): cuenta, familia, ubicación, biblioteca del teléfono, televisores y la app completa.
- Un televisor Google TV simulado para las pruebas de la tele.

## Lo que queda pendiente

- Ejecutar `docs/data/hera.sql` en Supabase (si no se ejecutó) y desplegar la función `admin-users`.
- Probar con el teléfono: entrar, escribir y recibir, compartir ubicación, controlar una tele.
- Confirmar que cada persona de la familia acepta compartir su ubicación.
