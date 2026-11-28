# Comandos de Kyora

Es la lista de todo lo que se puede hacer con el teclado y el ratón. Úsala como referencia para pedir cambios.

Los atajos se pueden cambiar en `%APPDATA%\Kyora\config.json` (sección `hotkeys`). Cada atajo apunta a una acción por su nombre (columna **Acción**).

## Atajos globales

Sirven en todos los escritorios y todos usan `Ctrl+Shift` (los `Alt+…` quedan libres para las apps).

| Atajo | Qué hace | Acción |
|---|---|---|
| `Ctrl+Shift+Espacio` | Buscador (ventana emergente en el centro); otra vez, lo cierra | `search.toggle` |
| `Ctrl+Shift+H` | El escritorio de Kyora al frente; otra vez, de vuelta atrás | `hud.toggle` |
| `Ctrl+Shift+T` / `Ctrl+Shift+N` / `Ctrl+Shift+C` | **Tareas** (abren **directo el tablero Kanban**) / **notas** / **chat**, en el buscador | `search.open_mode` |
| `Ctrl+Shift+←/→/↑/↓` | Mover la ventana con foco: se intercambia con la vecina de ese lado | `wm.move` |
| `Ctrl+Shift+Alt+←/→/↑/↓` | Orientación de la ventana con foco: la ventana grande del mosaico pasa a ese lado (`↓` otra vez la **minimiza**: espera en el escritorio de Kyora) | `wm.arrange` |
| `Ctrl+Shift+F` | Pasar el foco a la siguiente ventana del mosaico | `wm.focus_next` |
| `Ctrl+Shift+R` | **Reemplazar**: carrusel con las ventanas en espera; la elegida ocupa el sitio de la enfocada (ver abajo) | `switcher.toggle` |
| `Ctrl+Shift+W` | **Fondos de pantalla**: solo se ven los fondos y el escritorio; las flechas los cambian y los colores de Kyora los siguen (ver abajo) | `wallpaper.mode` |
| `Ctrl+Shift+E` | Nuevo escritorio (y se va a él, con el efecto holograma) | `desktop.create` |
| `Ctrl+Shift+RePág` / `Ctrl+Shift+AvPág` | Ir al escritorio anterior / siguiente: las ventanas aparecen como un holograma y una ventanita enseña los números | `desktop.step` |
| `Ctrl+Shift+X` | **Apagar, reiniciar o suspender** en el centro, con todo lo demás desenfocado (ver abajo) | `power.menu` |
| `Ctrl+Shift+Q` | Cerrar la ventana con foco | `wm.close` |
| `Ctrl+Shift+1` / `2` / `3` | Dejar 1, 2 o 3 ventanas en el mosaico (aparca las que sobran o trae las que esperan) | `wm.show_count` |
| `Ctrl+Shift+Alt+E` | Cerrar este escritorio: sus ventanas pasan al anterior | `desktop.close_current` |
| `Ctrl+Shift+Alt+X` | Cerrar todas las ventanas de todos los escritorios (cierre amable: las apps pueden preguntar si guardar) | `wm.close_all` |
| `Ctrl+Shift+M` | Música: abre su ventana con tus listas de YouTube; entra a una lista y **escucha** sus canciones sin bajarlas o **descárgalas** en MP3 a la carpeta Música | `music.panel` |
| `Ctrl+Alt+Shift+Q` | Salida de emergencia: devuelve todo a Windows y cierra Kyora | `app.release` |
| `Ctrl+Alt+Q` | Cerrar Kyora a mano (lo mismo). Solo con el `Alt` **izquierdo**: `AltGr+Q` sigue escribiendo `@` | `app.release` |

**La tecla Windows está bloqueada.** Kyora la traga entera mientras está abierta: no abre el menú de inicio ni forma ningún atajo de Windows (`Ctrl+Shift+E`, `Win+D`, `Ctrl+Shift+Tab`…). Tampoco funciona `Ctrl+Esc` (que abre el Inicio). La excepción es `Win+L` (bloquear el equipo): lo resuelve Windows antes que ningún programa y no se puede bloquear. Un atajo con `win` en `config.json` se rechaza y se avisa en el log. Ojo: Kyora se traga también `Ctrl+Shift+flechas` y `Ctrl+Shift+RePág/AvPág`, que editores y navegadores usan para seleccionar palabras o mover pestañas; cámbialos en `config.json` si te estorban.

