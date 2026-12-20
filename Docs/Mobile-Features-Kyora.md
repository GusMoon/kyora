# Kyora Mobile · Lista de funciones

Funciones que la app móvil (Android, Flutter) tiene hoy. Se mantiene en `Platform/Mobile` y se conecta a la misma cuenta de Supabase que la PC.

Solo entran cuentas de administrador verificadas.

---

## 1. Acceso y cuenta

- Inicio de sesión con correo y contraseña de Supabase.
- Rechazo de cuentas que no son de administrador (se cierra la sesión).
- Cerrar sesión y volver a entrar desde Config › Cuenta.
- Ver el rol y el usuario actual en Config › Cuenta.
- Bloqueo de la app con PIN (de 4 a 8 cifras): crear, cambiar, quitar y bloquear ahora (Config › Bloqueo).
- Bloqueo de la pantalla del teléfono desde la app o por voz (requiere activar el servicio de accesibilidad de Kyora).
- Gestión de usuarios y estado en línea (Config › Usuarios).

## 2. Navegación y shell

- Pantalla de inicio con **solo las fichas de las funciones** (recuadro transparente con el icono y una banda abajo con el nombre): **Calendar, Notes, Music, Archivos, Servidor, Claude, Contactos, Config** y **Control** (la PC y las televisiones).
- Cambio de pantalla: los componentes se van hacia sus bordes y los nuevos llegan desde los suyos; los títulos se descifran letra a letra y los modelos se proyectan como un holograma.
- Barra superior con «KYORA ECOSYSTEM» (vuelve al inicio), la hora, la sección abierta y los iconos de estado.
- Barra inferior con **6 apps favoritas**, pegada al borde de abajo sobre una base de luz y con su reflejo; cada app con un icono del paquete de Mobile. Se cambian en Config › Barra de apps.
- Ficha de la canción que suena, abajo a la izquierda; tocarla vuelve a Music.
- Botón «Atrás» y botón de «Regresar» en las esquinas inferiores.
- Gestos:
  - Deslizar hacia arriba → lista de todas las apps, con filtro A–Z. **Es una pantalla propia** (fondo opaco del holograma, la barra de arriba dice «APPS»): ya no se ve la sección de debajo.
  - **Deslizar hacia arriba sobre la barra de abajo** → la misma lista, **al instante y desde cualquier pantalla** (hacia abajo la cierra). Se apaga en Config › Gestos.
  - Dos toques en zona vacía → crear una división (carpeta) con nombre.
  - Mantener una app en la cuadrícula → menú (cambiar icono y demás).
- Pantalla de inicio (launcher): puede configurarse como launcher predeterminado del teléfono (Config › Pantalla de inicio).
- Gestos configurables (Config › Gestos): un interruptor por cada gesto de la app, agrupado por sección. Todos vienen encendidos.
- Selección múltiple con dos dedos en Archivos, Música y Notas: pasar dos dedos sobre las filas las elige; la barra de arriba cuenta las elegidas y ofrece sus acciones (mover, borrar o subir al servidor, según la sección). Tiene su propio interruptor.
- Las barras de Android que se ocultan al deslizar desde el borde son del sistema: Kyora no las puede apagar.
- Barras de Android ocultas: aparecen al deslizar desde el borde y se esconden solas.
- Estilo holograma, siempre en su azul (ya no se tiñe con la portada de lo que suena).
- Mantener un momento cualquier punto de la barra de abajo (iconos, huecos o esquinas) → **reactor** (ver la sección 12).
- **Teclado dividido** propio en todos los campos: media teclado a cada lado y en el centro solo el texto que se escribe, sobre fondo opaco. Acentos manteniendo la vocal, «. » con dos espacios, mayúsculas automáticas al empezar frase, ⇧ fijo con dos toques, números y signos (?123), mover el cursor, copiar, pegar y cerrar. Arriba a la derecha del centro, un **micrófono** para dictar en cualquier campo (no en contraseñas): escribe lo que oye donde está el cursor, se puede usar las veces que haga falta y se apaga al tocarlo otra vez o al escribir. «Atrás» lo cierra.
- **Avisos dentro de la app**: campana en la barra superior con los iconos de las apps que tienen notificaciones y el número de avisos; tarjeta flotante arriba al llegar uno (se va sola o se quita deslizándola o con ✕); lista con abrir, quitar y borrar todo. Incluye las notificaciones del teléfono (con el acceso a notificaciones activado) y los avisos de la propia app, que ya no salen abajo.

