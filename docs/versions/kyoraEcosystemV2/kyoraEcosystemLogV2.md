# kyoraEcosystemLogV2 · Registro de cambios de la versión 2

> Registro de lo que se agregó, modificó, mejoró, eliminó, borró o movió entre la versión 1 (`61d4526`) y la versión 2 (`18e9a35`).
> Las fechas van en formato DD/MM/AAAA. Todo lo listado ya está en `main`, salvo los puntos marcados como «Pendiente» o «Por verificar».
> Escrito para: Gustavo y quien mantenga el proyecto después.

## Índice

- [Parte 1 · Explicación general](#parte-1--explicación-general)
  - [Estructura del proyecto](#estructura-del-proyecto)
  - [Escritorio: lo que cambió en la PC](#escritorio-lo-que-cambió-en-la-pc)
  - [Móvil: lo que cambió en el teléfono](#móvil-lo-que-cambió-en-el-teléfono)
  - [HERA: la app de la familia](#hera-la-app-de-la-familia)
  - [Servidor: la base de datos en la nube](#servidor-la-base-de-datos-en-la-nube)
  - [Pendientes](#pendientes)
- [Parte 2 · Parte técnica](#parte-2--parte-técnica)
- [Cómo leer este registro](#cómo-leer-este-registro)
- [Estructura del repositorio](#estructura-del-repositorio)
- [Escritorio (PC)](#escritorio-pc)
- [Móvil (Kyora Mobile)](#móvil-kyora-mobile)
- [HERA (app familiar)](#hera-app-familiar)
- [Servidor (Supabase)](#servidor-supabase)
- [Resumen por tipo](#resumen-por-tipo)
- [Pendientes para dar la V2 por cerrada](#pendientes-para-dar-la-v2-por-cerrada)

## Parte 1 · Explicación general

Este registro cuenta, en palabras sencillas, qué cambió entre la versión 1 y la versión 2 de Kyora. La parte técnica, con las tablas, viene después.

### Estructura del proyecto
Las carpetas quedaron en minúscula para que Windows, git y el código coincidan. Lo que era de la documentación, de los scripts y de la base de datos se agrupó en `docs/`. También se sacaron del repositorio los datos de conexión de Supabase.

### Escritorio: lo que cambió en la PC
- **Se quitó:** la torre de niveles, los paneles viejos de archivos y de apps destacadas, la lechuza del holograma y los rellenos negros del reactor.
- **Se agregó:** una sola pantalla con todo, el chat familiar y el mapa, la sección de proyectos de Claude y el control con cuadrícula, contexto de ventana y atajos por programa.
- **Se mejoró:** el fondo de pantalla, el holograma que cambia según lo que miras, y el aviso de mensajes leídos solo cuando la pantalla está a la vista.

### Móvil: lo que cambió en el teléfono
- **Se quitó:** la asistente Nika y la vista vertical de Notas.
- **Se agregó:** contactos aparte, rutinas y subtareas en el calendario, selección con dos dedos en la música, dictado sin conexión en las notas, y el mando de televisiones.
- **Se mejoró:** la música en discos, las notas con historial, y el uso de datos en Configuración.

### HERA: la app de la familia
Es nueva en esta versión. Cada persona tiene su chat, sus archivos, su música, sus recordatorios, su ubicación compartida y su control de televisores.

### Servidor: la base de datos en la nube
Se agregaron las tablas y funciones de HERA, las funciones para compartir ubicaciones y la función que crea cuentas de la familia.

### Pendientes
Falta probar todo con la app abierta, correr de nuevo las pruebas después de los cambios de carpetas, y ejecutar los pasos de la base de datos en Supabase si todavía no se hicieron.

## Parte 2 · Parte técnica

## Cómo leer este registro

- **Tipo:** Agregado, Modificado, Mejorado, Eliminado, Borrado o Movido.
- **Módulo:** Ecosistema, Escritorio (PC), Móvil (Kyora Mobile), HERA, Server o Estructura.
- **Estado:** **Main** (en la rama principal), **Pendiente** (falta un paso manual), **Por verificar** (aparece en el historial de git, pero no se confirmó su destino).

---

## Estructura del repositorio

| Fecha | Tipo | Qué cambió | Estado |
|---|---|---|---|
| 21/12/2026 | Movido | `Platform/` → `platform/`, `Platform/Desktop/` → `platform/desktop/`, `Platform/Mobile/` → `platform/mobile/`. | Main (`e33f605`) |
| 21/12/2026 | Movido | `Server/` → `server/` en el índice de git. El renombrado de mayúsculas no se había registrado antes. | Main (`e33f605`) |
| 21/12/2026 | Movido | Archivos de `scripts/` → `docs/scripts/`. | Main |
| 21/12/2026 | Movido | `.sql` de `Server/supabase/` → `docs/data/`. | Main |
| 21/12/2026 | Movido | `Docs/` → `docs/`, con nombres en camelCase. | Main |
| 21/12/2026 | Movido | Nombres de archivos del código en camelCase (`desk_scene.py` → `deskScene.py`, etc.). | Main |
| 21/12/2026 | Eliminado | `supabase/.temp/` y las dos copias de `linked-project.json` salen del repositorio y se agregan a `.gitignore`. Los datos siguen en el historial de `main` (commits anteriores a `18e9a35`). | Main |
| 21/12/2026 | Creado | Carpeta `docs/versions/`, con la V1 y la V2. | Main |
| 21/12/2026 | Movido | El archivo de HERA quedó en `docs/versions/kyoraEcosystemV2/` (ya no está en la subcarpeta `heraMobile/`). | Por confirmar si fue intencional |
| 21/12/2026 | Creado | `lib/kyora/` y `lib/hera/` dentro de `platform/mobile/lib/` (antes todo estaba plano en `lib/`). | Main |
| 21/12/2026 | Movido | Fuentes de la PC en `platform/desktop/kyora/ui/assets/fonts/` con nombres en camelCase, y `Outfit_Complete` en `globalAssets/Outfit_Complete/outfitComplete/`. Solo cambiaron de nombre. | Main |

---

## Escritorio (PC)

| Fecha | Tipo | Módulo | Descripción | Estado |
|---|---|---|---|---|
| 13/12/2026 | Agregado | Escritorio | Torre de cuatro niveles con pantalla dividida. | Eliminado el 21/12 (ver abajo) |
| 14/12/2026 | Agregado | Control | Consola del control: cuadrícula, dial y barra de escribir. | Main |
| 14/12/2026 | Agregado | Control | Cuadrícula de dispositivos (PC y televisiones LG), mando SSAP, Wake-on-LAN y presentar. | Main |
| 13/12/2026 | Mejorado | Control | Contexto de la ventana activa por accesibilidad (`control/context.py`, `control/uia.py`). | Main |
| 13/12/2026 | Agregado | Control | Atajos por programa (`control/profiles/browser.py`, `control/profiles/shortcuts.py`). | Main |
| Fecha por confirmar | Agregado | Puente | Proyectos de Claude (`claude.projects`, `chat/projects.py`). | Main |
| 21/12/2026 | Eliminado | Escritorio | Quitados los cuatro niveles de la torre (`deskLevels`, `deskLevelsData`, `deskModel`, `deskModels`) y sus pruebas. | Main |
| 21/12/2026 | Eliminado | Escritorio | Quitados `filesPanel.py` y `featuredPanel.py`. Las apps destacadas pasan a Configuración. | Main |
| 21/12/2026 | Eliminado | Escritorio | Quitada la lechuza y el rótulo viejo del holograma. | Main |
| 21/12/2026 | Eliminado | Escritorio | Quitados los rellenos negros del núcleo del reactor. | Main |
| 21/12/2026 | Eliminado | Escritorio | Quitadas las teclas 1 a 4 de los niveles. | Main |
| 21/12/2026 | Agregado | Escritorio | Una sola pantalla: columna izquierda (fecha, accesos, Server, carpetas), reactor con holograma y columna derecha (música y familia). | Main |
| 21/12/2026 | Agregado | Escritorio | Holograma del centro según lo que se mira. Una foto elegida se muestra como holograma. | Main |
| 21/12/2026 | Modificado | Escritorio | Reactor más pequeño; bases de las piezas en arco. | Main |
| 21/12/2026 | Modificado | Escritorio | Rótulo «KYORA ECOSYSTEM» en una sola línea con su trazo. | Main |
| 21/12/2026 | Modificado | Escritorio | Fondo de pantalla oscurecido y azulado, con puntos unidos, anillos y una onda lenta cada 12 s. | Main |
| 21/12/2026 | Agregado | Escritorio | Mapa de ubicaciones en ventana grande (OpenStreetMap, con cuadros guardados en disco). | Main |
| 21/12/2026 | Agregado | Familia | Servicio familiar en la PC (`family/service.py`): hilos, enviar, leer, archivos y ubicaciones. | Main |
| 21/12/2026 | Mejorado | Familia | Un mensaje se marca como leído solo cuando el escritorio está a la vista. | Main |
| 21/12/2026 | Mejorado | Server | Si no hay conexión con Supabase, el motivo se muestra en el panel. | Main |
| 21/12/2026 | Modificado | Atajos | `Ctrl+Shift+C` lleva al panel del Server. | Main |
| 21/12/2026 | Agregado | Configuración | Área «Escritorio» en Configuración: interruptores de secciones y apps destacadas con búsqueda. | Main |
| 21/12/2026 | Agregado | Acciones | 17 acciones nuevas: `apps.feature`, `apps.featured`, `apps.search`, `apps.unfeature`, `claude.projects`, `config.sections`, `config.set_section`, `desk.remember`, `family.close`, `family.file`, `family.open`, `family.read`, `family.refresh`, `family.retry`, `family.send`, `system.open`, `wm.place_rect`. | Main |
| 21/12/2026 | Agregado | Pruebas | Suite de pruebas del escritorio: 668 pruebas en verde tras la etapa 2. | Main (no vuelta a correr tras el renombrado) |

### Código del escritorio, V1 contra V2

| Carpeta | V1 (`61d4526`) | V2 (`18e9a35`) |
|---|---|---|
| `chat/` | 12 | 13 |
| `control/` | 4 | 9 |
| `core/` | 11 | 13 |
| `family/` | 0 | 3 (nuevo) |
| `ui/` | 54 | 68 |
| `system/` | 18 | 19 |

---

## Móvil (Kyora Mobile)

| Fecha | Tipo | Módulo | Descripción | Estado |
|---|---|---|---|---|
| 04/12/2026 | Modificado | Móvil | Kyora Mobile en horizontal; holograma rediseñado. | Main |
| 06/12/2026 | Agregado | Móvil | Puente con Claude y el escritorio: prompts y permisos desde el móvil. | Main |
| 07/12/2026 | Mejorado | Móvil | Rediseño completo en siete etapas. | Main |
| 10/12/2026 | Mejorado | Móvil | Teclado dividido, avisos arriba y reactor. | Main |
| 10/12/2026 | Modificado | Móvil | Inicio solo con fichas; transición a bordes; Archivos y Server; Control. | Main |
| 10/12/2026 | Agregado | Control | Control por Wi-Fi con teclado curvo: ventanas, apps, volumen y escribir. | Main |
| 10/12/2026 | Modificado | Calendario | Sin calendarios; pestañas deslizables; tarjetas con hora; rutinas y subtareas. | Main |
| 10/12/2026 | Modificado | Notas | Cápsulas, páginas e historial; Subir, Actualizar y Quitar; dictado sin red. | Main |
| 10/12/2026 | Eliminado | Notas | Quitada la vista vertical de Notas. | Main |
| 10/12/2026 | Modificado | Música | Ruleta 3D; pestañas Álbum, Favoritas y Enviadas; mover = álbum y borrar del servidor. | Main |
| 10/12/2026 | Agregado | Gestos | Interruptor de gestos y selección con dos dedos en Archivos, Música y Notas. | Main |
| 11/12/2026 | Modificado | Archivos | Archivos y Server en tres partes: LOCAL ⇄ SERVIDOR. | Main |
| 11/12/2026 | Agregado | Chat | Claude por proyecto, «@» y papelera que borra todo el chat del proyecto. | Main |
| 11/12/2026 | Agregado | Contactos | Contactos como sección aparte del chat. | Main |
| 12/12/2026 | Eliminado | Móvil | Quitada del todo la asistente Nika, incluida su voz. | Main |
| 12/12/2026 | Agregado | Configuración | Config › Uso de datos. | Main |
| 12/12/2026 | Modificado | Móvil | Reactor rediseñado; la lista de apps tiene pantalla propia. | Main |
| 04/12/2026 | Agregado | Calendario | `calendar.sql` (tablas del calendario). | Main |
| Fecha por confirmar | Agregado | Control | Mando de televisiones: LG (webOS) y Google TV/TCL, con Wake-on-LAN. | Main |

---

## HERA (app familiar)

| Fecha | Tipo | Descripción | Estado |
|---|---|---|---|
| 20/12/2026 | Agregado | App para familia y amigos (`lib/hera/`, flavor `hera`): un hilo de chat por persona, fotos y archivos de hasta 25 MB. | Main (`30b7dbb` en `hera`, subida el 21/12) |
| 20/12/2026 | Agregado | Contraseñas en Kyora (`account_passwords`) y ubicación compartida (`locations`, `location_tokens`). | Main |
| 20/12/2026 | Agregado | Tablas y funciones de HERA en `docs/data/hera.sql`. | Main |
| 20/12/2026 | Agregado | Función `admin-users` (`create`, `set_role`, `regenerate_code`, `remove`). Códigos de 6 dígitos con vigencia de 72 horas. | Main |
| 20/12/2026 | Modificado | Modo oscuro, paneles de Inicio, mensajes y televisión preferida. | Main |
| 07/12/2026 | Agregado | Respaldo del trabajo previo a HERA. | Main (commit `7e57755`) |

---

## Servidor (Supabase)

| Fecha | Tipo | Descripción | Estado |
|---|---|---|---|
| 20/12/2026 | Agregado | Tablas `hera_messages`, `account_passwords`, `locations`, `location_tokens` y el bucket `hera-files`. | Main |
| 20/12/2026 | Agregado | Funciones `hera_threads`, `hera_mark_read`, `admin_credentials`, `admin_set_password`, y `location_start/stop/report/off/forget`. | Main |
| 04/12/2026 | Agregado | `calendar.sql`. | Main |
| 21/12/2026 | Pendiente | Ejecutar `hera.sql` en Supabase si no se hizo. | Pendiente |
| 21/12/2026 | Pendiente | Desplegar `admin-users` con las claves de Supabase. | Pendiente |

---

## Resumen por tipo

- **Agregado:** HERA completa, el servicio familiar en la PC, el mapa de ubicaciones, la columna derecha y la izquierda del escritorio, el holograma del centro, el mando de televisiones, el Control del escritorio con cuadrícula y contexto, los proyectos de Claude, contactos, rutinas, uso de datos y 17 acciones nuevas.
- **Modificado:** reactor, fondo, notas, música, archivos del móvil, calendario, inicio del móvil.
- **Mejorado:** lectura de mensajes solo con el escritorio a la vista, motivo de la falta de conexión del Server, rediseño por etapas del móvil.
- **Eliminado:** torre de niveles, `filesPanel` y `featuredPanel`, la lechuza, Nika, la vista vertical de Notas, los niveles 1 a 4 de teclas y los rellenos del reactor.
- **Movido o borrado:** carpetas a minúscula, `scripts/` y `Server/supabase/` a `docs/`, `Docs/` a `docs/`, y el `.temp` de Supabase fuera del repositorio.

## Pendientes para dar la V2 por cerrada

- Probar el escritorio con Kyora reiniciado y con datos reales (chat, mapa, música, archivos y Control).
- Pruebas de escritorio: 668 en verde también después del renombrado. Pruebas del móvil: pendientes.
- Ejecutar `hera.sql` y desplegar `admin-users` en Supabase, si todavía no se hizo.
- No quedan elementos por verificar: los movimientos de carpetas y fuentes están confirmados.