**El mosaico siempre está activo.** Desde que abres un escritorio, las ventanas nuevas entran solas en un mosaico de hasta 3 (las demás esperan en el **escritorio de Kyora**); una ventana nueva ocupa el sitio de la que tiene el foco y esta pasa a la espera si ya hay 3. Cada escritorio tiene hasta **4 ejes** (ramas de trabajo): cada eje es su propio mosaico de máx. 3 ventanas con su espera. Solo se ve un eje a la vez (`Win+Shift+flechas` para pasar de uno a otro); los demás se ven en el mapa (`Ctrl+Shift+Tab`). Ya no hay pizarrón infinito ni ventanas libres.

**Dentro del panel de Ctrl+Shift+R** (se abre sobre la ventana con foco; opaco, una placa sólida sin transparencias; las capturas se ven nítidas y la elegida lleva un borde del color de Kyora):

| Tecla | Qué hace |
|---|---|
| `↑` / `↓` (o `K` / `J`, o la rueda) | Elegir otra ventana |
| `Enter` o clic | Ponerla en el sitio de la ventana enfocada: la que estaba ahí pasa a la espera |
| `Supr` | Cerrar la ventana elegida |
| `Esc` | Salir |

Si no hay ventanas fuera de la pantalla, el panel muestra "No hay ventanas fuera de la pantalla".

**Dentro del buscador:** escribe para buscar **ventanas, apps, carpetas y archivos** a la vez; `↑`/`↓` eligen, `Enter` abre y `Esc` cierra. Tres caracteres especiales acotan la búsqueda. Además:

| Escribe | Qué sale |
|---|---|
| `<texto` | **Solo aplicaciones** |
| `/texto` | **Solo carpetas**: las que se llaman así, en toda tu carpeta personal y tus otras unidades, con su ruta |
| `@texto` | **Solo archivos**, con su tamaño y su ruta |
| `Ctrl+Shift+T` | Tus tareas: directo el **tablero Kanban** (ver abajo) |
| `Ctrl+Shift+N` | Tus notas, con formato, en el mismo buscador, que se ensancha |

**Archivos (``/` y `@``, `/`, `@`):** en el árbol, `→` despliega una carpeta, `←` la pliega (o sube a la de arriba), `Enter` en un archivo lo abre con su programa y `Ctrl+Enter` abre la carpeta en el Explorador de Windows. En los resultados de `/`, `Enter` abre esa carpeta como árbol. Para buscar rápido, Kyora guarda un índice de tus carpetas y archivos (sin AppData, `.git`, `node_modules`, entornos de Python ni lo oculto) que rehace cada 15 minutos; al arrancar tarda unos segundos.

**Tareas (`Ctrl+Shift+T`):** abren **directo el tablero Kanban**, que es lo único que hay (ya no existe la lista cronológica). El buscador se ensancha y su campo de arriba, con el cursor ya puesto, **solo sirve para crear una tarea nueva**: escribes el nombre y `Enter` la crea y la abre. Si no escribes nada, el tablero se recorre con el teclado como siempre.

Cuatro columnas, **Pendiente · En proceso · En revisión · Finalizada**, con tarjetas pequeñas (título, etiquetas, fecha y subtareas). Si una columna tiene más tareas de las que caben, **se desplaza con la rueda** (sin barra) y sus bordes se oscurecen mientras tanto, para que nada se vea cortado en seco; el efecto se desvanece al parar. El **+** de cada columna crea una tarea con ese estado.

Comandos de esta sección (solo valen aquí; también están en Configuración › Atajos › Tareas):

| Tecla | Qué hace |
|---|---|
| `↑` `↓` `←` `→` | Elegir tarjeta (con algo escrito arriba, `←`/`→` mueven el cursor del texto) |
| `Enter` | Abrir la tarjeta elegida (con algo escrito arriba, crea una tarea nueva) |
| `Ctrl+←` / `Ctrl+→` | Pasar la tarjeta al estado anterior / siguiente |
| `Ctrl+Enter` | Terminarla (otra vez: reabrirla) |
| `Ctrl+Supr` dos veces | Borrarla: la primera vez solo avisa en la tarjeta, la segunda la borra |
| Arrastrar · clic · rueda | Cambiar de columna · abrirla · desplazar la columna |
| `Esc` | Cerrar el buscador (con una tarea abierta: volver al tablero) |