## 3. Apps del teléfono

- Ver la lista de apps instaladas.
- Abrir una app desde la cuadrícula, la barra o por voz («abre …»).
- Añadir apps a la barra y a divisiones; reordenar y quitar.
- Cambiar el icono de cada app (paquete de 45 iconos de trazo, icono sugerido, o el original).
- Opción «Usar el paquete en todas las apps» y «Quitar los iconos elegidos» (Config › Iconos).
- Ver los detalles de una app en los ajustes de Android.

## 4. Calendar

- Vista de mes en cuadrícula con la fecha de hoy.
- Clima del día en la cabecera.
- Vista de día por horas con la línea de la hora actual.
- Crear, editar y borrar eventos (tocar una hora crea un evento; tocar un evento lo edita).
- Sin lista de calendarios (trabajo, escuela…): todos los eventos se ven siempre.
- Deslizar a la izquierda sobre el panel de la derecha pasa a la siguiente pestaña (Agenda → Hábitos → Recordatorios → Tareas); a la derecha, a la anterior.
- Agenda del día: los recordatorios, las tareas con hora y los hábitos con hora salen como **tarjetas en su hora exacta**, junto a los eventos; lo que no tiene hora queda arriba.
- Todo va en orden: primero lo que se debe cumplir antes (por día y hora; lo que no tiene hora, al final).
- Agenda:
  - **Hábitos**: días asignados, hora opcional, aviso, racha y casilla del día actual. **Rutinas**: pasos (sub-hábitos) que se marcan uno a uno; al marcarlos todos, el hábito queda hecho ese día.
  - **Recordatorios**: con fecha y hora.
  - **Tareas**: con fecha límite y hora opcionales; quitar las hechas. **Subtareas**: al marcarlas todas, la tarea queda hecha.
- Sincronización con Supabase (requiere `Server/supabase/calendar.sql`); también se guarda en el teléfono.

## 5. Notes

- Crear, editar y borrar notas. Se guardan solo en el teléfono.
- **Cápsulas**: espacios con nombre (Kyora, Ideas…) que agrupan varias notas; «General» guarda las sueltas. Se crean con «+», se renombran o borran manteniendo pulsado (al borrar una, sus notas pasan a General) y una nota se mueve de cápsula tocando su cápsula, abajo a la derecha.
- **Páginas**: cada nota tiene una o varias páginas con su título. El índice va arriba a la derecha, bajo los botones: una sobre otra, solo su título, la abierta encendida y «+ PÁGINA» al final (mantener una la borra). Al subirla, cada página es una sección `##` del `.md`.
- Botones arriba a la derecha del título: dictar · **Subir** / **Quitar del servidor** · **Actualizar** · **Historial** · Borrar.
  - Subir y Quitar son el mismo botón: mientras la nota está en el servidor, quitarla la borra de allí y la deja en el teléfono; después se puede volver a subir.
  - Actualizar sale solo si la nota cambió después de subirla: sube la nueva y borra la anterior.
  - El icono de servidor sale junto al título y en la lista mientras la nota esté de verdad en el servidor.
- **Historial**: cada Subir/Actualizar guarda una versión (hasta 50 por nota); se ve su contenido y se puede restaurar (la actual se guarda antes), borrar una versión (botón o mantenerla pulsada) o vaciar todo el historial (con confirmación; la nota no cambia).
- Dictado por voz (micrófono): se apaga al volver a tocarlo y, sin internet, usa el reconocimiento del propio teléfono (necesita el español sin conexión; en Android 13+ lo pide descargar solo).

## 6. Music

- Sin barra abajo: a la izquierda, los **discos de los álbumes en una ruleta 3D** (anillo horizontal) que se gira deslizando; tocar un disco de atrás lo trae delante. Solo salen los álbumes (carpetas de primer nivel).
- El disco del álbum que suena **gira** mientras suena y lleva el avance en el borde; debajo, el título y el tiempo.
- Toques en el disco de delante: el centro lo pone (si no suena) o pausa/reanuda; el tercio izquierdo, anterior; el derecho, siguiente. Mantenerlo abre las opciones del álbum.
- Al entrar puede empezar a sonar una al azar («Reproducir al entrar», en Config).
- Panel derecho con pestañas: **Álbum** (las canciones del disco de delante), **Favoritas** y **Enviadas** (las que llegan del servidor y las sueltas en la carpeta raíz). Tocar una la pone; mantenerla abre sus opciones.
- Todas las opciones se abren **dentro del panel**, con las mismas filas que las canciones y «‹» para volver:
  - Canción: poner ahora, favorita, mover a un álbum, cambiar nombre y borrar del teléfono (borra el archivo y deja de salir en la lista).
  - Álbum: aleatorio del álbum o de todo, repetir (no → todo → una), velocidad y tono, portada, renombrar, nuevo álbum, carpeta de la música, volver a leer y borrar.
  - Mover: la lista de álbumes con su portada y número de canciones, más «Nuevo álbum».
