# Sistema de diseño de Kyora

> Versión 0.1 · 20/12/2026 · Cubre Kyora Desktop, Kyora Mobile y HERA.
> Este documento resume el diseño de las tres aplicaciones y sus valores. La norma completa de Desktop, con el historial de cada decisión, está en [docs/diseno.md](../diseno.md). Los valores de este archivo salen del código: `platform/desktop/kyora/ui/theme.py`, `platform/mobile/lib/kyora/theme.dart`, `platform/mobile/lib/kyora/ui/hud/hudTokens.dart` y `platform/mobile/lib/hera/theme/theme.dart`.

## 1. Vista general

| | Kyora Desktop | Kyora Mobile | HERA |
|---|---|---|---|
| Plataforma | Windows 11 (PySide6) | Android, solo horizontal y pantalla completa | Android, vertical |
| Usuario | El administrador | El administrador | Familia y amigos (cuenta de visitante) |
| Tema | Oscuro, grafito | Oscuro, azul marino holograma | Claro (crema y vino) o oscuro (café y carmesí) |
| Estética | HUD sci-fi limpio y estilo JARVIS | Holograma isométrico | Cálida y sobria |
| Acento | Sale del fondo de pantalla; con el fondo HUD, azul `#4FB4FF` | Azul `#4FB4FF`; mientras suena música, el color de la portada | Vino `#560B18` (claro) o `#D42E49` (oscuro) |
| Esquinas | Rectas | Rectas en la mayoría de piezas; tarjetas con esquinas redondeadas y paralelogramos en música | Redondeadas (estilo tarjeta) |
| Tipografía | Space Grotesk, IBM Plex Mono | Orbitron, Space Grotesk, IBM Plex Mono, Bebas Neue (estilo Cyber) | Outfit (títulos), Hanken Grotesk (texto) |

## 2. Principios comunes

- **Un solo acento** por pantalla. Se usa solo para lo activo, lo elegido, lo que tiene el foco y las medidas en curso.
- **Rojo solo para avisar:** vencido, uso alto, batería baja, error. Desktop usa `#FF6B6B`; Mobile `#FF6B6B`; HERA `#A3121F` (claro) y `#FF7A7A` (oscuro).
- **Contraste mínimo:** 7:1 para texto y 4,5:1 para texto atenuado sobre las tarjetas.
- **Todo en español.**
- **Animaciones cortas** (120 a 260 ms, curvas OutCubic u OutQuint). No se anima sin parar: una animación continua consume recursos y distrae.
- **Lo destructivo se confirma pulsando dos veces**, con el aviso en la misma pieza. No se abren diálogos de confirmación.
- **Lo local primero:** el diseño muestra el estado de lo que ya está en el dispositivo antes de que llegue a la nube.

## 3. Kyora Desktop

### 3.1 El escritorio

Desde la etapa 2 (21/12/2026) todo vive en **una sola pantalla**, calcada de una imagen de referencia del usuario (la pantalla de Iron Man). Los cuatro niveles y la torre ya no existen.

#### Una sola pantalla

El reparto sale de funciones puras (`kyora/ui/deskGrid.py`) y crece con la pantalla: la escala es 1 a 1536 × 864 y va de 0,86 a 1,75. Ningún panel toca el reactor desde 1366 × 768.

| Izquierda | Centro | Derecha |
|---|---|---|
| Fecha y accesos | El reactor | «Kyora Ecosystem» |
| Server | | Música |
| Carpetas | | Familia |

Las teclas, con el escritorio al frente, son del mapa si está abierto, luego del Server (↑/↓, Tab, Enter, Supr, Ctrl+V, Ctrl+O) y Esc va soltando lo elegido hasta mandar el escritorio atrás. Con un campo de texto activo, solo el Esc llega a los paneles.

#### El fondo

- **Fondo HUD** (por defecto, `desk.style = "hud"`, `kyora/ui/hudBackdrop.py`): el fondo de pantalla de Windows, oscurecido y teñido de azul. `theme.wall_light` es la luz que se le deja (0,22) y se reparte según lo claro que sea, así que la letra se lee también sobre un fondo blanco. Cambia solo al cambiar el fondo.
- Encima, una **retícula de puntos unidos** en toda la pantalla y los **círculos** del reactor, tenues, hasta las esquinas. Están quietos y se pintan una vez.
- **La onda:** un aro suave sale del centro cada 12 s. Solo repinta su franja y solo mientras el escritorio se ve.
- **Alternativa:** el fondo de pantalla con un velo ligero (`desk_veil`), con el acento sacado de él.

### 3.2 El reactor (función principal)

#### El reactor

