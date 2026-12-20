# Mobile · la app del móvil (Android) de Kyora

**Kyora Mobile** (antes «Kyra»): tu música, tus archivos con la PC y la nube, el calendario y los avisos de Claude Code, en el teléfono y **siempre en horizontal**. Usa **tu misma cuenta de Supabase** que la PC; la PC se identifica como `pc` y el móvil como `movil`.

```
Kyora (PC)  ──►  Supabase (base de datos + archivos + tiempo real)  ──►  Mobile (móvil)
            ◄──                                                     ◄──
```

Solo entran **cuentas de administrador verificadas**. Cualquier otra se rechaza y se le cierra la sesión.

Este proyecto compila **dos apps**:

| App | Para quién | Código | Cómo se compila |
|---|---|---|---|
| **Kyora Mobile** | El administrador | `lib/KYORA/` | `scripts\Mobile\compilar_admin.bat` → `KyoraMobile.apk` |
| **HERA** | Familia y amigos | `lib/HERA/` (usa lo compartido de `lib/KYORA/`) | `scripts\Mobile\compilar_hera.bat` → `HeraMobile.apk` |

## Cómo se ve

Estilo **holograma**: fondo azul marino con líneas de barrido, tarjetas cuadradas de esquinas redondeadas con un filo luminoso, iconos propios de trazo y rótulos en mayúsculas anchas (Orbitron). No hay fondo de pantalla que elegir. La app va siempre en su azul (ya no se tiñe con la portada de lo que suena).

- Arriba a la izquierda, siempre, **KYORA ECOSYSTEM** (tocarlo vuelve al inicio), la hora y la sección abierta; a la derecha, la **campana de avisos** (con los iconos de las apps que tienen notificaciones), Wi-Fi, datos, BT y batería.
- **Avisos**: las notificaciones del teléfono y los de la propia app (subidas, errores…) salen arriba en una **tarjeta flotante** que se va sola a los pocos segundos (o deslizándola / con su ✕) y quedan en la campana; tocarla abre la lista (abrir, quitar uno, borrar todo). Las del teléfono necesitan activar «Kyora: notificaciones en la app» en Ajustes › Acceso a notificaciones (la lista lleva ahí con «Activar»).
- **Teclado dividido**: en cualquier campo sale el teclado de Kyora, media teclado a cada lado y en el centro **solo el texto que se escribe** (fondo opaco). Mantener una vocal da su acento (á, é…, ñ en la n); dos espacios ponen «. »; ⇧ dos veces fija las mayúsculas; abajo del texto, mover el cursor, copiar, pegar y cerrar. «Atrás» lo cierra.
- Abajo en el centro, siempre, la **barra de 6 apps** que eliges, pegada al borde de abajo sobre una **base de luz** y con su **reflejo**; cada app lleva un icono del **paquete de iconos de Mobile** (el que le pusiste o el que le va por su nombre). Se cambian en Config › Barra de apps; mantener la barra abre el reactor.
- Fuera de Music, si hay una canción cargada, su **ficha** abajo a la izquierda: tocarla vuelve a Music.
- El inicio son **solo las fichas de las funciones** (cada una, un recuadro transparente con su icono y, abajo, una banda con su nombre; las líneas del fondo pasan por encima de todo menos del nombre): **Calendar, Notes, Music, Archivos, Servidor, Claude, Familia, Contactos y Config**, más **Control** (la PC y las televisiones). Al cambiar de pantalla, los componentes de la que se va **se van hacia sus bordes** y los de la que llega vienen desde los suyos; los títulos se **descifran** letra a letra y los modelos se **proyectan como un holograma**. **Notes** guarda las notas solo en el teléfono, agrupadas en **cápsulas** y con **páginas**; se pueden dictar por voz (también sin internet), subir al servidor como `.md` (el mismo botón la quita después), actualizar allí, y cada Subir/Actualizar deja una versión en su **historial** (se puede restaurar, borrar una o vaciarlo). El teclado de Kyora tiene un micrófono para dictar en cualquier campo. En las esquinas de abajo hay dos botones invisibles: el de la izquierda retrocede y el de la derecha regresa a la sección de la que retrocediste.

