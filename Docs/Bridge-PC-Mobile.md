# Bridge PC ↔ Mobile (el puente con Claude Code)

Cómo viaja un mensaje escrito en **Mobile** hasta una sesión de **Claude Code** en la PC, y cómo vuelve la respuesta. Documentación del
proyecto; los comandos están en `COMANDOS.md` («Control de Claude Code desde el móvil») y las tablas en `Server/supabase/puente.sql`.

## 1. La idea en una frase

El móvil y la PC **nunca se hablan directamente**. Los dos hablan con **Supabase** (la base de datos en la nube del proyecto): el móvil deja
una fila con tu prompt y un *hook* de Claude Code, que en la PC está esperando, la recoge y se la entrega a la sesión que sigue abierta.

## 2. Las piezas

| Pieza | Dónde vive | Qué hace |
|---|---|---|
| **Mobile** (Flutter) | `Platform/Mobile` — sección Chat | Escribe prompts, contesta permisos y preguntas, enciende «Control móvil». |
| **Supabase** | `Server/supabase/puente.sql` | Guarda presencia, sesiones, peticiones y el interruptor. Todo con RLS: solo tu cuenta de administrador. Avisa al móvil por Realtime. |
| **Hooks de Claude Code** | `~/.claude/settings.json` → `Platform/Desktop/tools/puente_claude.py` | Los ejecuta Claude Code en cada evento (`Stop`, `PermissionRequest`, `SessionStart`, `UserPromptSubmit`, `SessionEnd`). Aquí está la lógica: `kyora/chat/puente.py`. |
| **Avisos** | `tools/aviso_claude.py` (`kyora/chat/claude_notify.py`) | Hook `Stop`/`Notification` que manda la **respuesta** de Claude al móvil como mensaje en la conversación «Claude». |
| **Kyora de escritorio** | `Platform/Desktop` (`kyora/chat/service.py`) | Latido de presencia («sigo aquí») cada 30 s y el reanudador de sesiones (§7). |

Instalar o quitar los hooks: `python tools\instalar_hooks_claude.py` (`--solo-avisos`, `--quitar`, `--ver`; guarda una copia de
`settings.json`). Diagnóstico: `python tools\puente_claude.py --estado`.

## 3. Tablas y funciones de Supabase

* `device_presence` + `touch_device()` / `device_status()` — presencia **por dispositivo**. La PC está «en línea» si su último latido tiene menos de 90 s y no dijo `bye`.
* `claude_sessions` + `claude_session_set()` — qué hace cada sesión: `working`, `waiting` (espera tu prompt), `asking` (pide permiso), `idle`, `ended`.
* `claude_requests` — lo que va y viene: `prompt` (móvil → Claude), `permission` y `question` (Claude → móvil). Estados: `pending`, `answered`, `consumed`, `expired`.
  Funciones: `claude_request_create`, `claude_request_answer`, `claude_request_poll`, `claude_request_expire`, `claude_prompt_claim`, `claude_prompt_orphans`.
* `bridge_settings` + `remote_control_get()` / `remote_control_set()` — el interruptor **«Control móvil»**.

Las tablas son solo de lectura para la app; escribir se hace únicamente por estas funciones, que exigen sesión y rol administrador.

## 4. Flujo de un prompt (móvil → sesión de Claude en la PC)

```
 MOBILE (Chat)                    SUPABASE                         PC (hook Stop de Claude Code)
 ─────────────                    ────────                         ─────────────────────────────
 escribes y envías ──────────────► claude_request_create
                                   (kind=prompt, session=X,
                                    status=pending, caduca 30 min)
                                                                    Claude termina su turno
                                                                    → hook Stop: estado «waiting»
                                                                    → cada 2 s: claude_prompt_claim(X)
                                   ◄──────────────────────────────  se lleva el prompt (→ consumed)
                                                                    el hook contesta a Claude Code:
                                                                    {"decision":"block","reason":"<tu prompt>"}
                                                                    Claude sigue en la MISMA sesión
                                                                    con eso como siguiente instrucción
```