La geometría y los textos están en `kyora/ui/deskCore.py` y la pintura en `kyora/ui/deskCorePaint.py`. Todas las medidas son píxeles de aquella imagen (1200 × 675) contados desde el centro; `theme.core_share` cambia el tamaño de todo a la vez.

1. **El núcleo:** la **K holograma** de Kyora dentro de un aro dentado. Si entra audio por el micrófono, los dientes se encienden desde arriba.
2. **El sonido:** barras alrededor del núcleo que crecen con lo que suena por el altavoz (medidor de pico de Core Audio, `kyora/system/audioMeter.py`; no es un espectro, la variación entre barras se reparte). Solo se mide mientras el escritorio se ve.
3. **La escala** de arriba, con la «N»: la hora inclinada y, por fuera, la fecha y el clima en curva.
4. **Tres piezas en cuña, sin relleno.** Su base es un arco concéntrico con el núcleo. Con el cursor encima se encienden; un clic abre lo suyo:
   - **Diagnóstico** → Administrador de tareas. CPU, RAM, bajada y subida de la red, batería y **el holograma que cambia**.
   - **Disco** → Equipos, en el Explorador. Disco de la PC, nube, lo que queda libre y un dial.
   - **Dispositivos** → la ventana de Bluetooth. PC (su Wi-Fi), móvil (su batería) y servidor.
5. **La lista de apps**, a la derecha: hasta 12, elegidas en Configuración › Escritorio (`config.json › desk.apps`). Con el cursor encima, la fila muestra su icono; un clic abre la app. Vacía, lleva a Configuración.
6. **«Kyora Ecosystem»**, en una línea arriba a la derecha, con su línea quebrada debajo.

El rojo es solo para avisos (desde el 90 %, o batería ≤ 15 % sin cargar). Un dato que no se sabe dice «—»: no se inventa.

**La K y el rótulo no se redibujan:** son las imágenes originales (`globalAssets/pictures/hologram/`) sin su fondo, recortadas con `tools/recortarHolograma.py`. `kyora/ui/holoArt.py` solo les da vida: el brillo respira, una franja de luz las recorre y, de vez en cuando, dan un salto breve.

#### El holograma que cambia

Enseña lo último que se miró, con su nombre y dos datos. Hay diez modelos (`kyora/ui/holoModels.py`): PC, servidor, imágenes, audio, video, documentos, carpeta, música, familia y mapa. Una foto elegida en el Server que ya está en la PC se vuelve ella misma el holograma.

Manda lo último que se tocó; al soltarlo vuelve lo que siga elegido (la canción que suena, una conversación abierta) y, si no queda nada, la PC con su nombre, el tiempo encendida y sus procesos. Lo que solo se miró se va a los 12 s de quitar el ratón (`FocusBoard`, en `kyora/ui/hudPanel.py`).

### 3.2b Los paneles del escritorio

#### Los paneles

Base común en `kyora/ui/hudPanel.py`: marco de línea sin relleno (se ve el fondo), el título en una pestaña, la línea quebrada y botones con dos esquinas cortadas. Lo pintado se guarda en una imagen. Con su sección apagada, un panel solo dice «Apagada en Configuración».

#### Fecha y accesos

`kyora/ui/deskSide.py`. El día y el mes en grande dentro de un aro que se llena con el mes; un clic abre el calendario. Debajo, ocho accesos: Wi-Fi, Bluetooth, volumen (la rueda lo cambia, un clic silencia), Fotos de Windows, Notas, Buscar, Configuración y Energía.

#### Server

`kyora/ui/serverView.py`. Cuatro categorías con cuántos archivos hay, la lista, el espacio usado en la nube y los botones Enviar, Pegar, Carpeta y Limpiar. Con un archivo elegido son Abrir, Carpeta, Copiar, Quitar de la nube y Borrar; los dos últimos piden una segunda pulsación. Doble clic abre el archivo y soltar archivos encima los manda. `Ctrl+Shift+C` trae el escritorio al frente con las teclas en este panel.

#### Carpetas

`kyora/ui/foldersPanel.py`. Las carpetas de siempre, las ancladas y hasta tres unidades con lo que les queda. Un clic abre el Explorador.

#### Música

`kyora/ui/musicPanel.py`. Tus listas de YouTube y las canciones de la elegida, que se recuerda (`desk.playlist`). Un clic en una canción la reproduce; el avión de papel la manda y ahí mismo se elige a quién. Abajo, lo que suena con sus botones. El reproductor es el de la ventana de Música: lo que suena es uno solo.

#### Familia