- **Mover una enviada a un álbum** la baja, la guarda en esa carpeta del teléfono y la **borra del servidor**. Si la cuenta no puede borrarla (solo el administrador), queda marcada como recibida. Ya no se guardan solas: esperan en Enviadas.
- Favoritas: «⋯» → **Mover todas a un álbum** (las enviadas se guardan allí y se borran del servidor).
- Dos dedos sobre las canciones: las elige; la barra de arriba cuenta, mueve o borra las del teléfono.
- Carpeta de la música (Config › Música): leer, crear carpetas y mover/borrar canciones.
- Duración y carátula de cada canción (lectura de metadatos).
- Reproducción en segundo plano con controles en la notificación.
- Visualizador de niveles de audio (espectro).

## 7. Archivos y Servidor

- Dos fichas en el inicio: **Archivos** empieza en los archivos del teléfono y **Servidor**, en los del servidor.
- Mismo diseño en los dos, en tres partes:
  - **Izquierda**, justo debajo de «KYORA ECOSYSTEM»: el rótulo **LOCAL** (o **SERVIDOR**); tocarlo cambia al otro lado. Debajo, las carpetas principales con forma de carpeta (almacenamiento interno, tarjeta SD y favoritas; en el servidor, Servidor y Música). Dentro de una carpeta quedan ella y las de su mismo nivel, con la de arriba para volver.
  - **Derecha**: la lista de carpetas y archivos de la carpeta elegida.
  - **Centro**: el modelo del holograma (teléfono o servidor) girando. Tocar un archivo lo enseña ahí: imágenes, PDF (página a página), textos (.txt, .md…), vídeos y audios. **Mantener** un archivo enseña su información y sus acciones.
  - «Atrás» cierra lo del centro, después sube de carpeta y, en la raíz, sale.
- **Archivos** (teléfono):
  - Explorar carpetas del teléfono y elegir una carpeta con el selector.
  - Acceso a todos los archivos (permiso de Android).
  - Favoritas de carpetas (con prioridad y quitar).
  - Ver, compartir, renombrar, borrar y subir al servidor.
  - Traer archivos aquí (importar desde otras fuentes).
  - Volver a leer la carpeta.
- **Servidor** (Supabase):
  - Carpetas: Servidor y Música.
  - Abrir, bajar, borrar y subir archivos.
  - Subir archivos desde la galería, la cámara, el vídeo o cualquier archivo.
  - Enviar un archivo a la PC.
  - Volver a leer el servidor.
- Lo que no se puede ver en el centro (Word, comprimidos…) se abre con otra app; las imágenes también a pantalla completa.
- Límites del plan del servidor (Config › Servidor).

## 8. Claude (Claude Code de la PC)

- **Un chat por proyecto** (antes «Chat»): a la izquierda, el estado de la PC y **los proyectos abiertos**; nada más (sin «Mobile», «Desktop»… sueltos).
- **Abrir un proyecto** («+»): las carpetas de la PC salen **en el panel del chat**. Si eliges una carpeta de dentro de un repositorio (`kyora\Platform\Mobile`), se abre el proyecto principal (**kyora**). «Nueva carpeta» crea un proyecto nuevo. Sin proyectos abiertos, el panel ya enseña las carpetas.
- **Mantener un proyecto** → «Quitar de la lista» (no borra nada en la PC).
- Todo lo del proyecto y de sus subcarpetas va a **su único chat**; desde el móvil se sigue siempre el último chat de Claude Code de ese proyecto (sin lista de chats).
- **«@»** en el compositor: menciona una carpeta o un archivo del proyecto (pone `@ruta/relativa` en el mensaje).
- **Modelo**: se elige en el compositor (Por defecto, Fable 5.2, Opus 5.5, Sonnet 5.5, Haiku 5.5, Opus 5, Sonnet 5, Opus 4.8, Haiku 4.5) y se recuerda. Si el chat va con otro modelo, la PC lo reanuda con el elegido.
- Si la PC sigue el chat, el prompt entra cuando Claude termina su turno; si no, **Kyora de escritorio lo retoma (o abre el primero) en segundo plano**, sin ventanas: la respuesta llega al móvil.
- **Control móvil** (interruptor): permite mandar prompts desde el teléfono.
- Escribir o dictar un prompt; la respuesta de Claude vuelve como aviso «terminó».
- Responder a los permisos de Claude: **Aceptar**, **Denegar** o **En la PC** (cada proyecto marca cuántos esperan).
- **Papelera**: borra todos los mensajes (avisos, prompts y permisos) de todos los proyectos.
- Escuchar avisos en segundo plano (servicio `ListenService`).
- Requiere `Server/supabase/claude.sql`, `puente.sql` (otra vez, por los proyectos) y los hooks de `Platform/Desktop/tools/instalar_hooks_claude.py`.