**La tarea abierta:** el campo de arriba se va y el detalle ocupa su sitio directamente en la barra, más ancho. A la **izquierda** las **subtareas** (círculo para terminarlas, arrastrar para ordenar, `×` para borrar, doble clic para renombrar) y a la **derecha** la **descripción**. Arriba, el nombre, su fecha de entrega, las **etiquetas** (`+ etiqueta` y `Enter`; se crean si no existen y se sugieren las que ya hay; la `×` de cada una la quita) y el estado a la derecha. Abajo, el campo para añadir subtareas. `Esc` vuelve al tablero.

**Chat (`Ctrl+Shift+C`):** mensajes de texto, fotos, archivos y todo lo demás entre tus dispositivos (esta PC y tu móvil, con una sola cuenta tuya), con **Supabase** de servidor. Se abre en el mismo buscador, más estrecho (una columna), sin el campo de arriba. Los de este dispositivo van a la derecha y los de los otros a la izquierda, con el nombre del dispositivo; cada uno lleva su **hora de envío** y su **estado**: **en espera** (un reloj y «En espera») mientras no ha salido y **enviado** (✓) cuando ya llegó. Si no hay internet, el mensaje se guarda y sale solo al volver (sin duplicarse). Los mensajes de los otros dispositivos llegan **al instante** (Supabase Realtime) y, con el chat cerrado, avisan con un aviso corto. Arriba a la derecha se ve la conexión: *En línea*, *Sin conexión*, *Sin configurar* (faltan datos en `Server/supabase/.env`) o *No se pudo entrar* (correo o contraseña mal).

| Tecla | Qué hace |
|---|---|
| `Enter` / `Shift+Enter` | Envía / salta de línea |
| `+`, `@` o `Ctrl+O` | Abre a la derecha **tu árbol de carpetas** (el mismo de `/`); **un clic en un archivo lo envía**; una carpeta se despliega |
| `Ctrl+V` | Pega texto, **fotos** del portapapeles o **archivos** copiados (también se pueden **soltar** desde el Explorador) |
| `RePág` / `AvPág` o la rueda | Desplaza; arriba del todo, carga mensajes anteriores |
| Pasar el cursor por un mensaje | Enseña su **hora** (y ✓) arriba y, debajo, **Copiar**, **Descargar** (si lleva archivo, a tu carpeta Descargas) y **Borrar** (pide una segunda pulsación) |
| Clic en una foto o documento | Se baja (si hace falta) y se abre; el icono de bajar de la tarjeta de un documento lo guarda en Descargas |
| Clic en un error rojo | Reintenta enviarlo |
| `Esc` | Cierra el árbol de archivos; con el árbol cerrado, el chat |

Los mensajes de otros dispositivos llevan una **lechuza** y el nombre del dispositivo; los tuyos, un cuadro redondeado. Los documentos (PDF, Word, TXT, MD) salen como una **tarjeta** con su nombre, un extracto del contenido y su tamaño.

**Mandar un archivo al chat desde el buscador:** con `/` abres el árbol de carpetas; elige un archivo y pulsa `Ctrl+Enter` para enviarlo al chat sin abrirlo (el buscador sigue abierto y un aviso lo confirma). `→` lo previsualiza y `Enter` lo abre.

Archivos: hasta 50 MB cada uno (el límite del plan gratuito de Supabase; se cambia en `chat.max_mb` de `config.json`). Los archivos preparados salen como una tarjeta con su ✕ encima del campo. **Puesta en marcha:** ver `Server/supabase/README.md` (el script de la base es `Server/supabase/schema.sql` y las credenciales van en `Server/supabase/.env`, que no se sube a git).

