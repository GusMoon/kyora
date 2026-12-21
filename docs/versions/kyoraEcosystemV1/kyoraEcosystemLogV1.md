# kyoraEcosystemLogV1 · Registro de cambios del ecosistema (versión 1)

> Registro de todo lo que se agregó, modificó, mejoró, eliminó, borró o movió en el ecosistema Kyora, con fecha y estado.
> Línea base: rama `main`, commit `61d4526`. Las fechas van en formato DD/MM/AAAA.
> Fuentes: el historial de `git` de `main` y de la rama `hera`, el estado de `git status` del 21/12/2026 y las notas de trabajo de cada sesión entre el 28/11 y el 21/12.
> Estados: **Main** (ya en la rama principal), **Hera** (en la rama `hera`, pendiente de subir), **Sin commit** (solo en el disco), **Por verificar** (aparece en `git status`, pero no pude confirmar su destino).
> Escrito para: Gustavo y quien mantenga el proyecto después.

## Índice

- [Parte 1 · Explicación general](#parte-1--explicación-general)
  - [Estructura del proyecto: cómo están ordenadas las carpetas](#estructura-del-proyecto-cómo-están-ordenadas-las-carpetas)
  - [Escritorio: lo que cambió en la PC](#escritorio-lo-que-cambió-en-la-pc)
  - [Móvil: lo que cambió en el teléfono](#móvil-lo-que-cambió-en-el-teléfono)
  - [Ecosistema: lo que se guardó en ramas aparte](#ecosistema-lo-que-se-guardó-en-ramas-aparte)
- [Parte 2 · Parte técnica](#parte-2--parte-técnica)
- [Cómo leer este registro](#cómo-leer-este-registro)
- [Cambios de la estructura del repositorio](#cambios-de-la-estructura-del-repositorio)
- [Escritorio (PC)](#escritorio-pc)
- [Móvil (Kyora Mobile)](#móvil-kyora-mobile)
- [HERA (app familiar, en desarrollo)](#hera-app-familiar-en-desarrollo)
- [Resumen por tipo](#resumen-por-tipo)
- [Cosas por verificar antes de dar esta versión por cerrada](#cosas-por-verificar-antes-de-dar-esta-versión-por-cerrada)

## Parte 1 · Explicación general

Este registro cuenta, en palabras sencillas, qué se agregó, cambió, mejoró, quitó o movió en Kyora durante la versión 1. La parte técnica, con las tablas, viene después.

### Estructura del proyecto: cómo están ordenadas las carpetas
Las carpetas y archivos se reorganizaron para que todos tengan nombres en minúscula y en camelCase, y para que la documentación quede en un solo lugar. Los archivos de arranque y de la base de datos se movieron a sus carpetas nuevas. Nada de esto cambia lo que hace la app.

### Escritorio: lo que cambió en la PC
- **Se quitó:** las tareas, hábitos y finanzas de la PC, que ya no forman parte del producto.
- **Se agregó:** el panel del Server, los avisos de Claude Code y la vista de control del móvil.
- **Se mejoró:** las notas, la reconexión y el estilo visual.

### Móvil: lo que cambió en el teléfono
- **Se quitó:** la versión de Kyora para la familia, que se reemplazó por HERA; y la voz, que quedó archivada.
- **Se agregó:** el control por Wi-Fi, las notas con historial, la música en discos y las pestañas del Server.
- **Se mejoró:** el calendario, el inicio, el teclado y el reactor.

### Ecosistema: lo que se guardó en ramas aparte
La inteligencia artificial local, el avatar y la voz se guardaron en ramas separadas, por si se quieren recuperar más adelante. La versión de la familia también quedó en su propia rama mientras se terminaba.

## Parte 2 · Parte técnica

## Cómo leer este registro

- **Tipo:** Agregado, Modificado, Mejorado, Eliminado, Borrado o Movido.
- **Módulo:** Ecosistema, Escritorio (PC), Móvil (Kyora Mobile), HERA, Server o Scripts.
- **Estado:** dónde está el cambio hoy (ver la lista de estados arriba).

---

## Cambios de la estructura del repositorio

| Fecha | Tipo | Qué cambió | Estado |
|---|---|---|---|
| 21/12/2026 | Movido | `Platform/` pasó a `platform/` y `Platform/Desktop/` a `platform/desktop/`. Windows no distingue mayúsculas, así que los scripts que ya usaban la ruta en minúscula siguen funcionando. | Sin commit |
| 21/12/2026 | Movido | `Platform/Mobile/` quedó como `platform/mobile/`. | Sin commit |
| 21/12/2026 | Movido | Los scripts de `scripts/` (`Kyora/`, `Mobile/`) están ahora en `docs/scripts/`. | Confirmado: están en `docs/scripts/`. `git status` los mostraba como borrados por el renombrado. |
| 21/12/2026 | Movido | Los `.sql` de `Server/supabase/` están ahora en `docs/data/` (`schema.sql`, `server.sql`, `claude.sql`, `puente.sql`, `calendar.sql`, `hera.sql`, `vaciado.sql`). | Confirmado: están en `docs/data/`. `git status` los mostraba como borrados por el renombrado. |
| 21/12/2026 | Movido | `Docs/` pasó a `docs/`; los archivos de `Docs/` tienen ahora nombres en camelCase. | Confirmado |
| 21/12/2026 | Movido | Los nombres de carpetas y archivos del código pasaron a camelCase (`desk_scene.py` → `deskScene.py`, etc.). | Sin commit |
| 21/12/2026 | Creado | Carpeta `docs/versions/kyoraEcosystemV1/` con el ecosistema de la versión 1 por módulos y este registro. | Sin commit |
| 20/12/2026 | Creado | Carpeta `lib/HERA/` (app familiar) y `lib/KYORA/` (app administrador) dentro de `Platform/Mobile/lib`, separadas por flavor. | Hera |
| 04/12/2026 | Creado | `docs/data/calendar.sql`: tablas del calendario. | Sin commit |
| 20/12/2026 | Creado | `docs/data/hera.sql`: tablas de HERA (mensajes, hilos, ubicaciones). | Hera |

---

## Escritorio (PC)

| Fecha | Tipo | Módulo | Descripción | Estado |
|---|---|---|---|---|
| 28/11/2026 | Eliminado | Escritorio | Quitadas las funciones de tareas, hábitos, finanzas y mejoras en la PC (commit `4cc5622`). Las cuentas generales quedan congeladas, sin borrar su código ni sus tablas. | Main |
| 29/11/2026 | Agregado | Server | Server y ventanas libres (sesión sin commit; faltaron `server.sql`, el APK y la prueba real en su momento). | Sin commit |
| 30/11/2026 | Agregado | Avisos | Avisos de Claude Code en el escritorio (hooks `Stop`, `PermissionRequest`, `SessionStart`, `UserPromptSubmit`, `SessionEnd`). | Sin commit |
| 06/12/2026 | Modificado | Puente | PC en línea o fuera de línea, prompts y permisos desde el móvil, iconos nuevos, barra oculta. | Sin commit |
| 06/12/2026 | Mejorado | Notas | Reconexión y esquinas redondeadas en las notas. | Sin commit |
| 07/12/2026 | Modificado | Escritorio | Árbol giratorio con PC y servidor, con estilo JARVIS en toda la app. | Sin commit |
| 07/12/2026 | Mejorado | Server | El Server de la PC es el servidor; la subida desde el móvil se hace como envío. | Sin commit |
| 11/12/2026 | Modificado | Escritorio | El reactor pasa a ser un edificio isométrico con cuatro secciones y paneles de cristal. | Sin commit |
| 13/12/2026 | Agregado | Escritorio | Torre de cuatro niveles (cada nivel agrupa funciones). Clic = pantalla dividida. Interruptores de secciones en Configuración. | Sin commit (quitada el 21/12) |
| 13/12/2026 | Mejorado | Control | Arco a pantalla completa, apps favoritas, ventanas con cuadrícula en vivo y contexto del navegador por accesibilidad. | Sin commit |
| 14/12/2026 | Agregado | Control | Consola del control: cuadrícula, dial y barra de escribir, al estilo Loupedeck; niveles de la PC y atajos por programa. | Sin commit |
| 14/12/2026 | Agregado | Control | Cuadrícula de dispositivos (PC y televisiones LG), mando SSAP, Wake-on-LAN y presentar (Transmitir y espejo). | Sin commit |
| 21/12/2026 | Eliminado | Escritorio | Quitados los cuatro niveles de la torre: `deskLevels.py`, `deskLevelsData.py`, `deskModel.py`, `deskModels.py` y sus pruebas. | Sin commit |
| 21/12/2026 | Eliminado | Escritorio | Quitados `filesPanel.py` y `featuredPanel.py`. Las apps destacadas pasan a Configuración › Escritorio. | Sin commit |
| 21/12/2026 | Eliminado | Escritorio | Quitada la lechuza y el rótulo viejo del holograma (`assets/hologram/`). Los originales siguen en `globalAssets/`. | Sin commit |
| 21/12/2026 | Eliminado | Escritorio | Quitadas las teclas 1 a 4 de los niveles. | Sin commit |
| 21/12/2026 | Eliminado | Escritorio | Quitados los rellenos negros del núcleo del reactor y de sus cuñas. | Sin commit |
| 21/12/2026 | Modificado | Escritorio | Reactor más pequeño; las bases de sus tres piezas siguen el círculo en arco. | Sin commit |
| 21/12/2026 | Agregado | Escritorio | Holograma en el centro que cambia según lo que se mira: imágenes, audio, documentos, carpetas, música o familia. Una foto elegida se muestra como holograma. | Sin commit |
| 21/12/2026 | Modificado | Escritorio | Rótulo «KYORA ECOSYSTEM» en una sola línea, con su trazo debajo. | Sin commit |
| 21/12/2026 | Modificado | Escritorio | Fondo de pantalla oscurecido y teñido de azul, con puntos unidos y círculos hasta los bordes, más una onda lenta desde el centro. | Sin commit |
| 21/12/2026 | Agregado | Escritorio | Columna izquierda: fecha grande, accesos (Wi-Fi, Bluetooth, volumen, Fotos, Notas, Buscar, Configuración, Energía), archivos del servidor y carpetas de la PC. | Sin commit |
| 21/12/2026 | Agregado | Escritorio | Columna derecha: canciones para reproducir o enviar, y el chat familiar con el botón del mapa. | Sin commit |
| 21/12/2026 | Agregado | Escritorio | Mapa familiar en una ventana grande al centro (OpenStreetMap). | Sin commit |
| 21/12/2026 | Agregado | Escritorio | Servicio familiar (`family/service.py`) para leer y enviar mensajes de HERA desde la PC. | Sin commit |
| 21/12/2026 | Mejorado | Escritorio | Un mensaje se marca como leído solo cuando el escritorio está a la vista. | Sin commit |
| 21/12/2026 | Mejorado | Server | Si no hay conexión con Supabase, el motivo se muestra en el panel. | Sin commit |
| 21/12/2026 | Modificado | Atajos | `Ctrl+Shift+C` lleva al panel del Server. | Sin commit |
| 21/12/2026 | Modificado | Control | El control del móvil sigue usando la misma lista de acciones permitidas, pero las secciones se mueven a Configuración. | Sin commit |
| 21/12/2026 | Agregado | Pruebas | Suite de pruebas de escritorio: 668 pruebas en verde tras la etapa 2. | Sin commit |

---

## Móvil (Kyora Mobile)

| Fecha | Tipo | Módulo | Descripción | Estado |
|---|---|---|---|---|
| 28/11/2026 | Eliminado | Móvil | Solo queda Kyora Admin con las funciones acordadas (commit `a739c5e`). La voz se archivó en la rama `ideas/voz`. | Main |
| 28/11/2026 | Eliminado | Ecosistema | Retirados KyraFamily, Merida y el chat familiar antiguo; HERA lo reemplaza. | Main |
| 28/11/2026 | Eliminado | Ecosistema | IA local, avatar y Segundo Cerebro archivados en la rama `ideas/ia`. | Ramas remotas |
| 04/12/2026 | Modificado | Móvil | Kyora Mobile en horizontal; holograma rediseñado en horizontal. | Sin commit |
| 06/12/2026 | Agregado | Móvil | Puente con Claude y Desktop: prompts y permisos desde el móvil. | Sin commit |
| 06/12/2026 | Mejorado | Móvil | Notas con esquinas y reconexión. | Sin commit |
| 07/12/2026 | Mejorado | Móvil | Rediseño completo en siete etapas. | Sin commit |
| 10/12/2026 | Mejorado | Móvil | Teclado dividido, avisos arriba y reactor. | Sin commit |
| 10/12/2026 | Modificado | Móvil | Inicio solo con fichas; transición a bordes; Archivos y Server; Control. | Sin commit |
| 10/12/2026 | Agregado | Móvil | Control por Wi-Fi con teclado curvo que maneja la PC: ventanas, apps, volumen y escribir. | Sin commit |
| 10/12/2026 | Modificado | Móvil | Calendario: sin calendarios, pestañas deslizables, tarjetas con hora, rutinas y subtareas. | Sin commit |
| 10/12/2026 | Modificado | Notas | Cápsulas, páginas e historial; botones Subir, Actualizar y Quitar; voz sin red. | Sin commit |
| 10/12/2026 | Eliminado | Notas | Quitada la vista vertical de Notas. | Sin commit |
| 10/12/2026 | Modificado | Música | Ruleta 3D; pestañas Álbum, Favoritas y Enviadas; mover = álbum y borrar del servidor. | Sin commit |
| 10/12/2026 | Agregado | Gestos | Interruptor de gestos y selección con dos dedos en Archivos, Música y Notas. | Sin commit |
| 11/12/2026 | Modificado | Archivos | Archivos y Server en tres partes: LOCAL ⇄ SERVIDOR, carpetas a la izquierda y vista en el centro; PDF nativo. | Sin commit |
| 11/12/2026 | Agregado | Chat | Claude por proyecto (cada proyecto es una carpeta del repositorio, un chat por proyecto), «@» y papelera que borra todo. | Sin commit |
| 11/12/2026 | Agregado | Contactos | Contactos como sección aparte del chat. | Sin commit |
| 12/12/2026 | Eliminado | Móvil | Quitada del todo la asistente Nika, incluida su voz. | Sin commit |
| 12/12/2026 | Agregado | Config | Config › Uso de datos. | Sin commit |
| 12/12/2026 | Modificado | Móvil | Reactor rediseñado; la lista de apps tiene pantalla propia. | Sin commit |

---

## HERA (app familiar, en desarrollo)

| Fecha | Tipo | Módulo | Descripción | Estado |
|---|---|---|---|---|
| 20/12/2026 | Agregado | HERA | Rama `hera`: app para familia y amigos con un hilo de chat por persona, fotos y archivos de hasta 25 MB. | Hera (commit `30b7dbb`) |
| 20/12/2026 | Agregado | HERA | Contraseñas en Kyora y ubicación compartida. | Hera (commit `30b7dbb`) |
| 20/12/2026 | Modificado | HERA | Modo oscuro, paneles de Inicio, mensajes y televisión preferida (tercera y cuarta tanda). | Sin commit |
| 20/12/2026 | Pendiente | HERA | Ejecutar `hera.sql` en Supabase, desplegar `admin-users` y probar con el teléfono. | Pendiente |
| Fecha por confirmar | Agregado | Respaldo | Respaldo del trabajo previo a HERA (commit `7e57755`). | Hera |

---

## Resumen por tipo

- **Agregado:** puente con Claude en el escritorio y el móvil, Control del escritorio con consola y televisiones, contactos, Uso de datos, calendario con rutinas, gestos, HERA, mapa y chat familiar en el escritorio, holograma del centro y servicio familiar.
- **Modificado:** reactor, fondo, columnas del escritorio, notas, música, calendario, archivos del móvil, inicio y control del móvil.
- **Mejorado:** lectura de mensajes solo con el escritorio a la vista, motivo de la falta de conexión del Server, reconexión de notas, rediseño por etapas del móvil.
- **Eliminado:** niveles de la torre, paneles `filesPanel` y `featuredPanel`, la lechuza, la asistente Nika, la vista vertical de Notas, KyraFamily y Merida, y las tareas de la PC.
- **Borrado o movido:** archivos de `scripts/`, `Server/supabase/` y `Docs/`, que ahora están en `docs/`. Los archivos de fuentes de la PC (`ui/assets/fonts/`) están en `platform/desktop/kyora/ui/assets/fonts/` con nombres en camelCase. Confirmado: solo cambiaron de nombre.

## Cosas por verificar antes de dar esta versión por cerrada

- Confirmado: los archivos de `scripts/`, `Server/supabase/` y `Docs/` están en `docs/` y `server/`; `Outfit_Complete` está en `globalAssets/Outfit_Complete/outfitComplete/`.
- Confirmar que `platform/mobile/lib/KYORA/` y `lib/HERA/` contienen todos los archivos que antes estaban en `lib/`.
- Revisar las fechas de los cambios de móvil, que salen de las notas de trabajo y no del historial de `git`.
