# Comandos de Kyora

Es la lista de todo lo que se puede hacer con el teclado y el ratón. Úsala como referencia para pedir cambios.

Los atajos se pueden cambiar en `%APPDATA%\Kyora\config.json` (sección `hotkeys`). Cada atajo apunta a una acción por su nombre (columna **Acción**).

## Atajos globales

Sirven en todos los escritorios y todos usan `Ctrl+Shift` (los `Alt+…` quedan libres para las apps).

| Atajo | Qué hace | Acción |
|---|---|---|
| `Ctrl+Shift+Espacio` | Buscador (ventana emergente en el centro); otra vez, lo cierra | `search.toggle` |
| `Ctrl+Shift+H` | El escritorio de Kyora (la hora, el clima y el equipo) al frente; otra vez, de vuelta atrás | `hud.toggle` |
| `Ctrl+Shift+N` / `Ctrl+Shift+C` | **Notas**, en el buscador / abre o cierra el **Server** del escritorio | `search.open_mode` |
| `Ctrl+Shift+F` | Pasar el foco a la siguiente ventana | `wm.focus_next` |
| `Ctrl+Shift+R` | **Elegir otra ventana**, también las minimizadas, y traerla (ver abajo) | `switcher.toggle` |
| `Ctrl+Shift+Enter` | **Maximizar** la ventana con foco; otra vez, vuelve a su sitio | `wm.maximize` |
| `Ctrl+Shift+D` | **Minimizar** la ventana con foco | `wm.minimize` |
| `Ctrl+Shift+W` | **Fondos de pantalla**: solo se ven los fondos y el escritorio; las flechas los cambian y los colores de Kyora los siguen (ver abajo) | `wallpaper.mode` |
| `Ctrl+Shift+E` | Nuevo escritorio (y se va a él, con el efecto holograma) | `desktop.create` |
| `Ctrl+Shift+RePág` / `Ctrl+Shift+AvPág` | Ir al escritorio anterior / siguiente: las ventanas aparecen como un holograma y una ventanita enseña los números | `desktop.step` |
| `Ctrl+Shift+X` | **Apagar, reiniciar o suspender** en el centro, con todo lo demás desenfocado (ver abajo) | `power.menu` |
| `Ctrl+Shift+Q` | Cerrar la ventana con foco | `wm.close` |
| `Ctrl+Shift+Alt+E` | Cerrar este escritorio: sus ventanas pasan al anterior | `desktop.close_current` |
| `Ctrl+Shift+Alt+X` | Cerrar todas las ventanas de todos los escritorios (cierre amable: las apps pueden preguntar si guardar) | `wm.close_all` |
| `Ctrl+Shift+M` | Música: abre su ventana con tus listas de YouTube; entra a una lista y **escucha** sus canciones sin bajarlas o **descárgalas** en MP3 a la carpeta Música | `music.panel` |
| `Ctrl+Alt+Shift+Q` | Salida de emergencia: devuelve todo a Windows y cierra Kyora | `app.release` |
| `Ctrl+Alt+Q` | Cerrar Kyora a mano (lo mismo). Solo con el `Alt` **izquierdo**: `AltGr+Q` sigue escribiendo `@` | `app.release` |
| `Ctrl+Alt+C` | **Configuración** (atajos, ejecutables, fondos, rendimiento); otra vez, la cierra. Solo con el `Alt` **izquierdo** | `page.toggle` |

**La tecla Windows está bloqueada.** Kyora la traga entera mientras está abierta: no abre el menú de inicio ni forma ningún atajo de Windows (`Ctrl+Shift+E`, `Win+D`, `Ctrl+Shift+Tab`…). Tampoco funciona `Ctrl+Esc` (que abre el Inicio). La excepción es `Win+L` (bloquear el equipo): lo resuelve Windows antes que ningún programa y no se puede bloquear. Un atajo con `win` en `config.json` se rechaza y se avisa en el log. Ojo: Kyora se traga también `Ctrl+Shift+RePág/AvPág`, que algunos navegadores usan para mover pestañas; cámbialos en `config.json` si te estorban.