## 8b. Control (manejar la PC y las televisiones)

- **Primera pantalla: DISPOSITIVOS.** Al entrar a Control salen, en una cuadrícula, **la PC y las televisiones que se encuentren en la misma Wi-Fi**, cada una como un **modelo de holograma** que gira despacio (un monitor con su torre; una tele plana con ondas de Wi-Fi) y, **debajo, su nombre y cómo está** (EN LÍNEA · APAGADA · SIN SEÑAL). «BUSCAR» vuelve a buscar (también busca solo al entrar). Control **se ve siempre** (ya no depende de que la PC esté encendida: la tele funciona sola). La PC apagada sale apagada y dice por qué; una tele recordada que no contesta se puede abrir igual, para **encenderla**.
- Se toca un dispositivo y **la pantalla se adapta**: la PC abre su consola (8b.1) y la tele su mando (8b.2). «‹ PC» / «‹ TV» (y «atrás») vuelven a los dispositivos.
- Hoy se maneja **LG webOS**; el móvil habla con cada marca por un «controlador» (`lib/data/tv/tv_driver.dart`) para poder añadir otras (Samsung, Roku, Android TV) sin tocar las pantallas. Todo va **por la red local**, sin Supabase.

### 8b.1 Consola de la PC

- Solo con la PC encendida. Habla con Kyora de escritorio **directamente por la Wi-Fi** (misma red).
- Es una **consola de botones y un dial** (como un Loupedeck): una **cuadrícula de botones con nombre** a la izquierda, un **dial** redondo a la derecha y una **barra de escribir** abajo. Al entrar **se conecta sola**; la barra de arriba se esconde (la de abajo se queda, es la navegación). Arriba, el **riel de pestañas**: **INICIO · [programa de delante] · APPS · VENTANAS · TECLAS** y el estado de la conexión.
- **INICIO**: fila 1 = los **4 niveles de la PC** (Básico, Chat, Archivos, Ajustes) y **Buscar**; fila 2 = tus **5 apps favoritas**; fila 3 = lo básico de la ventana de delante: **Mín, Máx, mitad izquierda, mitad derecha y Cerrar**.
- **Niveles**: tocar uno lo **abre en la PC** y el móvil enseña **sus tarjetas**; Ajustes › **Secciones** tiene un interruptor por sección de Kyora. «‹ INICIO» cierra el nivel.
- **Programa de delante**: la pestaña toma su nombre y enseña **botones propios por atajos de teclado** (Bloc de notas, VS Code, Explorador, navegador) y los comunes (Copiar, Pegar…); los que piden escribir **abren el teclado de Kyora**. El navegador además lee sus pestañas y resultados por accesibilidad.
- **Dial (siempre)**: girar mueve la **rueda del ratón** de la PC; tocar el centro cambia a **VOLUMEN** y **BRILLO**. Debajo: Esc, Tab y Enter.
- **Escribir en la PC**: la barra de abajo abre el **teclado de Kyora** y lo que escribes se ve en la PC al instante.
- **Apps**: favoritas primero, luego A–Z. **Ventanas**: tocar trae al frente; **mantener** abre una **cuadrícula 4×3** en vivo. **Teclas**: flechas, borrar, Supr, inicio/fin, página y Ctrl/Alt/Mayús.
- «Atrás» retrocede por capas (cuadrícula → nivel → INICIO → dispositivos). Avisa si no llega a la PC con un botón **Reintentar**.

### 8b.2 Mando de la televisión (LG webOS)