1. **Mobile → Supabase.** Enviar llama a `claude_request_create` con `kind = 'prompt'`, el texto y la sesión elegida. Un prompt siempre va a una sesión concreta, así no puede entrar en otra.
2. **La sesión espera.** Con «Control móvil» encendido, al acabar un turno el hook `Stop` marca la sesión `waiting` y **no la deja terminar**: cada 2 s pregunta a Supabase por prompts (`claude_prompt_claim`). Espera como mucho 600 s.
3. **Entrega.** Cuando aparece el prompt, el hook responde a Claude Code con `{"decision": "block", "reason": …}`. Claude Code lo trata como la siguiente instrucción y **continúa la misma sesión**, con todo su contexto. El texto lleva un prefijo («mensaje del usuario, escrito desde su móvil; haz solo lo que pide y detente») para que no se alargue gastando tokens.
4. **No es copiar y pegar.** Nada se escribe en la terminal: por eso en la PC ves la respuesta de Claude pero no tu prompt como mensaje tecleado. El texto del prompt vive en `claude_requests` (Supabase), no en un archivo local; en la PC solo está la configuración de los hooks en `settings.json`.

## 5. Flujo de la respuesta (PC → móvil)

Al terminar el turno, el hook `Stop` de **avisos** (`aviso_claude.py`) toma el último texto de Claude (hasta 3500 caracteres) y lo envía como mensaje a la conversación «Claude» de tu Server. Mobile lo muestra en el Chat y lanza una notificación. Funciona aunque no uses el control móvil: son los «avisos de Claude Code». Sin red, el aviso espera en `%APPDATA%\Kyora\claude_outbox` y sale con el siguiente.

## 6. Permisos y preguntas (Claude → móvil → Claude)

1. Claude va a pedir permiso → hook `PermissionRequest` (si «Control móvil» está encendido) crea una petición `permission` (o `question` si es una pregunta con opciones de una sola respuesta) y **espera hasta 120 s**.
2. Mobile la muestra con **Aceptar / Denegar / En la PC** (o las opciones de la pregunta) y contesta con `claude_request_answer`.
3. El hook devuelve `allow` o `deny` (o la opción elegida) a Claude Code. Con **En la PC**, sin respuesta a tiempo, o con preguntas de varias opciones, no decide nada y sale el diálogo de siempre en la PC.

## 7. Presencia, estados y tiempos

| Qué | Valor |
|---|---|
| Latido de la PC | cada 30 s; apagada a los 90 s sin latido (o al instante con `bye` al cerrar Kyora) |
| El hook mira Supabase | cada 2 s |
| Espera de un prompt tras terminar un turno | 600 s (el timeout del hook es +30 s) |
| Espera de un permiso | 120 s |
| Un prompt sin entregar caduca | a los 30 min |
| Estados «viejos» que el móvil no cree | `waiting` 12 min, `asking` 5 min, `working` 1 h → cuentan como `idle` |
| Lectura del móvil | Realtime + una lectura cada 30 s + reloj de 10 s |

**Interruptor «Control móvil».** Apagado, los hooks que esperan salen al instante y Claude Code va exactamente como sin ellos (nada de esto debe romper nunca Claude Code: cualquier fallo termina sin decisión y con código 0). Una sesión que espera se suelta en ~2 s al apagarlo.

## 8. Pasos pendientes de instalación

* Ejecutar `Server/supabase/puente.sql` (se puede repetir sin riesgo). **Hay que volver a ejecutarlo** para tener `claude_prompt_orphans` y el apagado que deja las sesiones inactivas (la reconexión, §9).
* Hooks puestos (`instalar_hooks_claude.py`) y Kyora de escritorio abierto (**reiniciarlo** tras actualizar: el reanudador vive en él).
* Mobile reinstalado con la última versión.

## 9. «Control móvil» apagado y vuelto a encender: cómo reconectar