**Las ventanas se manejan como en Windows.** Muévelas y cámbiales el tamaño con el ratón; arrastrar una arriba la maximiza, a un lado la acopla, y `Win+flechas` no sirve porque la tecla Windows está bloqueada, pero sí los diseños de acople al pasar por el botón de maximizar. Kyora **nunca** las coloca: no hay mosaico ni mover por celdas (los atajos antiguos `Ctrl+Shift+flechas`, `Ctrl+Shift+Alt+flechas` y `Ctrl+Shift+1/2/3` se quitan solos del `config.json`). Lo que añade son los atajos de arriba para maximizar, minimizar, cerrar y pasar o traer ventanas, que actúan solo sobre la ventana que de verdad tiene el foco. Cada escritorio tiene las suyas y al volver están como las dejaste. Todos los atajos se pueden cambiar en `Ctrl+Alt+C`.

**Dentro del panel de Ctrl+Shift+R** (en el centro; opaco, una placa sólida; la ventana enfocada sale pequeña arriba y las demás debajo, las minimizadas al final):

| Tecla | Qué hace |
|---|---|
| `↑` / `↓` (o `K` / `J`, o la rueda) | Elegir otra ventana |
| `Enter` o clic | Traerla al frente (restaurada si estaba minimizada) |
| `Supr` | Cerrar la ventana elegida |
| `Esc` | Salir |


**Dentro del buscador:** escribe para buscar **ventanas, apps, carpetas y archivos** a la vez; `↑`/`↓` eligen, `Enter` abre y `Esc` cierra. Tres caracteres especiales acotan la búsqueda. Además:

| Escribe | Qué sale |
|---|---|
| `<texto` | **Solo aplicaciones** |
| `/texto` | **Solo carpetas**: las que se llaman así, en toda tu carpeta personal y tus otras unidades, con su ruta |
| `@texto` | **Solo archivos**, con su tamaño y su ruta |
| `Ctrl+Shift+N` | Tus notas, con formato, en el mismo buscador, que se ensancha |

**Archivos (``/` y `@``, `/`, `@`):** en el árbol, `→` despliega una carpeta, `←` la pliega (o sube a la de arriba), `Enter` en un archivo lo abre con su programa y `Ctrl+Enter` abre la carpeta en el Explorador de Windows. En los resultados de `/`, `Enter` abre esa carpeta como árbol. Para buscar rápido, Kyora guarda un índice de tus carpetas y archivos (sin AppData, `.git`, `node_modules`, entornos de Python ni lo oculto) que rehace cada 15 minutos; al arrancar tarda unos segundos.

**El escritorio:** solo se ve **la torre** (el modelo en holograma de abajo a la izquierda) y es con lo que se trabaja. Cada **nivel** es una parte de Kyora: **1** (abajo) funciones básicas (Música, Notas, accesos del equipo), **2** chat (Claude y el móvil), **3** almacenamiento y Server (y tus carpetas) y **4** (arriba) configuración e información. Pasa el cursor por un nivel para encenderlo y haz **clic** para abrirlo (o `1`–`4` con el escritorio al frente, `Ctrl+Shift+H`): la pantalla se divide, el nivel pasa al panel grande de la izquierda, debajo van sus tarjetas y a la derecha el detalle de la elegida. Arriba a la derecha hay una **torre pequeña** (un clic en otro nivel cambia a él) y la ✕; **`Esc`, la ✕ o un clic en vacío vuelven a la torre**. `↑↓←→` y `Tab` cambian de tarjeta. En el nivel 4, la tarjeta **Secciones** tiene un interruptor por cada parte de Kyora (Música, Notas, Chat y Claude, Servidor, Archivos y Control desde el móvil): **apagada, no se abre, su atajo no hace nada y su servicio se detiene**.