- **Encontrarla**: Mobile pregunta por la Wi-Fi (SSDP) y cada LG contesta con su nombre y dirección; las conocidas se recuerdan en el teléfono (con su clave y su MAC).
- **Emparejar** (solo la primera vez): la tele pregunta **«¿Permitir?»** en su pantalla; se acepta con su mando. Después conecta sola sin preguntar.
- **Riel**: **‹ TV · MANDO · APPS · CANALES · PRESENTAR** y la conexión. A la derecha, el **dial** (gira el **volumen**; tocar el centro cambia a **canal**) con Atrás, Inicio y OK. Abajo, **«Escribir en la tele»**: el teclado de Kyora escribe en la caja de texto que la tele tenga delante (buscador de Netflix, YouTube…) al instante.
- **MANDO**: **Encender/Apagar**, Silencio, Inicio, Atrás, Menú, Salir; la **cruz de flechas con OK**; balancines de **volumen** (con su nivel) y **canal**; y el reproductor (⏪ ▶ ⏸ ⏹ ⏩).
- **APPS**: las apps reales de la tele (Netflix, YouTube, Spotify…); tocar abre; **mantener** marca favorita (salen primero).
- **CANALES**: las **entradas** (HDMI…) y la lista de **canales**; tocar sintoniza. Si la tele no tiene lista de canales, lo dice.
- **Encender** una tele apagada: no tiene conexión, así que se le manda **Wake-on-LAN** con la MAC que aprendió la primera vez que conectó. Hace falta tener activado en la tele **«Encender por Wi-Fi»** (Ajustes › General › Dispositivos › Ajustes de conexión de la TV); si no hay MAC guardada, el botón dice cómo aprenderla (encenderla una vez con su mando y conectar desde aquí).
- **PRESENTAR** (mostrar el móvil en la tele y manejarlo desde el móvil): **Transmitir** (recomendado) abre la pantalla compartida de la tele y el panel de «Transmitir» de Android (Smart View / Miracast: fluido y con sonido); **Espejo Kyora** (respaldo) captura la pantalla, la sirve por la Wi-Fi y la tele la abre en su navegador (sin sonido y con algo de retraso, ~12 fps). Mientras se presenta, un punto en la pestaña lo avisa y **el mando sigue disponible** (volumen, pausar, parar).

## 9. Config

- **Cuenta**: ver usuario y rol, cerrar sesión.
- **Barra de apps**: elegir las 6 apps.
- **Iconos**: paquete de iconos y opciones masivas.
- **Pantalla de inicio**: launcher predeterminado.
- **Gestos**: ajustes de gestos.
- **Uso de datos**: qué se pausa cuando el teléfono usa **datos móviles** (ver la sección 12b).
- **Clima**: ajustes del clima (usa el permiso de ubicación).
- **Bloqueo**: PIN de la app y bloqueo inmediato.
- **Contactos**: permiso para leer los contactos.
- **Música**: carpeta de canciones y reproducción al entrar.
- **Servidor**: límites del plan.
- **Carpetas locales**: favoritas y acceso a todos los archivos.
- **Contraseñas**: abrir la bóveda.
- **Usuarios**: lista y estado en línea.

## 10. Contraseñas (bóveda cifrada)

- Desbloquear con una contraseña maestra (mínimo de caracteres configurado).
- Crear, editar y borrar entradas (servicio, correo, usuario, contraseña, URL y notas).
- Generador de contraseñas (longitud configurable y opción de símbolos).
- Cifrado local.

## 11. Contactos

- Sección propia en el inicio (antes era una pestaña del Chat).
- Ver los contactos del teléfono (con permiso).
- Llamar a un contacto.
- Abrir WhatsApp con un contacto.
- Vincular un contacto a un usuario de Kyora («Es usuario de Kyora…»), o marcar que no lo es.
- Sugerencias automáticas por nombre.

## 12. Estado del sistema

Iconos de estado en la barra de arriba: Wi-Fi, datos, Bluetooth y batería. El resto (clima, RAM, almacenamiento…) está en el reactor.

Accesos rápidos del sistema desde la app: Wi-Fi, Bluetooth, red, datos móviles, linterna, ajustes de accesibilidad.