## Gestos (en cualquier sección)

| Gesto | Qué hace |
|---|---|
| **Deslizar hacia arriba** (en el inicio) o **sobre la barra de abajo** (desde cualquier pantalla) | La **lista de todas las apps**, a **pantalla propia** (fondo opaco; la barra de arriba dice «APPS»; hacia abajo la cierra). El riel A–Z de la derecha filtra por letra. **Dos toques en una zona vacía** crean una **división** con el nombre que quieras; mantén una app y suéltala sobre una división para meterla (o mantenla sin moverla para su menú). |
| **Mantener un momento la barra de abajo** (cualquier punto: iconos, huecos o esquinas) | El **reactor**: un semicírculo pegado al borde con el **brillo** (arco de arriba) y el **volumen** (arco de abajo) para arrastrar, los botones de Wi-Fi, datos, BT, linterna, brillo automático y red, la batería en el núcleo y, a la izquierda, toda la telemetría (nombre y señal del Wi-Fi, IP, compañía, temperatura de la batería, RAM, almacenamiento, servidor, clima). El brillo de todo el teléfono necesita el permiso «Modificar ajustes del sistema» (el reactor lleva ahí con «Permitir»); sin él solo cambia dentro de Kyora. |
| «Atrás» | Cierra lo de encima, luego lo abierto en la sección, luego vuelve al inicio. |

Dentro de una lista o un carrusel el deslizamiento mueve la lista; desde la barra de apps, la de arriba o los fondos, abre lo de arriba.

**Config › Gestos** tiene un interruptor por cada gesto (agrupados por sección), todos encendidos de serie. **Selección con dos dedos:** en Archivos, Música y Notas, pasa dos dedos sobre las filas y se eligen las que van pasando; después la barra de arriba mueve, borra o sube las elegidas. En Música, «⋯» de Favoritas tiene **Mover todas a un álbum**.

## Las secciones