**Server (nivel 3 de la torre o `Ctrl+Shift+C`):** tus **archivos** entre esta PC y tu móvil (imágenes, videos, audio, documentos, comprimidos, lo que sea), con **Supabase** de servidor y una sola cuenta tuya. Aquí **no se escribe texto**. **Está puesto en el fondo del escritorio**, sin ventana, y nunca queda por encima de tus aplicaciones: se ve cuando no hay ventanas delante o con `Ctrl+Shift+H`, que trae el escritorio al frente. `Ctrl+Shift+C` (o escribir `server` en el buscador) lo abre o lo cierra; al iniciar Kyora empieza cerrado.

- **En la torre:** es el **nivel 3** (almacenamiento): su bandeja pasa al panel grande de la izquierda y sus tarjetas son las categorías (**Imágenes, Audio, Videos, Documentos**; Documentos es todo lo demás, también los zip), cada una con cuántos archivos tiene y cuánto ocupan. Un clic en una tarjeta la elige.
- **A la derecha, al elegir una tarjeta:** la conexión, el espacio que ocupa la nube y los nombres de sus archivos, del más nuevo al más antiguo, con su tamaño, dónde están (**NUBE + PC**, **SOLO NUBE**, **SOLO PC**, **EN ESPERA** o **ERROR**) y, si hay sitio, su origen (PC o Móvil) y fecha.
- **A la derecha:** arriba, la conexión, el espacio que ocupa la nube (`312 MB / 1 GB`, con su barra; en rojo desde el 80 %) y los botones **Limpiar**, **Carpeta**, **Pegar** y **+ Enviar**; debajo, al elegir un archivo, su contenido (imagen, video y audio con su reproductor, PDF o texto; si solo está en la nube, se baja) y sus botones.

Un clic en cualquier otro punto del escritorio quita la lista y el contenido. Las teclas de la tabla funcionan con el escritorio al frente (`Ctrl+Shift+H`).

| Para | Haz |
|---|---|
| Enviar | **Suelta** archivos o carpetas **sobre el nivel o el panel del Server** (soltar en otra parte no sube nada), pulsa **Pegar** o `Ctrl+V` (archivos copiados o capturas) o **+ Enviar** (`+`, `Ctrl+O`). Salen al momento; las carpetas viajan comprimidas en `.zip` |
| Elegir categoría | Clic en su tarjeta (Imágenes, Audio, Videos, Documentos); `↑`/`↓`, `←`/`→` o `Tab` |
| Elegir archivo | Clic en la lista o `↑`/`↓` |
| Abrir / Enseñarlo en su carpeta / Copiar | Los botones **Abrir**, **Carpeta** y **Copiar** (doble clic o `Enter` abren) |
| Quitar de la nube | **Quitar de la nube** dos veces: **tu copia de la PC se queda** |
| Borrar | **Borrar** dos veces (o `Supr` dos veces): se borra de la nube y la copia de la PC va a la **Papelera** |
| Liberar espacio | **Limpiar** dos veces: quita de la nube lo que ya está guardado en esta PC, de la categoría elegida o de todo; la primera pulsación dice cuántos archivos son y cuánto se libera. Lo que solo está en la nube no se toca |
| Reproducir o pausar | `Espacio` con un audio o un video a la vista |

**La PC lo guarda todo** en `Documentos\Kyora Server` (cambiable en `chat.folder` de `config.json`): lo que envías y lo que llega, sin pisar nombres repetidos. **Nada se borra solo**, ni en la PC ni en la nube. Hasta **50 MB** por archivo (el límite del plan gratuito; `chat.max_mb`). Sin internet queda en espera y sale solo al volver; borrar sin red también se recuerda y se hace después.

**Mandar un archivo al Server desde el buscador:** con `/` abres el árbol de carpetas; elige un archivo y pulsa `Ctrl+Enter` para enviarlo sin abrirlo. `→` lo previsualiza y `Enter` lo abre.

**Puesta en marcha:** ver `Server/supabase/README.md`. En un proyecto que ya existía, ejecuta una vez en el SQL Editor `Server/supabase/server.sql` (quita el borrado automático) y después `Server/supabase/claude.sql` (los avisos de Claude Code). Las credenciales van en `Server/supabase/.env`, que no se sube a git. `scripts\Kyora\probar_server.bat --send` comprueba desde la PC que todo funciona.