`kyora/ui/familyPanel.py`, con `kyora/family/service.py`. Las personas de HERA con lo que falta por leer y su último mensaje; al abrir una, la conversación, un campo para escribir, adjuntar o soltar archivos (25 MB) y el botón del mapa. Un mensaje se da por leído solo si la conversación se está viendo de verdad, no si quedó abierta detrás de las ventanas.

Usa la sesión del chat en una conexión aparte y repasa cada 15 s. Necesita `docs/data/hera.sql` en Supabase y que la cuenta de la PC sea administradora; si falta algo, lo dice.

#### El mapa

`kyora/ui/familyMap.py`, con `kyora/family/tiles.py`. Una ventana entre las dos columnas con OpenStreetMap en azul noche y un marcador por persona que comparte. Se arrastra, la rueda acerca donde está el cursor, y cada persona de la lista dice hace cuánto se supo de ella y abre Google Maps. Los cuadros se guardan en `%APPDATA%/Kyora/mapa`.

#### Configuración

El área **Escritorio** (`kyora/ui/deskOptions.py`) tiene los interruptores de las seis secciones y las apps destacadas del reactor. El Control del móvil sigue viendo cuatro grupos (`kyora/core/deskMenu.py`), y cada botón lleva a su sitio de la pantalla.

### 3.3 Ventanas emergentes y paneles

- **Ventana emergente** (buscador, notas, música, Wi-Fi, configuración…): grafito casi opaco, contorno de 1 px con esquinas cortadas en diagonal, pestaña con el nombre de Kyora y una tira de cuadritos. Una a la vez y sin oscurecer el fondo.
- **Paneles del escritorio:** ver §3.2b.
- **Estilo JARVIS:** cambia toda la app de una vez. Azul `#1898F0` para líneas y valores (en letra pequeña se aclara solo hasta que se lee bien), texto `#DFF1FF`, atenuado `#7BA4C8`, relleno marino `#040B16`. En el reactor, además: `#B4E4EE` para contornos claros, `#0868A8` y `#085888` para lo secundario y el fondo.

### 3.4 Color y texto

- **Fondos y texto fijos:** grafito `#08090B` a `#282C33`, texto `#F3F4F6`, atenuado `#9AA1AC`. No cambian con el fondo de pantalla.
- **Acento:** el color que más ocupa el fondo de pantalla. Para letra pequeña, se aclara hasta 4,5:1.
- **Texto:** Space Grotesk 15 px para todo lo que se lee. IBM Plex Mono 12 px en mayúsculas solo para rótulos, estados, teclas y horas. Nunca para párrafos.
- **Holograma:** un solo color que cambia solo de opacidad, en el matiz del acento llevado a luz.

### 3.5 Medidores

- Barras segmentadas (batería, volumen, brillo, descargas).
- Diales con marcas (CPU, RAM, disco) y reloj de esfera.
- Solo muestran datos reales. Nada decorativo que parezca una medida.

## 4. Kyora Mobile

### 4.1 Pantalla y contenedor

- **Solo horizontal**, pantalla completa, barras de Android ocultas (salen al deslizar desde el borde).
- **Fondo fijo:** degradado azul marino, líneas de barrido finas y viñeteado. No hay fondo de pantalla.
- **Barra superior:** «KYORA ECOSYSTEM» inclinado, la hora, la sección y, a la derecha, Wi-Fi, datos, Bluetooth y batería.
- **Barra de apps abajo en el centro**, siempre visible: seis apps.
- **Ficha de lo que suena** abajo a la izquierda, fuera de la sección de música.
- Pensado para unos 870 × 390 lógicos. Lo que no cabe se desplaza.

### 4.2 Inicio

- Seis fichas cuadradas (Calendario, Notas, Música, Server, Chat y Configuración) en dos filas de tres, a la izquierda.
- A la derecha, una escena isométrica del servidor y el teléfono en el color del holograma. Es lo único que se mueve junto con el árbol de Navidad, que se gira arrastrando a los lados.

### 4.3 Gestos

- **Deslizar hacia arriba:** cuadrícula de apps, con riel A–Z para filtrar.
- **Deslizar a la izquierda:** panel de estado con anillos.

### 4.4 Color, iconos y tipografía

- **Acento** `#4FB4FF`. Mientras suena una canción, el color de su portada tiñe filos, iconos y fondo; al pausar, vuelve el azul.
- **Iconos propios** de trazo con brillo, en una cuadrícula de 24. Ninguno de Material en lo nuevo. Los iconos de las apps del teléfono se tiñen de holograma.
- **Letras:** Orbitron para rótulos en mayúsculas, Space Grotesk para el texto, IBM Plex Mono para horas y cifras. En el estilo Cyber, Bebas Neue para títulos.
- **Tarjetas:** relleno translúcido del acento, filo de 1 px y halo. La música usa paralelogramos.