| Sección | Qué |
|---|---|
| **Calendar** | La fecha y el clima, el mes en cuadrícula y, a la derecha, pestañas que se cambian deslizando: la Agenda del día por horas (eventos, recordatorios, tareas y hábitos con hora como tarjetas en su hora; la línea de la hora actual), Hábitos (con rutinas de pasos), Recordatorios y Tareas (con hora y subtareas), todo ordenado por lo que vence antes. Tocar una hora crea un evento; tocar uno lo edita o lo borra. Se guarda en el teléfono y se sincroniza con Supabase (necesita `Server\supabase\calendar.sql`). |
| **Music** | A la izquierda, los **discos de los álbumes en una ruleta 3D** que se gira deslizando; el disco del álbum que suena **gira** y lleva el avance en el borde. Tocar el centro del disco lo pone, lo pausa o lo reanuda; un toque en un costado pasa a la anterior o a la siguiente; mantenerlo abre las opciones del álbum. A la derecha, un panel con pestañas **Álbum · Favoritas · Enviadas** (las del servidor y las sueltas de la carpeta). **Mover** una enviada a un álbum la guarda allí en el teléfono y la **borra del servidor**. Todas las opciones (canción, álbum, mover, velocidad y tono) se abren dentro de ese panel. Al entrar empieza a sonar sola («Reproducir al entrar», en Config). |
| **Archivos** | Las carpetas del **teléfono**. A la izquierda, bajo la marca, el rótulo **LOCAL** (tocarlo cambia al servidor) y las carpetas principales (almacenamiento interno, tarjeta y favoritas; dentro de una, ella y las de su nivel); a la derecha, la lista de la carpeta; en el centro, el modelo del teléfono y, al tocar un archivo, su vista (imagen, PDF, texto/.md, vídeo, audio). **Mantener** un archivo enseña su información y acciones (compartir, subir al servidor, nombre…). |
| **Servidor** | Lo mismo con los archivos del **servidor** (Supabase): a la izquierda Servidor y Música (dentro, sus tipos), el modelo del servidor en el centro; en la información, en qué dispositivos está cada uno, abrir, bajar y borrar; arriba de la lista, subir y **enviar a la PC**. Tocar **SERVIDOR** vuelve a Local. |
| **Claude** | Claude Code de tu PC, **un chat por proyecto**. A la izquierda, **si la PC está encendida o apagada** y qué hace Claude, y los **proyectos abiertos**. «+» enseña las carpetas de la PC **en el panel del chat**: eliges una y se abre su proyecto principal (de `kyora\Platform\Mobile` se abre `kyora`); «Nueva carpeta» crea uno; mantener un proyecto lo quita de la lista. Todo lo del proyecto y sus subcarpetas va a su único chat (se sigue el último de la PC). En el compositor, el **modelo** (se recuerda) y **«@»** para mencionar una carpeta o un archivo. Con **«Control móvil»** encendido, el prompt entra en la sesión si la PC la sigue; si no, **Kyora de escritorio retoma el chat en segundo plano**. Los permisos se contestan con **Aceptar / Denegar / En la PC**; la papelera borra todos los mensajes. Necesita `Server\supabase\claude.sql` y `puente.sql` y los hooks de `Platform\Desktop\tools\instalar_hooks_claude.py`. |
| **Contactos** | La agenda del teléfono: buscar, llamar, abrir WhatsApp y marcar quién es usuario de Kyora. |
| **Control** | Maneja por la **Wi-Fi** la PC y las **televisiones** (sin Supabase). Al entrar salen los **dispositivos** (la PC y las teles que se encuentran solas) como **hologramas** que giran, con su **nombre debajo** y cómo están; se toca uno y la pantalla se adapta. **PC**: consola de botones y dial (riel **INICIO · programa de delante · APPS · VENTANAS · TECLAS**; INICIO = los 4 niveles de la PC, tus favoritas y lo básico de ventana; botones por atajos en Bloc de notas, VS Code, Explorador y navegador; dial de scroll/volumen/brillo; barra para escribir en la PC con el teclado de Kyora; ventanas con cuadrícula 4×3 en vivo). **Tele (LG webOS)**: **MANDO · APPS · CANALES · PRESENTAR**; encender/apagar (Wake-on-LAN), volumen, canales, flechas y OK, reproductor, apps (Netflix, YouTube, Spotify…), entradas, escribir en la tele y **modo presentación** (**Transmitir** del sistema o el **espejo de Kyora**). **Tele (Google TV: TCL y otras)**: **MANDO · APPS**; la primera vez la tele enseña un **código de 6 letras y números** que se escribe en el móvil. No da lista de canales ni admite presentar; la entrada (HDMI) se cambia con el botón «Entrada»; para encenderla apagada necesita tener activo el «Arranque rápido» o la red en reposo. Hay que estar en la **misma Wi-Fi**; la PC pide permitir a Kyora en el firewall y la tele pregunta «¿Permitir?» la primera vez (ver `Docs/Bridge-PC-Mobile.md` §10 y `Docs/Mobile-Features-Kyora.md` §8b). |
| **Familia** | El chat con quienes usan **HERA**: a la izquierda cada persona con lo que falta por leer, a la derecha la conversación (texto, fotos y archivos; mantener un mensaje tuyo lo borra). Avisa en el teléfono cuando escriben. Necesita `Server\supabase\hera.sql`. |
| **Config** | Cuenta, barra de apps, **iconos**, pantalla de inicio (launcher), gestos, **uso de datos** (qué se pausa con datos móviles), clima, música, servidor (límites del plan), carpeta local, contraseñas (bóveda cifrada) y usuarios. |

## Iconos de las apps

Mobile trae un **paquete de 45 iconos** de trazo en su estilo (teléfono, mensajes, correo, cámara, mapas, juegos, banco, viajes, herramientas…). Mantén una app en la cuadrícula (o un lugar de la barra de abajo) → **Cambiar icono…** → elige uno; «Original» devuelve el de siempre y «Sugerido» pone el que le va por su nombre. En Config › Iconos, **«Usar el paquete en todas las apps»** pone el sugerido en las que no elegiste y «Quitar los iconos elegidos» deshace lo hecho a mano.