**El Server en el móvil:** la app `Platform\Mobile\` (Kyora Mobile, Flutter para Android, en horizontal; sección **Server** › los servidores › «Server PC») enseña los mismos archivos y deja **enviar a la PC** fotos y videos de la galería, la cámara o cualquier archivo; «Borrar» lo quita de la nube (la PC conserva su copia). Se instala con `scripts\Mobile\compilar_movil.bat`; detalles en `Platform\Mobile\README.md`.

## Avisos de Claude Code en el móvil

Cuando **Claude Code termina una petición** en tu PC (en cualquier proyecto) o **te pide permiso** para algo, te llega una **notificación al móvil** con el proyecto y el último texto de Claude. Va por el mismo Server (la misma base de Supabase y la misma cuenta), en una conversación aparte llamada «Claude»: es la única que admite texto.

- **En la PC:** lo hacen dos *hooks* de Claude Code en `%USERPROFILE%\.claude\settings.json` (`Stop` y `Notification` de permisos) que llaman a `Platform\Desktop\tools\aviso_claude.py`. No hacen esperar a Claude: el aviso se guarda en `%APPDATA%\Kyora\claude_outbox` y otro proceso lo envía; sin red, sale con el siguiente. Para verlo sin enviarlo: `Platform\Desktop\.venv\Scripts\python tools\aviso_claude.py --dry-run` (con el JSON del evento por la entrada); para mandar uno de prueba: `--prueba`. Se ponen y se quitan con `tools\instalar_hooks_claude.py` (ver la sección siguiente) o desde `/hooks` en Claude Code.
- **En el móvil:** la sección **Chat** de Kyora Mobile enseña los avisos como una conversación, por proyecto: cada aviso es una burbuja con su icono (terminó o pide permiso), su hora y su texto. Mantener pulsado uno deja copiarlo o borrarlo; la papelera, todos. Tocar la notificación abre la sección. Los avisos son de lectura; para contestarle a Claude Code (prompts, permisos) está el interruptor «Control móvil» de la sección siguiente.
- **Que lleguen con Mobile en segundo plano:** Mobile deja una notificación fija y discreta («Mobile · atenta al Server») que evita que Android la cierre; se apaga y se enciende con el botón de la campana de la sección Chat. Si Android cierra Mobile del todo (por ejemplo, al quitarla de recientes en algunos teléfonos), los avisos se ven al volver a abrirla. Conviene quitarle la optimización de batería.

## Control de Claude Code desde el móvil

Desde la sección **Chat** de Kyora Mobile puedes **ver si tu PC está encendida**, **escribirle prompts a Claude Code** (a mano o dictándolos) y **aceptar, denegar o dejar en la PC** sus permisos. Todo va por la misma base de Supabase y la misma cuenta; hace falta ejecutar `Server\supabase\puente.sql` una vez.

- **¿PC encendida?** Kyora de escritorio manda un «sigo aquí» cada 30 s (y un «me apago» al cerrarse). Si pasan 90 s sin ninguno, el móvil dice **«PC APAGADA»** (y «PC EN LÍNEA» si no), solo eso, sin más descripción, y bloquea el campo de escribir. «En línea» significa *Kyora de escritorio funcionando*; lo que hace Claude (trabajando, esperando tu prompt, pidiendo permiso) lo cuentan los hooks de abajo. Para comprobarlo desde la PC: `Platform\Desktop\.venv\Scripts\python tools\puente_claude.py --estado`.
- **Interruptor «Control móvil»** (cabecera del Chat): **apagado por defecto**. Apagado, los hooks no esperan nada y Claude Code va exactamente como antes. Encendido:
  - **Permisos:** cuando Claude pide permiso (Bash, editar un archivo…) te sale una tarjeta con **Aceptar / Denegar / En la PC**. «En la PC» (o no contestar en 2 minutos) deja que salga el diálogo de siempre. Una pregunta con opciones (AskUserQuestion, una sola pregunta) se contesta con la opción elegida.
  - **Prompts:** cuando Claude **termina su turno**, la sesión queda «esperando» **hasta 10 minutos**; el prompt que mandes entra como su siguiente instrucción, precedido de «[Mensaje del usuario, escrito desde su móvil. Haz solo lo que pide y detente al terminar…]» (para que no se alargue gastando tokens). Solo entra **al terminar un turno**: no interrumpe a Claude en medio de una tarea ni se escribe en el panel de VS Code. Solo se puede escribir si hay una sesión de Claude esperando o trabajando; el prompt va siempre a **una sesión concreta** y, si nadie lo toma en 30 min, **caduca** (no despierta a Claude horas después).
  - **La respuesta vuelve al móvil:** al terminar ese turno, el aviso «‹proyecto› · terminó» lleva el texto de Claude (hasta 3500 caracteres) y aparece en el Chat debajo de tu prompt, con su notificación.
  - **Voz:** el micrófono del Chat dicta el prompt (reconocimiento de voz de Android, en español; necesita el servicio de voz de Google). El texto queda en el campo para que lo revises: **no se envía solo**. No se guarda el audio.
- **Instalar los hooks:** `Platform\Desktop\.venv\Scripts\python Platform\Desktop\tools\instalar_hooks_claude.py` pone los de los avisos y los del puente en `%USERPROFILE%\.claude\settings.json` (antes guarda una copia `settings.json.bak-…`; repetirlo no duplica nada y no toca tus otros hooks). `--solo-avisos` pone solo los avisos; `--quitar` quita todos los de Kyora; `--ver` enseña lo que haría. Las sesiones de Claude Code que ya estén abiertas hay que reiniciarlas para que lean los hooks.
- **Qué se probó:** con Claude Code 2.1.337 en modo `-p`, un hook `Stop` con `{"decision":"block","reason":…}` continúa la sesión con ese texto, y un hook `PermissionRequest` con `allow` o `deny` deja o impide ejecutar el comando. Las preguntas con opciones (AskUserQuestion) no se pudieron probar así: si en tu sesión no salen en el móvil, se contestan en la PC como siempre.
- **Mientras espera:** esperar **no gasta tokens**, pero Claude Code en la PC se ve «ocupado» hasta que la espera termina (10 min tras cada turno con el control encendido; 2 min en un permiso). **Apagar «Control móvil» suelta la PC al momento** (en ~2 s con el `puente.sql` actual). Si estás sentado en la PC con el control encendido y Claude pide permiso, el diálogo puede tardar hasta 2 minutos en salir si no contestas desde el móvil. Apaga el interruptor si no lo vas a usar. Los tiempos están en `kyora/chat/puente.py` (`WAIT_PROMPT`, `WAIT_PERMISSION`); tras cambiarlos, vuelve a ejecutar `instalar_hooks_claude.py` (los timeouts de los hooks se calculan de ahí).
- **El camino de un prompt, paso a paso:**
  1. Móvil: `claude_request_create` (kind `prompt`, con la sesión y 30 min de vida) → tabla `claude_requests` (`pending`).
  2. PC: el hook `Stop` (`puente_claude.py` → `Bridge.stop`) apunta la sesión como `waiting` y pregunta cada 2 s con `claude_prompt_claim`; la función marca el prompt `consumed` de forma atómica y lo devuelve.
  3. PC: el hook contesta `{"decision":"block","reason":"[…móvil…] tu prompt"}` y Claude Code sigue como si fuera la siguiente instrucción (la sesión pasa a `working`).
  4. PC: al terminar, vuelve a dispararse `Stop` (con `stop_hook_active: true`): `aviso_claude.py` manda «‹proyecto› · terminó» + el texto a la conversación «Claude» (llega al móvil por Realtime) y el puente vuelve a esperar otro prompt.
  5. Sin prompt a tiempo, o con el control apagado, el hook sale sin decisión y Claude Code termina como siempre.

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

**El escritorio de Kyora** está siempre puesto, en lugar del escritorio de Windows (tapa sus iconos): tu **fondo de pantalla con un velo ligero** (se ve el fondo), sin cuadrícula ni puntos. Se ve cuando no hay ventanas encima, o con `Ctrl+Shift+H`, que lo trae al frente (`Esc`, el mismo atajo o pasar a otra ventana lo devuelven atrás). Enseña el **Server** (ver arriba; se puede ocultar) y además:

- **Arriba a la izquierda:** la **hora** en grande y, debajo, la **fecha** en pequeño («lunes 30 de noviembre»).
- **Abajo**, sobre el fondo **oscurecido hacia abajo** (nítido, sin desenfocar), en columnas separadas por líneas finas: **UBICACIÓN** (ciudad, país y coordenadas), **CLIMA** (temperatura y estado), **CPU**, **RAM** (y GB usados) y **ALMACENAMIENTO** (y GB libres de C:), con una barra segmentada en los porcentajes (en rojo desde el 90 %). El clima y la ubicación salen de tu IP, o de la ciudad de `config.json` (`"weather": {"city": "Tu ciudad"}`).

Un clic en el escritorio cierra lo emergente.

**Ventanas emergentes:** el buscador (con las notas), Música, Wi‑Fi, Bluetooth, Configuración y el calendario salen **centrados entre la hora y la banda** (si no caben, encima), del tamaño de su contenido y **de una en una** (abrir otra reemplaza a la anterior). **No oscurecen nada ni mueven nada.** `Esc`, su ✕ o pasar a otra ventana la cierran. **Configuración** se abre con `Ctrl+Alt+C`; **Wi‑Fi, Bluetooth, Calendario y Server** también escribiendo su nombre en el buscador (`Ctrl+Shift+Espacio`; bastan dos letras: `wi`, `blue`, `calen`, `se`) y pulsando `Enter`.

**Estilo de los componentes** (micrográfico, ver `Docs/DISEÑO.md`): grafito casi opaco, contorno fino con las **esquinas de arriba a la derecha y de abajo a la izquierda cortadas** en diagonal, escuadras en L en las otras dos, la pestaña **KYORA** seguida de **// TÍTULO** y una tira de cuadritos, un código del componente arriba a la derecha (`SRCH-01`, `SRV-08`…) y una regla de marcas abajo.

**Trazado:** las ventanas de Kyora y el aviso de escritorios aparecen ya en su sitio **trazándose**: primero salen las escuadras y desde los vértices se dibuja el contorno mientras el contenido aparece (~0,18 s); al irse, lo mismo al revés (~0,11 s). Nada salta ni parpadea. Las ventanas de apps al cambiar de escritorio siguen con su efecto (se apaga con el Modo ligero).

**Música:** lo que suena no se enseña en el escritorio; se controla en la ventana de Música (`Ctrl+Shift+M`).

Cada ventana a la vista lleva **solo las escuadras en L** en sus cuatro esquinas, **sin borde** (tampoco el fino de Windows 11): del color del acento en la que tiene el foco y blancas tenues en las demás. Si otra ventana tapa una esquina, esa escuadra no se pinta; las ventanas maximizadas no llevan. Nada gira ni se anima en reposo.

**Letra e iconos:** Space Grotesk de 15 px para lo que se lee e IBM Plex Mono de 12 px en mayúsculas para los rótulos (`text_px`, `label_px`; algunas piezas aún usan `font_px`, 12) y un solo tamaño de iconos (`icon_px`, 18) en `theme.py`; lo único que distingue un título es la negrita.

**Maximizar:** mientras Kyora está abierta, la barra de tareas queda en «ocultar automáticamente» y además escondida: así es Windows quien deja toda la pantalla libre y una ventana maximizada la llena sin saltos. Al salir (o con el rescate) la barra queda como la tenías.

**Acomodo de Windows:** está encendido, como en Windows. Versiones anteriores de Kyora lo apagaban; si se quedó apagado tras un cierre brusco, Kyora (y el rescate) lo vuelven a encender si tu configuración de Windows lo tiene encendido.

**Ventana del wifi:** arriba el estado y los botones Buscar y Desconectar; debajo las redes, de mejor a peor señal, con su candado si tienen contraseña. Un clic en una red guardada o abierta conecta; en una con contraseña despliega el campo (con "Ver" para mostrarla). Si no sale ninguna red, Windows puede estar pidiendo permiso de ubicación para las apps de escritorio: el panel lo dice y tiene un botón para abrir ese ajuste.

## Configuración

Se abre con **`Ctrl+Alt+C`** (otra vez, la cierra; solo con el Alt izquierdo) o escribiendo `config` en el buscador, en una ventana emergente. Se divide en dos zonas:

- **Barra lateral:** las áreas, **Atajos**, **Ejecutables**, **Fondos**, **Rendimiento** y **Predeterminados**, con su contador (menos Predeterminados).
- **Atajos:** un campo para **filtrar** (por las teclas o por lo que hacen), el orden **por sección** (Navegación, Ventanas, Escritorios, Sistema, Notas y Server) o **por tecla** principal (Ctrl+Shift, Ctrl+Shift+Alt, Ctrl, Alt, Otras). Todo va en **una sola lista con scroll vertical** (sin barra a la vista), con secciones que tienen su título y una línea de explicación, y cada atajo con sus **teclas dibujadas** a la izquierda y lo que hace a la derecha.
- **Cambiar un atajo:** al pasar el cursor por una fila de Atajos sale **Editar**. La columna de las teclas se vuelve un **campo** (con escuadras en L y un cursor que parpadea) y **las teclas se van dibujando en cuanto las pulsas**, también los modificadores sueltos; la combinación se comprueba al momento. `Enter` o **Guardar** la aplica y `Esc` o **Cancelar** la deja como estaba. Se guarda en `config.json` y vale al instante, sin reiniciar. **Restaurar** (arriba a la derecha, con confirmación) vuelve a los atajos de fábrica. En un **grupo** (las flechas, `1/2/3`, `N/C`) **las teclas se quedan**: desde el primer momento se ve `[ hueco ] + ←/→/↑/↓` con las flechas atenuadas, y solo escribes lo previo, los **modificadores** (Ctrl, Mayús, Alt), por ejemplo `Ctrl` `Alt` + `←/→/↑/↓`; `Enter` guarda. Si la combinación ya la usa otro atajo (por ejemplo `Ctrl+Alt` en `N/C` chocaría con `Ctrl+Alt+C`), lo dice y no deja guardarla.
- **Comprobaciones:** la página no deja guardar una combinación que no valga y dice por qué: usa la tecla Windows (bloqueada), no tiene Ctrl ni Alt, es de las que usan todas las apps (`Ctrl+C`, `Ctrl+V`, `Alt+F4`…), **ya la usa otro atajo de Kyora** (te dice cuál) u otro programa ya la tiene registrada.
- **Atajos › Páginas web:** junto al título de Atajos hay dos píldoras, **Teclas** (lo de arriba) y **Páginas web**. En Páginas web cada fila es una página con su **nombre** (lo que escribes en el buscador) y su **dirección** (lo que se abre); aparece con el icono del navegador elegido. Al pasar el cursor salen **Editar** y **Borrar** (Borrar pide una segunda pulsación: «¿Borrar?»); **+ Añadir página** abre dos campos en la misma fila (nombre y dirección), `Enter` o **Guardar** la aplica y `Esc` o **Cancelar** la deja. Se guarda en `web_shortcuts` de `config.json`. Si la dirección no lleva `https://`, se pone sola.
- **Predeterminados › Navegador:** el navegador con el que se abren las páginas web. Al pulsar **Cambiar** se despliegan los navegadores instalados (los de Windows: Brave, Chrome, Edge, Firefox…) y **Predeterminado de Windows** (el que tengas puesto en el sistema); el elegido lleva una marca. Se guarda en `defaults.browser` de `config.json`.
- **Ejecutables:** reiniciar, actualizar, abrir con consola, rescate, arrancar con Windows y desconectar, por secciones. Cada uno tiene un botón **Ejecutar** que pide confirmar ahí mismo.
- **Scroll:** al desplazar (rueda, touchpad, `↑`/`↓`, `RePág`/`AvPág`) los bordes de arriba y de abajo de la lista se oscurecen muy pegados al límite, solo mientras te desplazas; al parar, el efecto se desvanece solo.