**El chat en el móvil:** la app `Family\Kyra\` (Flutter, Android) enseña la misma conversación: lo que mandas desde la PC aparece en el teléfono al instante y lo que escribes en el teléfono llega a la PC (en el chat, a la izquierda, con el nombre `movil`). Se instala con `Scripts\Kyra\compilar_movil.bat` (crea `Family\Kyra\KyraAdmin.apk`, la del administrador, y `Family\Kyra\KyraFamily.apk`, la de la familia); detalles en `Family\Kyra\README.md`. `Scripts\Kyora\probar_chat.bat --send` comprueba desde la PC que todo guarda bien en la base de datos.

**Notas (`Ctrl+Shift+N`):** una nota a la vista, en el mismo buscador (que se ensancha). Arriba, la **barra de formato**: **negrita**, *cursiva*, ~~tachado~~, título, lista, cita y enlace (el enlace se escribe en un campo que aparece debajo de la barra: Enter lo pone, Esc lo cancela). Debajo, "TÍTULO" con la fecha y `‹ 2 / 5 ›`, el título de la nota, una línea fina y el texto. Se guarda solo al dejar de escribir.

| Tecla | Qué hace |
|---|---|
| `Ctrl+N` | Nota nueva: el contenido se desvanece y queda la hoja en blanco |
| `Ctrl+RePág` / `Ctrl+AvPág` (o las flechas de arriba) | Nota anterior / siguiente, con el mismo desvanecido |
| `Ctrl+B` · `Ctrl+I` · `Ctrl+K` | Negrita · cursiva · enlace |
| `Ctrl+Supr` dos veces | Borrar la nota: la primera vez avisa abajo, la segunda la manda a la Papelera. Sin ventana de confirmación |
| `Esc` | Cerrar el buscador |

Cada nota es un archivo `.md` en `Documentos\Notas Kyora`, con el texto en **Markdown** (`**negrita**`, `> cita`, `- lista`, `[enlace](https://…)`): se puede abrir con cualquier programa. Las notas de antes, de texto plano, se abren sin perder sus saltos de línea.

**Fondos de pantalla (`Ctrl+Shift+W`):** solo se ve el fondo y, abajo, la tira de fondos de `Imágenes\wallpapers` (el elegido grande en el centro y los vecinos inclinados); no se muestra ninguna ventana ni panel. `←`/`→` (o la rueda) cambian de fondo: el nuevo aparece sobre el anterior con un barrido circular y un aro de luz, y **los colores de Kyora cambian con él** al instante: salen **100 % del fondo** (el acento es el color que más ocupa la imagen; si el fondo es gris, un gris claro). `Enter` deja ese fondo (lo pone en Windows) y `Esc` vuelve al fondo y a los colores que tenías. El carrusel de `>wallpaper` en el buscador sigue existiendo.

**Apagar (`Ctrl+Shift+X`):** la pantalla se desenfoca con todo lo que haya (ventanas y paneles) y en el centro salen **Apagar, Reiniciar y Suspender**. `←`/`→` (o `1`, `2`, `3`) eligen y `Enter` ejecuta; `Esc` o un clic fuera lo cierran. Apagar y reiniciar devuelven antes las ventanas a Windows, así que las apps que tengan algo sin guardar te lo preguntan.

**Tecla Windows:** está bloqueada (ver arriba): pulsarla no hace nada. El buscador se abre con `Ctrl+Shift+Espacio`.

## El escritorio de Kyora y sus ventanas

No hay marco, barra ni paneles que salgan de los bordes: las ventanas usan toda la pantalla y, detrás de ellas, está el escritorio de Kyora.

**El escritorio de Kyora** está siempre puesto, en lugar del escritorio de Windows (tapa sus iconos): tu fondo de pantalla muy oscurecido, la cuadrícula tenue y, en el centro, **un reactor** con los colores del fondo. Se ve cuando no hay ventanas encima, o con `Ctrl+Shift+H`, que lo trae al frente (`Esc`, el mismo atajo o pasar a otra ventana lo devuelven atrás). No enseña nada más que el reactor:

| Del centro hacia fuera | Qué hay | Al pulsar |
|---|---|---|
| Núcleo | La hora, la fecha y el clima de donde estés (por tu IP, o la ciudad de `config.json`: `"weather": {"city": "Tu ciudad"}`) | El calendario del mes |
| Aro de marcas | Los segundos | |
| Aro de apps | Las ventanas abiertas de **todos** los escritorios, cada una dentro del arco de su escritorio; las que se ven en pantalla llevan el borde del color de acento. Con el cursor encima sale su nombre; las que no caben se cuentan («+3») | Va a esa ventana. Las de este escritorio se pueden **arrastrar** al hueco del mosaico donde las quieras (soltarla donde la cogiste cancela) |
| Aro de escritorios | Una pestaña numerada por escritorio: el aro se divide en tantas partes como haya, y la del actual va encendida | Va a ese escritorio |
| Alrededor | CPU, RAM, disco, batería, volumen y brillo en arcos segmentados con su porcentaje (en rojo si pasa del 90 % o la batería baja del 15 % sin cargar) | |

**Ventanas emergentes:** el buscador (con tareas, notas y chat), Música, Wi‑Fi, Bluetooth, Configuración y el calendario salen centradas sobre la cuadrícula, del tamaño de su contenido y **de una en una** (abrir otra reemplaza a la anterior). Con un atajo desde otro programa sale solo la ventana, encima de él. `Esc`, su ✕ o pasar a otra ventana la cierran. **Wi‑Fi, Bluetooth, Configuración y Calendario** no tienen atajo: se abren escribiendo su nombre en el buscador (`Ctrl+Shift+Espacio`; bastan dos letras: `wi`, `blue`, `config`, `ajustes`, `calen`) y pulsando `Enter`.

**Efecto holograma:** igual que en Kyra, lo que aparece (las ventanas de Kyora, el reactor, el aviso de escritorios y las ventanas al cambiar de escritorio) se materializa con parpadeo, saltos y franjas de interferencia; lo que se va se apaga rápido. El reactor se vuelve a materializar al cambiar de escritorio, al traerlo al frente y cuando no queda ninguna ventana delante. Al cambiar de escritorio las ventanas ya no se deslizan.

**Música:** lo que suena no se enseña en el escritorio; se controla en la ventana de Música (`Ctrl+Shift+M`).

La ventana con el foco lleva una línea fina con el color de tu fondo de pantalla que **se ilumina donde pasa el cursor**: al acercarlo a menos de unos 150 px del borde, una luz neón sube alrededor del cursor y lo sigue por el contorno; al alejarlo se apaga. Nada gira ni se anima en reposo.

**Letra e iconos:** Space Grotesk de 15 px para lo que se lee e IBM Plex Mono de 12 px en mayúsculas para los rótulos (`text_px`, `label_px`; algunas piezas aún usan `font_px`, 12) y un solo tamaño de iconos (`icon_px`, 18) en `theme.py`; lo único que distingue un título es la negrita.

**Mosaico (siempre activo):** hay dos columnas, izquierda y derecha, y como mucho 3 ventanas: una columna entera y la otra partida en dos (arriba y abajo). Una ventana nueva se abre a un lado mientras haya menos de 3. Al **arrastrar** una ventana se ven los **4 sitios** donde puede quedar (izquierda-arriba, izquierda-abajo, derecha-arriba, derecha-abajo) y el rectángulo donde quedaría de verdad según el sitio bajo el cursor; al soltarla ahí, las demás se acomodan solas: con 2 se parte la columna donde sueltes (arriba o abajo) y con 3 la ventana cambia con la de ese sitio, que pasa a la espera. Soltarla fuera de la pantalla la devuelve a su hueco.

**Acomodo de Windows:** mientras Kyora está abierta se apagan el acoplado a los bordes, la maximización al llevar una ventana arriba y el encogerse al arrastrar una maximizada (`"disable_snap": false` en `config.json` lo deja como Windows).

**Ventana del wifi:** arriba el estado y los botones Buscar y Desconectar; debajo las redes, de mejor a peor señal, con su candado si tienen contraseña. Un clic en una red guardada o abierta conecta; en una con contraseña despliega el campo (con "Ver" para mostrarla). Si no sale ninguna red, Windows puede estar pidiendo permiso de ubicación para las apps de escritorio: el panel lo dice y tiene un botón para abrir ese ajuste.

## Borde luminoso

El borde de **todas** las ventanas visibles se enciende donde está el cursor cuando se acerca (a menos de 150 px), tengan el foco o no. La ventana con foco además lleva siempre una línea fina.
## Configuración

No tiene atajo: se abre con **Configuración** en el escritorio de Kyora, en una ventana emergente. Es alta y no tan ancha (720 × 580) y se divide en dos zonas:

- **Barra lateral:** las áreas, **Atajos**, **Ejecutables**, **Fondos**, **Rendimiento** y **Predeterminados**, con su contador (menos Predeterminados).
- **Atajos:** un campo para **filtrar** (por las teclas o por lo que hacen), el orden **por sección** (Navegación, Ventanas, Escritorios, Sistema, Tareas) o **por tecla** principal (Ctrl+Shift, Ctrl+Shift+Alt, Ctrl, Alt, Otras). Todo va en **una sola lista con scroll vertical** (sin barra a la vista), con secciones que tienen su título y una línea de explicación, y cada atajo con sus **teclas dibujadas** a la izquierda y lo que hace a la derecha.
- **Cambiar un atajo:** al pasar el cursor por una fila de Atajos sale **Editar**. Pulsas la combinación nueva (la página la dibuja al momento), `Enter` o **Guardar** la aplica y `Esc` o **Cancelar** la deja como estaba. Se guarda en `config.json` y vale al instante, sin reiniciar. **Restaurar** (arriba a la derecha, con confirmación) vuelve a los atajos de fábrica. En un grupo (las flechas, `1/2/3`, `T/N`) **las teclas se quedan** (se ven atenuadas) y solo se escribe lo previo: pulsa los **modificadores** nuevos (Ctrl, Mayús, Alt) y mira cómo queda, por ejemplo `Ctrl` `Alt` + `←/→/↑/↓`; `Enter` guarda.
- **Comprobaciones:** la página no deja guardar una combinación que no valga y dice por qué: usa la tecla Windows (bloqueada), no tiene Ctrl ni Alt, es de las que usan todas las apps (`Ctrl+C`, `Ctrl+V`, `Alt+F4`…), **ya la usa otro atajo de Kyora** (te dice cuál) u otro programa ya la tiene registrada.
- **Atajos › Páginas web:** junto al título de Atajos hay dos píldoras, **Teclas** (lo de arriba) y **Páginas web**. En Páginas web cada fila es una página con su **nombre** (lo que escribes en el buscador) y su **dirección** (lo que se abre); aparece con el icono del navegador elegido. Al pasar el cursor salen **Editar** y **Borrar** (Borrar pide una segunda pulsación: «¿Borrar?»); **+ Añadir página** abre dos campos en la misma fila (nombre y dirección), `Enter` o **Guardar** la aplica y `Esc` o **Cancelar** la deja. Se guarda en `web_shortcuts` de `config.json`. Si la dirección no lleva `https://`, se pone sola.
- **Predeterminados › Navegador:** el navegador con el que se abren las páginas web. Al pulsar **Cambiar** se despliegan los navegadores instalados (los de Windows: Brave, Chrome, Edge, Firefox…) y **Predeterminado de Windows** (el que tengas puesto en el sistema); el elegido lleva una marca. Se guarda en `defaults.browser` de `config.json`.
- **Ejecutables:** reiniciar, actualizar, abrir con consola, rescate, arrancar con Windows y desconectar, por secciones. Cada uno tiene un botón **Ejecutar** que pide confirmar ahí mismo.
- **Scroll:** al desplazar (rueda, touchpad, `↑`/`↓`, `RePág`/`AvPág`) los bordes de arriba y de abajo de la lista se oscurecen muy pegados al límite, solo mientras te desplazas; al parar, el efecto se desvanece solo.

- **Fondos:** una cuadrícula de **miniaturas** de las imágenes de `Imágenes\wallpapers`. Las flechas mueven la elección (borde de énfasis y su nombre abajo) y **el fondo solo cambia con `Enter` o con un clic**; el que está puesto lleva la etiqueta **En uso** y los colores de Kyora siguen al nuevo. Cada miniatura enseña abajo a la derecha, como cuatro puntos, **los 4 colores que más se repiten** de esa imagen (del que más al que menos); con ellos Kyora define su paleta: el acento (1.º), el segundo, el tercero y el cuarto. Los fondos oscuros no cambian nunca. Las miniaturas se leen solo cuando se ven (en un hilo, ya reducidas) y en memoria quedan 48 como mucho.
- **Rendimiento:** el **Modo ligero** (activado por defecto) apaga el holograma de las ventanas al cambiar de escritorio y el borde luminoso de las ventanas. Se cambia con un interruptor y vale al momento. Además, Kyora ya no guarda el fondo desenfocado de pantalla y guarda menos y más pequeñas las capturas de ventanas (12 de 640 px como mucho).

Dentro: escribir filtra, `Tab` cambia de área y `Esc` borra el filtro (o cierra).

Al agrandar o achicar una ventana no hay animación con capturas estiradas: se coloca al instante.