### 4.5 Secciones

- **Server:** dibujos isométricos y un navegador de carpetas en perspectiva.
- **Chat:** estado de la PC («PC EN LÍNEA» en verde o «PC APAGADA · visto hace X» en rojo), burbujas de avisos a la izquierda, prompts a la derecha, tarjetas de permiso con Aceptar, Denegar y En la PC.

## 5. HERA

### 5.1 Colores

| Token | Claro | Oscuro |
|---|---|---|
| Fondo (arriba y abajo) | `#FEF9F0` / `#F2E8E3` | `#140B09` / `#351014` |
| Superficie | `#FFFDF9` | `#1F1410` |
| Arena | `#F2E4C6` | `#2B1E16` |
| Línea | `#EBE0CD` | `#382722` |
| Vino (acento) | `#560B18` | `#D42E49` |
| Texto | `#221714` | `#F8EFE3` |
| Texto atenuado | `#6F625B` | `#BBAB9F` |
| Correcto | `#2E6B3F` | `#74C98F` |
| Peligro | `#A3121F` | `#FF7A7A` |

En claro, el vidrio es `#EBF7F0E4` con borde blanco. En oscuro, `#F2271914` con borde `#4A342C`.

### 5.2 Tipografía

- **Títulos:** Outfit, peso 700.
- **Texto corriente:** Hanken Grotesk, peso 450.
- Las dos fuentes son variables y se incluyen en `assets/fonts/hera/`.

### 5.3 Estructura

- **Acceso:** usuario, contraseña y, en cuentas nuevas, código de 6 dígitos. Después funciona sin conexión.
- **Inicio:** las secciones se cambian deslizando. Todo, Chats, Música MP3, Imágenes, Archivos, Buscar, TV y Configuración.
- **Chats:** un solo hilo con el administrador (texto hasta 4000 caracteres, fotos y archivos hasta 25 MB).
- **TV:** control de televisores LG (webOS) y Google TV. No controla la PC.
- **Estilo:** cálido y sobrio, con tarjetas redondeadas. Distinto de Kyora Mobile a propósito: HERA es para familia y amigos, sin la estética de administración.

## 6. Qué comparten las tres apps

- **Acento de Desktop y de Mobile:** el mismo azul del holograma (`#4FB4FF`) como punto de partida.
- **Rojo de aviso:** `#FF6B6B` en Desktop y Mobile.
- **Holograma:** Desktop y Mobile lo usan en el modelo del servidor y en las pantallas de inicio. HERA tiene su propio estilo cálido.
- **Iconos:** Desktop muestra los iconos reales de cada programa. Mobile dibuja sus propios iconos de trazo. HERA usa iconos de Material.

## 7. Dónde se cambia cada cosa

| Qué | Archivo |
|---|---|
| Colores, tamaños y esquinas de Desktop | `platform/desktop/kyora/ui/theme.py` |
| Tipografía de Desktop | `platform/desktop/kyora/ui/fonts.py` |
| El reactor de Desktop: geometría y textos / pintura | `platform/desktop/kyora/ui/deskCore.py` / `deskCorePaint.py` |
| La K y el rótulo (recorte de los originales) | `platform/desktop/tools/recortarHolograma.py` |
| El reparto del escritorio de Desktop / la base de sus paneles | `platform/desktop/kyora/ui/deskGrid.py` / `hudPanel.py` |
| Los modelos holograma del reactor | `platform/desktop/kyora/ui/holoModels.py` |
| Lo que el Control del móvil ve del escritorio | `platform/desktop/kyora/core/deskMenu.py` |
| Dibujos compartidos de Desktop | `platform/desktop/kyora/ui/hud.py` |
| Colores y tipografía de Mobile | `platform/mobile/lib/kyora/theme.dart` |
| Tokens del holograma de Mobile | `platform/mobile/lib/kyora/ui/hud/hudTokens.dart` |
| Colores y tipografía de HERA | `platform/mobile/lib/hera/theme/theme.dart` |
| Norma completa de Desktop (historial) | [docs/diseno.md](../diseno.md) |
| Bocetos de HERA | [docs/screenSketches/heraIniciative/](../screenSketches/heraIniciative/) |

## 8. Pendiente

- Las tres apps tienen diseños distintos a propósito, pero no hay una paleta común documentada. Si se quiere unificar el rojo de aviso, el acento o el holograma, conviene decidirlo aquí antes de tocar el código.
- Desktop y Mobile tienen dos normas de esquinas: rectas en Desktop, y redondeadas en las tarjetas de Mobile. Está documentado, pero no se ha decidido si es lo que se quiere.