- **Fondos:** una cuadrícula de **miniaturas** de las imágenes de `Imágenes\wallpapers`. Las flechas mueven la elección (borde de énfasis y su nombre abajo) y **el fondo solo cambia con `Enter` o con un clic**; el que está puesto lleva la etiqueta **En uso** y los colores de Kyora siguen al nuevo. Cada miniatura enseña abajo a la derecha, como cuatro puntos, **los 4 colores que más se repiten** de esa imagen (del que más al que menos); con ellos Kyora define su paleta: el acento (1.º), el segundo, el tercero y el cuarto. Los fondos oscuros no cambian nunca. Las miniaturas se leen solo cuando se ven (en un hilo, ya reducidas) y en memoria quedan 48 como mucho.
- **Rendimiento:** el **Modo ligero** (activado por defecto) apaga la animación de las ventanas al cambiar de escritorio. Se cambia con un interruptor y vale al momento. Además, Kyora ya no guarda el fondo desenfocado de pantalla y guarda menos y más pequeñas las capturas de ventanas (12 de 640 px como mucho).

Dentro: escribir filtra, `Tab` cambia de área y `Esc` borra el filtro (o cierra).

Al agrandar o achicar una ventana no hay animación con capturas estiradas: se coloca al instante.

## Scripts

Están en `scripts\` (doble clic o desde una terminal). Los de `scripts\Kyora` usan el entorno `Platform\Desktop\.venv`.

| Script | Qué hace |
|---|---|
| `scripts\Kyora\Kyora.vbs` | Abre Kyora **sin consola** (uso diario) |
| `scripts\Kyora\iniciar_kyora.bat` | Abre Kyora **con consola**, para ver errores. `--no-taskbar`: no oculta la barra de Windows |
| `scripts\Kyora\cerrar_kyora.bat` | Cierra Kyora y devuelve las ventanas ocultas y la barra de tareas |
| `scripts\Kyora\rescate_kyora.bat` | Si Kyora se cerró mal: vuelve a mostrar las ventanas ocultas y la barra de tareas |
| `scripts\Kyora\actualizar_kyora.bat` | Cierra Kyora, instala dependencias, pasa las pruebas y la vuelve a abrir (si una prueba falla, no la abre) |
| `scripts\Kyora\instalar_inicio.bat` | Kyora arranca sola al iniciar sesión (tarea programada `Kyora`; sin administrador) |
| `scripts\Kyora\quitar_inicio.bat` | Quita ese arranque automático |
| `scripts\Kyora\tarea_inicio.ps1 estado` | Dice si la tarea está puesta y cuándo corrió (`powershell -NoProfile -ExecutionPolicy Bypass -File scripts\Kyora\tarea_inicio.ps1 estado`) |
| `scripts\Kyora\probar_server.bat` | Comprueba el Server con Supabase; con `--send` sube además un archivo de prueba |
| `scripts\Mobile\preparar_movil.bat` | Crea `Platform\Mobile\env.json` desde `Server\supabase\.env` y baja los paquetes de Flutter |
| `scripts\Mobile\compilar_movil.bat` / `compilar_admin.bat` | Compila `Platform\Mobile\KyoraMobile.apk` |
| `scripts\Mobile\iniciar_movil.bat` | Abre Kyora Mobile en un teléfono conectado por USB (modo desarrollo) |

Otros: `schtasks /run /tn Kyora` abre Kyora por la tarea; `Platform\Desktop\.venv\Scripts\python -m pytest` pasa las pruebas; `Platform\Desktop\.venv\Scripts\python tools\vista_previa.py --out <carpeta>` guarda en PNG cada pantalla (el escritorio, el buscador, el Server…). Más detalle del arranque en `scripts\Kyora\ARRANQUE.md`.