**Qué pasaba.** Al apagar «Control móvil», el hook `Stop` que esperaba se **soltaba** (a propósito: así la PC no queda «ocupada» y puedes escribir en ella). La sesión quedaba `idle`. Al volver a encender el interruptor **ya no había ningún hook esperando**: Claude Code solo ejecuta el hook cuando termina un turno, así que nada recogía tu prompt hasta que escribías algo en la PC. Mobile tampoco dejaba escribir («Ninguna sesión de Claude espera»). Lo mismo ocurría si la espera de 10 min se agotaba.

**Qué se hizo.**

1. **Mobile** deja escribir a una sesión inactiva cuando el control está encendido y la PC en línea (`BridgeController.resumable`). El campo dice «Claude está inactivo: al enviar, la PC reanuda la sesión», y «Enviar a…» ofrece esas sesiones como «inactiva (se reanuda)». Las terminadas (`ended`) no se ofrecen. Con el control **apagado** el campo para escribir no se muestra: queda una franja «Control móvil apagado» con un botón **Encender**.
2. **Supabase** tiene `claude_prompt_orphans()`: los prompts pendientes (de más de 3 s) dirigidos a una sesión `idle` (o `waiting` que lleva más de 90 s sin repetir «sigo esperando»), solo con el interruptor encendido. Además, `remote_control_set(false)` deja `idle` a las sesiones `waiting`.
3. **Kyora de escritorio** (hilo `kyora-chat-resume`, cada 3 s, `puente.Resumer`) ve el prompt, lo recoge con `claude_prompt_claim` y **reanuda esa misma sesión** sin ventana: `claude -p --resume <sesión> "<prompt>"` en la carpeta del proyecto. Claude responde, el aviso te llega al móvil y el hook `Stop` de esa sesión vuelve a **esperar** los siguientes prompts: ya estás reconectado y puedes seguir escribiendo desde el móvil.

4. **El hook que espera ya no deja «esperando» falsos.** Mientras espera, el hook `Stop` repite «sigo esperando» cada 20 s, y **cualquier** salida sin entregar un prompt (se agotó la espera, se apagó el control, falló la red) deja la sesión `idle`. Así un hook que murió no hace que la sesión parezca viva: a los 90 s sin latido su prompt ya cuenta como huérfano y se reanuda.

**Si aun así el prompt no llega hasta que escribes en la PC**, mira en este orden:

* ¿Kyora de escritorio está abierto y se reinició después de actualizar? El reanudador vive ahí (hilo `kyora-chat-resume`).
* ¿Se volvió a ejecutar `puente.sql`? Sin `claude_prompt_orphans` el registro de Kyora dice «falta claude_prompt_orphans».
* ¿Encuentra Claude Code? Si no, el registro dice «no encuentro Claude Code» (pon su ruta en `KYORA_CLAUDE`).
* `python tools\puente_claude.py --estado` enseña la sesión, el interruptor y la presencia: la sesión debe estar `idle` (o `waiting` con latido reciente) y el prompt `pending`.

**Cosas que conviene saber.**

* Si Kyora no encuentra Claude Code, busca (en este orden) la variable `KYORA_CLAUDE`, el `claude` del PATH, `~/.local/bin/claude` y el de la extensión de VS Code más reciente. Si usas otro, pon su ruta en `KYORA_CLAUDE`.
* La sesión reanudada corre sin ventana, así que **la terminal o el panel de la PC donde la tenías abierta no muestra esos turnos** mientras tanto (quedan en el historial de la sesión). Para volver a trabajar en la PC, apaga «Control móvil» (se suelta en ~2 s).
* No escribas a la vez en la PC y en la sesión reanudada: son dos procesos sobre la misma sesión.
* Con la función nueva sin ejecutar en Supabase, la reconexión no actúa (Kyora lo anota en el registro y vuelve a probar cada 10 min) y todo lo demás sigue como siempre.
* Si la reanudación no se pudo lanzar, la sesión queda `idle` con el detalle «No se pudo reanudar la sesión desde la PC». Ese prompt ya estaba recogido (queda `consumed` en Supabase), así que hay que volver a enviarlo.