## Barras de Android

La barra de estado y la de gestos de Android van **ocultas**: salen unos segundos al deslizar desde el borde de arriba (o de abajo) y se esconden solas. Mobile las vuelve a esconder al volver de otra app y al cerrar el teclado. Con el teclado abierto (escribiendo un prompt) también se quitan las barras de Mobile para que quepa el campo.

## Instalar en tu teléfono

1. En la PC, ejecuta **`scripts\Mobile\compilar_movil.bat`**. Crea **`Platform\Mobile\KyoraMobile.apk`** (la primera vez tarda varios minutos).
2. Pasa el APK al teléfono (cable, Drive, correo…) y ábrelo. Android pedirá permiso para instalar apps desconocidas.
3. Entra con **el mismo correo y contraseña** que pusiste en `Server\supabase\.env`.
4. Para el calendario, ejecuta una vez `Server\supabase\calendar.sql` en el SQL Editor de Supabase.

Si en el teléfono sigue la app anterior (KyraAdmin), se actualiza encima: el identificador (`com.kyora.kyora_chat`) no cambia y se conservan tus datos.

## HERA (familia y amigos)

Estilo claro, crema y vino, **en vertical**. Los bocetos están en `docs\Kyora Mobile Screen Sketches - HERA Initiative\`.

| Pantalla | Qué hace |
|---|---|
| **Acceso** | Usuario y contraseña una vez (y, en una cuenta nueva, el código de 6 dígitos). Después funciona sin internet. |
| **Todo** (inicio) | Lo que suena, el último mensaje, recordatorios con aviso y lo más reciente del teléfono. |
| **Chats** | Una sola conversación, con el administrador: texto, fotos y archivos (25 MB). Sin red, esperan y salen solos. |
| **Música MP3** | Las carpetas del teléfono y el reproductor; **Recién descargadas** son las que envía el administrador, para moverlas a una carpeta. |
| **Imágenes** y **Archivos** | Todo lo del teléfono, con compartir, copiar, duplicar, mover, renombrar y eliminar. |
| **Buscar** | Apps, archivos, imágenes, canciones y mensajes. |
| **TV** | Solo televisores (LG y TCL/Google TV): buscar o vincular por IP, mando, apps con teclado y «solo control». Nunca la PC. |
| **Configuración** | Modo sin conexión, sincronizar con Wi-Fi, carpeta de MP3, permisos, caché, avisos, PIN para abrir archivos, respaldo y cerrar sesión. |

**Para dársela a alguien:** ejecuta una vez `Server\supabase\hera.sql`; crea su cuenta de visitante en Kyora (Config › Usuarios) y pásale `HeraMobile.apk`. Los avisos del chat llegan mientras HERA esté abierta o escuchando en segundo plano (no hay notificaciones push).

### Cuentas y contraseñas (Kyora, Config › Usuarios)

Creas la cuenta con un **usuario o un correo** y la contraseña; la persona entra en HERA con eso y, la primera vez, con el código de 6 dígitos. Cada cuenta enseña su correo y su contraseña (oculta hasta tocar el ojo) y se puede **Cambiar contraseña**. Las cuentas creadas antes de esto salen como «no guardada» hasta que les pongas una. Para verlas, `hera.sql` guarda una copia **legible** que solo lee tu cuenta de administrador: quien entre en ella o en tu proyecto de Supabase las ve todas, así que conviene que sean contraseñas que no usen en otro sitio. Los correos propios (no `@kyra.local`) necesitan volver a desplegar la función `admin-users`.

### Ubicación en tiempo real

La primera vez que alguien entra en HERA, se le avisa de que **la ubicación se usa para rastreo** y se le pide permiso. Si acepta, la ves en Kyora en **Config › Usuarios › Ubicaciones** (mapa y lista, al momento). El teléfono la manda al moverse y al menos una vez por minuto, también con HERA cerrada, con un aviso fijo en sus notificaciones. Solo se guarda la última posición. La persona puede dejar de compartir en Configuración (se borra del servidor).

* Con **«Permitir todo el tiempo»** vuelve a arrancar sola tras reiniciar el teléfono; sin él, al abrir HERA.
* Algunos teléfonos (Xiaomi, Huawei, Oppo…) cierran apps en segundo plano: en ese caso hay que quitarle a HERA la optimización de batería en los ajustes de Android.
* «Sin señal hace…» significa que ese teléfono está apagado, sin red o con la app cerrada por Android.

## Desarrollar

Necesita **Flutter 3.47** o posterior (Dart 3.13.7), **Java 17** y el **SDK de Android** (plataforma 36, build-tools 36.0.0 y NDK 28.2.13676358). En esta PC están en `%LOCALAPPDATA%\kyora-tools` (`v3.47.9\flutter`, `jdk-17`, `android-sdk`); los scripts de `scripts\Mobile` los encuentran solos.

El código de la PC (Kyora de escritorio) está en `Platform\Desktop`.

El APK de *release* se firma con la llave de depuración de la PC (`%USERPROFILE%\.android\debug.keystore`). **Guarda una copia de ese archivo**: un APK firmado con otra llave no se instala encima del que ya tienes.

- Teléfono por USB: activa *Depuración USB* y ejecuta `scripts\Mobile\iniciar_movil.bat` (`-d <id>` si hay varios). HERA: `flutter run --flavor hera -t lib/HERA/main.dart --dart-define-from-file=env.json`.
- Las pruebas de HERA están en `test/HERA/` (pantallas en vertical, mover/copiar/borrar, chat y la tele Google TV falsa).
- `flutter analyze` y `flutter test` desde `Platform\Mobile` (sin red). Las pruebas de pantalla usan un teléfono en horizontal de 873 × 393 (`useLandscape` en `test/sections.dart`). Las pruebas en vivo necesitan `KYORA_LIVE=1` y usan tu Supabase real.
- `env.json` (URL y clave pública) lo genera `scripts\Mobile\preparar_movil.bat` y no se sube a git.

| Carpeta | Contenido |
|---|---|
| `lib/KYORA/ui/holo/` | El estilo holograma: colores y letras (`holo.dart`), fondo, tarjetas, iconos propios, iconos de apps teñidos, menús y la proyección isométrica. |
| `lib/KYORA/ui/mobile_shell.dart` | El contenedor: barra de arriba, inicio, barra de apps, ficha de lo que suena y gestos. |
| `lib/KYORA/ui/apps/`, `lib/ui/status/` | La cuadrícula de apps, el reactor y los iconos de estado de la barra de arriba. |
| `lib/KYORA/ui/widgets/edge_motion.dart` | El cambio de pantalla: componentes hacia los bordes, textos que se descifran y modelos en holograma. |
| `lib/KYORA/ui/calendar/`, `music/`, `server/`, `chat/`, `config/` | Las secciones. |
| `lib/KYORA/data/`, `lib/KYORA/state/` | Contrato con Supabase, almacenes locales y controladores. |
| `lib/HERA/` | La app HERA: `theme/`, `data/`, `state/` y `ui/`. |
| `android/` | `MainActivity.kt` (música, apps, sistema, Vault) y `ListenService.kt` (escuchar los avisos en segundo plano). |

El contrato con Supabase está en `Server\supabase\MODELO.md` y `endpoints.md`.

## Si algo no va

| Síntoma | Qué hacer |
|---|---|
| «Correo o contraseña incorrectos» | Usa el usuario de *Authentication > Users*. |
| «Mobile es solo para cuentas de administrador» | Entra con la cuenta de administrador. |
| «Falta crear la base de datos» | Ejecuta `Server\supabase\schema.sql` en el SQL Editor. |
| «Falta crear el chat familiar» | Ejecuta `Server\supabase\hera.sql` en el SQL Editor. |
| «Falta crear el calendario» | Ejecuta `Server\supabase\calendar.sql` en el SQL Editor. |
| «Esta app se compiló sin los datos de Supabase» | Ejecuta `scripts\Mobile\preparar_movil.bat` y vuelve a compilar. |
| «Sin conexión» | Revisa internet; la app reintenta sola. |
