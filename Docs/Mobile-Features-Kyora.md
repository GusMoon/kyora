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

- Pantalla de inicio con **solo las fichas de las funciones** (recuadro transparente con el icono y una banda abajo con el nombre): **Calendar, Notes, Music, Archivos, Servidor, Chat, Config** y **Control** (solo con la PC encendida).
- Cambio de pantalla: los componentes se van hacia sus bordes y los nuevos llegan desde los suyos; los títulos se descifran letra a letra y los modelos se proyectan como un holograma.
- Barra superior con «KYORA ECOSYSTEM» (vuelve al inicio), la hora, la sección abierta y los iconos de estado.
- Barra inferior con **6 apps favoritas**, pegada al borde de abajo sobre una base de luz y con su reflejo; cada app con un icono del paquete de Mobile. Se cambian en Config › Barra de apps.
- Ficha de la canción que suena, abajo a la izquierda; tocarla vuelve a Music.
- Botón «Atrás» y botón de «Regresar» en las esquinas inferiores.
- Gestos:
  - Deslizar hacia arriba → cuadrícula de todas las apps, con filtro A–Z.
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

- Dos fichas en el inicio, cada una abre directamente lo suyo (con su modelo de fondo).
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
- Visor de archivos: imágenes y vídeo, y apertura de otros tipos con las apps del teléfono.
- Límites del plan del servidor (Config › Servidor).

## 8. Chat (Claude Code de la PC)

- Conversación con Claude Code de la PC.
- Indicador de estado de la PC: encendida o apagada.
- Avisos por proyecto (sesiones de Claude Code).
- Elegir la sesión de destino: la primera disponible, o una sesión concreta (en espera, trabajando o inactiva).
- **Control móvil** (interruptor): permite mandar prompts desde el teléfono.
- Escribir o dictar un prompt; entra en Claude cuando termina su turno.
- Respuesta de Claude vuelve al Chat como aviso «terminó».
- Responder a los permisos de Claude: **Aceptar**, **Denegar** o **En la PC**.
- Copiar o borrar un aviso.
- Escuchar avisos en segundo plano (servicio `ListenService`).
- Requiere `Server/supabase/claude.sql`, `puente.sql` y los hooks de `Platform/Desktop/tools/instalar_hooks_claude.py`.

## 8b. Control (manejar la PC)

- Solo aparece con la PC encendida. Habla con Kyora de escritorio **directamente por la Wi-Fi** (misma red).
- Teclado curvo de dos partes: a la izquierda, comandos; a la derecha, caracteres.
- **Escribir en tiempo real** en la ventana activa de la PC: letras (con Ñ y acentos al mantener), números, símbolos, espacio, borrar, Enter, flechas, Mayús.
- Ctrl, Alt, Esc, Tab y Supr (Ctrl + letra = atajo, por ejemplo copiar o deshacer).
- **Volumen** (subir, bajar, silencio) y **brillo** (en pantallas de portátil), con el nivel en la regla del abanico.
- **Ventanas**: lista de todas, por escritorio, marcando las que se ven, las minimizadas y las ocultas en otro escritorio. Elegir una y: traer al frente, minimizar, maximizar, mitad izquierda o derecha, cerrar, o pasarla al escritorio anterior, siguiente o a uno nuevo.
- **Apps**: lista de las aplicaciones de la PC con índice A–Z; tocar una la abre.
- Avisa si no llega a la PC (otra red o firewall) con un botón **Reintentar**.

## 9. Config

- **Cuenta**: ver usuario y rol, cerrar sesión.
- **Barra de apps**: elegir las 6 apps.
- **Iconos**: paquete de iconos y opciones masivas.
- **Pantalla de inicio**: launcher predeterminado.
- **Gestos**: ajustes de gestos.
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

- Ver los contactos del teléfono (con permiso).
- Llamar a un contacto.
- Abrir WhatsApp con un contacto.
- Vincular un contacto a un usuario de Kyora («Es usuario de Kyora…»), o marcar que no lo es.
- Sugerencias automáticas por nombre.

## 12. Estado del sistema

Iconos de estado en la barra de arriba: Wi-Fi, datos, Bluetooth y batería. El resto (clima, RAM, almacenamiento…) está en el reactor.

Accesos rápidos del sistema desde la app: Wi-Fi, Bluetooth, red, datos móviles, linterna, ajustes de accesibilidad.

**Reactor** (mantener un momento cualquier punto de la barra de abajo): semicírculo pegado al borde con el brillo (arco de arriba) y el volumen de la música (arco de abajo) para arrastrar; botones de Wi-Fi, datos, Bluetooth, linterna, brillo automático y ajustes de red; la batería en el núcleo; y la telemetría completa: nombre, señal, velocidad, banda e IP del Wi-Fi, compañía y señal de datos, temperatura de la batería, RAM, almacenamiento del teléfono y del servidor y clima. El brillo de todo el teléfono necesita el permiso «Modificar ajustes del sistema»; sin él, solo cambia dentro de Kyora.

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
- Base de datos de Supabase: ejecutar `Server/supabase/calendar.sql` (calendario y agenda), `claude.sql` y `puente.sql` (Chat).
- Notas: solo en el teléfono salvo que se suban al servidor.
- Chat: necesita la PC encendida y los hooks instalados para responder y enviar prompts.
- Compilar el APK: `scripts/Mobile/compilar_movil.bat`.