## 10. Control por Wi-Fi (la sección Control)

Esta parte **no pasa por Supabase** (escribir en tiempo real necesita ir directo):

```
 MOBILE (Control) ── WebSocket ws://IP-de-la-PC:47821 (misma Wi-Fi) ──► Kyora de escritorio (kyora/control)
         ▲                                                                   │ escribe con SendInput, volumen, brillo,
         └── la IP, el puerto y la clave los dice el latido de la PC ────────┘ ventanas (WindowManager) y apps (Menú Inicio)
             en Supabase (device_presence.info.lan)
```

* **Dónde está la PC.** El latido de cada 30 s lleva `lan = {host, port, key}`. Solo tu cuenta de administrador lo lee (RLS de `device_presence`), así que no hay que emparejar nada a mano. No hace falta SQL nuevo.
* **La clave.** Se crea la primera vez en `%APPDATA%\Kyora\control.key`. Al conectar, la PC manda un reto y el móvil contesta con HMAC-SHA256(clave, reto): la clave nunca viaja por la Wi-Fi. Lo que escribes sí viaja sin cifrar dentro de tu red local. Para cambiarla, borra el archivo y reinicia Kyora.
* **Puerto.** 47821 (o `control_port` en `config.json`). Un solo móvil a la vez.
* **Firewall.** La primera vez Windows pregunta si Python puede usar la red: marca **Redes privadas**. Si ya lo rechazaste: Panel de control › Firewall de Windows › Permitir una aplicación › `pythonw.exe` / `python.exe` de `Platform\Desktop\.venv` en «Privada». La red Wi-Fi de casa debe estar como **privada** en Windows.
* **Qué hace.** Mensajes JSON (`kyora/control/protocol.py`): `text`, `key` (con Ctrl/Alt/Shift; la tecla Windows no, Kyora la bloquea), `volume`, `brightness`, `windows`, `window` (`focus`, `minimize`, `close`, `move` a otro escritorio, `place` izquierda/derecha/max), `apps`, `launch`, `wheel` (rueda del ratón), `grid` (cuadrícula para acomodar una ventana: `open`, `hover`, `drop`, `cancel`; la PC dibuja la cuadrícula encima de la pantalla con `ui/control_grid.py` y `drop` llama a `wm.place_rect`), `context` / `ctx_pick` / `ctx_action` (lo que hay en la ventana de delante, ver abajo). Mientras hay un móvil conectado, la PC le manda cada 0,7 s los cambios de ventanas, volumen y contexto.
* **Contexto (lo que hay en pantalla).** `kyora/control/context.py` (`Watcher`) mira la ventana en primer plano, elige un perfil de `kyora/control/profiles/` (por ahora `browser.py`: Chrome, Edge, Brave, Opera, Vivaldi, Firefox) y lo lee con la **accesibilidad de Windows** (`kyora/control/uia.py`, librería `uiautomation` + `comtypes`, en `requirements.txt`): pestañas, enlaces visibles de la página, perfiles del selector y si el cursor está en una caja de texto. Solo trabaja mientras hay un móvil preguntando. Si falta la librería o el programa no se deja leer, el móvil recibe un contexto genérico (solo desplazamiento y escribir). Los navegadores de Chromium construyen su árbol de accesibilidad cuando alguien lo pide: la primera lectura puede traer pocos enlaces y la siguiente (medio segundo después) ya los trae. Para añadir un programa (calendario, notas, Drive, YouTube…): un módulo en `profiles/` con `matches(exe)`, `read(título, árbol)` y sus `actions`, y se apunta en `profiles/__init__.py` (`registry`).
* **Niveles y escritorio (consola del móvil).** `levels` devuelve los 4 niveles de la torre (`index`, `code`, `title`, `word`, `cards[]`), los accesos rápidos, los ajustes y las secciones, leídos de `ui/desk_levels_data` (una sola fuente de verdad con el escritorio). `desk {do: open|act|close, level?, card?, key?}` abre un nivel en la PC (trae el escritorio al frente), pulsa un acceso o lo cierra; `act` solo acepta una **lista blanca** (`action:config|wifi|bluetooth|search|wallpaper|power|calendar`, `open:music|notes`). `sections` / `section {key, on}` leen y cambian las secciones activas de Kyora (no deja apagar `control`, que es esta misma conexión).
* **Botones por programa.** Además del navegador (que lee el árbol), `kyora/control/profiles/shortcuts.py` define perfiles **de tabla** por atajos de teclado (Bloc de notas, VS Code y derivados, Explorador): sin leer la pantalla, solo reconocen el programa y mandan `actions` (`id`, `label`, `type`: si pide escribir el móvil abre su teclado). `COMMON` (Copiar, Pegar, Cortar, Deshacer, Rehacer, Todo, Guardar) vale en cualquier programa y llega como `common`. Añadir un programa = una fila en la tabla. Se ejecutan con `ctx_action {id}`.
* **Límites.** El brillo solo funciona en pantallas de portátil. Windows no deja escribir en ventanas abiertas como administrador si Kyora no lo está.
* **Si no conecta.** El móvil dice «NO LLEGO A LA PC» (otra red o firewall), «LA PC NO ANUNCIA EL CONTROL» (Kyora sin reiniciar, o la PC sin red) o «LA PC NO ACEPTÓ LA CLAVE». En `kyora.log`: «Control: escuchando en el puerto…», «Control: móvil conectado desde…», «no pude escuchar en el puerto…» (otro programa lo usa: cambia `control_port`).