**Reactor** (mantener un momento cualquier punto de la barra de abajo): semicírculo pegado al borde con el brillo (arco de arriba) y el volumen de la música (arco de abajo), hechos de segmentos que se encienden, para arrastrar; interruptores cuadrados con marcas de visor (Wi-Fi, datos, Bluetooth, linterna, brillo automático y ajustes de red); la batería en el núcleo, con un anillo que se llena; y, a la izquierda, la **telemetría como texto pegado, sin cajas ni rayas**: nombre, señal, velocidad, banda e IP del Wi-Fi, compañía y señal de datos (y si se sale por datos móviles con el ahorro activo), temperatura de la batería, RAM, almacenamiento del teléfono y del servidor y clima. **El Wi-Fi se lee del sistema de redes de Android** (no depende del permiso de ubicación): si está conectado pero Android no da el nombre, dice «Red conectada» con su IP y ofrece «Permitir ver el nombre» (el nombre sí necesita el permiso de ubicación); avisa si ese Wi-Fi no tiene salida a internet. El brillo de todo el teléfono necesita el permiso «Modificar ajustes del sistema»; sin él, solo cambia dentro de Kyora.

## 12b. Uso de datos (Config › Uso de datos)

Cuando el teléfono sale a internet por **datos móviles** (fuera de casa, sin Wi-Fi), Mobile deja **en pausa** lo que gasta internet y se pone al día solo al volver al Wi-Fi. Se detecta por la red activa de Android (se vuelve a leer cada pocos segundos) y no pide ningún permiso.

- **Ahorrar datos móviles**: interruptor general (encendido de serie). Apagado, todo usa internet como siempre.
- Una lista de funciones, cada una con su interruptor «seguir usándola con datos móviles»: **Servidor** (archivos de la nube, límites de Supabase, subidas), **Música de la nube** (lista, escucharla y guardarla), **Claude y la PC** (puente, permisos y avisos), **Calendario y notas** (subir y bajar), **Clima** y **Usuarios en línea** (presencia). De serie siguen **Claude, Calendario y notas y Clima**; **Servidor, Música de la nube y Usuarios en línea** quedan en pausa.
- Lo que se pausa **no se rompe**: se ve lo último que se bajó, lo ya guardado en el teléfono (música, notas, eventos) funciona siempre y los cambios hechos suben solos al volver el Wi-Fi. Las pantallas lo dicen («Datos móviles: en pausa para ahorrar…»).
- **Permitir ahora**: deja pasar todo hasta que el teléfono vuelva al Wi-Fi (y «Pausar» lo revierte).
- Al dejar de estar algo en pausa (vuelve el Wi-Fi o lo permites), esa función se pone al día en seguida.

## 13. Comandos de voz (micrófono)

Frases reconocidas en español:

| Tipo | Ejemplos |
|---|---|
| Hora y fecha | «¿qué hora es?», «¿qué día es?» |
| Linterna | «enciende la linterna», «apaga el foco» |
| Bloquear o apagar | «bloquea la pantalla», «apaga el teléfono» (abre el menú de apagado de Android) |
| Clima | «¿qué tiempo hace?» |
| Estado | «¿cuánta batería tengo?», «¿qué Wi-Fi?», «memoria» |
| Música | «pausa», «continúa», «siguiente», «anterior», «aleatorio» |
| Recordatorio | «recuérdame llamar a mamá mañana a las 5» |
| Tarea | «nueva tarea comprar pan», «nueva tarea … para mañana» |
| Secciones | «abre Music», «al inicio» |
| Apps | «abre WhatsApp» |
| Cancelar | «cancelar», «olvídalo» |

Las respuestas se leen en voz alta (síntesis de voz de Android).

## 14. Segundo plano y sistema Android

- Servicio de escucha de avisos de Claude (`ListenService`).
- Reproducción de música en segundo plano con controles en la notificación.
- Notificaciones locales (avisos de la agenda y de Claude).
- Alarmas programadas para recordatorios.
- Exención de optimización de batería (para que los avisos lleguen).
- Bloqueo de Wi-Fi mientras la app está en uso.
- Escucha de las notificaciones del teléfono (`KyoraNotificationListener`), si se activa en Acceso a notificaciones.
- Permisos: ubicación (clima), contactos, archivos, cámara, micrófono, notificaciones, acceso a notificaciones y modificar ajustes del sistema (brillo).

## 15. Requisitos y limitaciones

- **Solo Android**. No hay versión de iPhone.
- **Solo cuentas de administrador**.
- **Siempre en horizontal**.
- Base de datos de Supabase: ejecutar `Server/supabase/calendar.sql` (calendario y agenda), `claude.sql` y `puente.sql` (Claude).
- Notas: solo en el teléfono salvo que se suban al servidor.
- Claude: necesita la PC encendida y los hooks instalados para responder y enviar prompts.
- Compilar el APK: `scripts/Mobile/compilar_movil.bat`.