## 11. Televisiones (también por la Wi-Fi, pero sin la PC)

Las televisiones **no pasan por Kyora de escritorio ni por Supabase**: el móvil habla directamente con cada tele (`Platform/Mobile/lib/data/tv/`).

* **Encontrarlas.** SSDP (UDP multicast `239.255.255.250:1900`, `urn:lge-com:service:webos-second-screen:1`); Android exige el *MulticastLock* (canal nativo `kyora/tv`, permiso `CHANGE_WIFI_MULTICAST_STATE`). Cada respuesta da la dirección y, con `description.xml`, el nombre.
* **LG webOS (SSAP).** WebSocket `wss://IP:3001` (webOS nuevo, certificado propio: solo se acepta el de esa IP) o `ws://IP:3000`. `register` con la plantilla de `lg_pairing.dart` (si la tele rechaza la firma de pruebas se reintenta sin ella): la primera vez la tele pregunta «¿Permitir?» y devuelve un `client-key` que se guarda. Órdenes: `ssap://audio/volumeUp|volumeDown|setMute|setVolume`, `tv/channelUp|channelDown|getChannelList|openChannel|getExternalInputList|switchInput`, `com.webos.applicationManager/listLaunchPoints`, `system.launcher/launch|open`, `media.controls/…`, `com.webos.service.ime/insertText|sendEnterKey`, `system/turnOff`. Las flechas, OK, Atrás e Inicio van por el *socket de puntero* (`com.webos.service.networkinput/getPointerInputSocket`). La MAC se aprende con `com.webos.service.connectionmanager/getinfo`.
* **Encender.** Wake-on-LAN (paquete mágico UDP al puerto 9 y 7, al broadcast de la Wi-Fi y a `255.255.255.255`). La tele debe tener activado «Encender por Wi-Fi».
* **Presentar.** *Transmitir*: la tele abre `com.webos.app.screenshare` y el móvil abre `Settings.ACTION_CAST_SETTINGS`. *Espejo de Kyora*: `MirrorService` (MediaProjection → JPEG → servidor HTTP MJPEG en el puerto **47830**, solo redes locales) y la tele abre `http://IP-del-móvil:47830/` con `system.launcher/open`.
* **Añadir otra marca.** Una clase que implemente `TvDriver` (`tv_driver.dart`), su reconocimiento en `ssdpBrand` y una línea en `tvDriverFor`.

