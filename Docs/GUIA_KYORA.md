# Guía de Kyora

Kyora es tu entorno de ventanas para Windows 11. Sin marco: las ventanas se manejan como en Windows (arrastrar arriba maximiza). Tiene escritorios propios, un escritorio propio en lugar del de Windows (la hora, el clima, el equipo y, en el fondo, el Server de archivos con el móvil) y un buscador. Está hecha solo en Python (PySide6 y pywin32).

## 1. Uso diario

| Quiero… | Hago… |
|---|---|
| Abrir Kyora | Doble clic en **Scripts\Kyora\Kyora.vbs** (sin consola) o en el acceso directo |
| Abrirla con consola (para depurar) | `Scripts\Kyora\iniciar_kyora.bat` |
| Abrirla sin ocultar la barra de Windows (pruebas) | `Scripts\Kyora\iniciar_kyora.bat --no-taskbar` |
| Cerrarla | icono de ajustes de la barra de arriba → Ejecutables → **Desconectar Kyora** (dos pulsaciones), o `Ctrl+Alt+Shift+Q` |
| Dejar todo como estaba si algo falla | `Scripts\Kyora\rescate_kyora.bat` |

Al cerrarla, Kyora devuelve todas las ventanas y la barra de tareas de Windows.

## 2. Atajos de teclado

La lista completa está en **`COMANDOS.md`**.

| Atajo | Acción |
|---|---|
| `Ctrl+Shift+Espacio` | Buscador (apps, archivos y carpetas; `<` apps, `/` carpetas, `@` archivos) |
| `Ctrl+Shift+N` / `Ctrl+Shift+C` | Notas / abrir o cerrar el Server |
| `Ctrl+Shift+flechas` | Mover la ventana un paso (en el mosaico, cambiar de hueco) |
| `Ctrl+Shift+Alt+flechas` | Orientación: pegarla arriba, abajo o a un lado; abajo otra vez la minimiza |
| `Ctrl+Shift+F` | Pasar el foco a la siguiente ventana |
| `Ctrl+Shift+R` | Reemplazar la ventana con foco por otra que no se ve |
| `Ctrl+Shift+W` | Fondos de pantalla (los colores de Kyora los siguen) |
| `Ctrl+Shift+E` | Nuevo escritorio |
| `Ctrl+Shift+RePág/AvPág` | Escritorio anterior / siguiente (con el efecto holograma) |
| `Ctrl+Alt+Q` | Cerrar Kyora (con el `Alt` izquierdo; `AltGr+Q` sigue escribiendo `@`) |
| `Ctrl+Shift+X` | Apagar, reiniciar o suspender (con el fondo desenfocado) |
| `Ctrl+Shift+Q` | Cerrar la ventana con foco |
| `Ctrl+Shift+Alt+X` | Cerrar todas las ventanas de todos los escritorios |
| `Ctrl+Shift+1/2/3` | Dejar 1, 2 o 3 ventanas en el mosaico |
| `Ctrl+Shift+Alt+E` | Cerrar este escritorio |
| `Ctrl+Shift+M` | Música: listas de YouTube y descarga en MP3 |
| `Ctrl+Shift+H` | El escritorio de Kyora al frente (otra vez, atrás) |
| `Ctrl+Alt+Shift+Q` | Salida de emergencia |

El icono de ajustes de la barra de arriba muestra todos los atajos (por sección o por tecla) y los ejecutables.

**El escritorio de Kyora** está siempre puesto detrás de las ventanas, en lugar del escritorio de Windows (`Ctrl+Shift+H` lo trae al frente; `Esc` lo devuelve): un fondo HUD azul marino (o tu fondo de pantalla, con `"desk": {"style": "wallpaper"}` en `config.json`), la hora y la fecha arriba a la izquierda, **el árbol de Navidad** girando debajo, **la PC** arriba a la derecha, **el servidor** abajo a la derecha con el estado de Supabase y de tu cel y, abajo, sobre el fondo oscurecido, la ubicación, el clima, la CPU, la RAM y el almacenamiento. Las ventanas de Kyora salen centradas, una a la vez, trazándose y sin oscurecer el fondo; Wi‑Fi, Bluetooth, Configuración y Calendario se abren escribiendo su nombre en el buscador. **Los modelos:** la **PC** abre tus carpetas en un panel a la izquierda; el **servidor** abre el Server (tus archivos de Supabase), con los módulos a la izquierda y la información a la derecha; el **árbol** abre el calendario. La ✕ o `Esc` cierran el panel abierto. Todo va con el estilo JARVIS (paneles cian con pestaña en ángulo). **Para cerrar Kyora:** `Ctrl+Alt+Q` (con el `Alt` izquierdo). **El móvil:** `Platform\Mobile\` es la app Flutter (Android) con el mismo Server de archivos y los avisos de Claude Code (ver `Platform\Mobile\README.md`). **Diseño:** todo sigue la rúbrica de `DISEÑO.md`. **Buscador (`Ctrl+Shift+Espacio`):** ventanas, páginas web (las que añades en Configuración › Atajos › Páginas web, con el navegador que eliges en Configuración › Predeterminados), apps, carpetas y archivos; `/ y @` (archivos en árbol), `/carpeta` y `@archivo`; `Ctrl+Shift+N` (notas con formato, guardadas en Markdown), con el buscador más ancho. Las notas se manejan desde el buscador y el Server (`Ctrl+Shift+C` lo oculta o lo muestra) vive en el fondo del escritorio; `Ctrl+Shift+W` (fondo y colores); y la ventana de Configuración (reiniciar, actualizar, desconectar y los atajos). **Música (`Ctrl+Shift+M`):** muestra las listas de tu cuenta de YouTube (con las cookies de tu navegador: pon `"music": {"browser": "firefox"}` en `config.json` si Chrome no funciona; por defecto `chrome`). `Enter` (o clic) abre una lista o **reproduce** la canción en streaming, sin bajarla (la barra del pie tiene pausa, siguiente y tiempo; `Espacio` pausa y al acabar sigue con la siguiente); `D` (o la flecha de la fila) la baja; `Descargar` baja todas las que faltan, `Detener` corta, y volver a pulsar `Descargar` (`Reintentar`) solo baja las que no se pudieron. Si Chrome o Edge fallan al leer las cookies (error de DPAPI), exporta un `cookies.txt` con una extensión del navegador (formato Netscape) y guárdalo como `%APPDATA%\Kyora\cookies.txt` (o pon su ruta en `music.cookies_file`): si existe, se usa en vez del navegador. Los MP3 van directo a tu carpeta Música. Necesita FFmpeg: si falta, la página ofrece instalarlo con winget. El foco con el ratón ya no tiene atajo (se cambia con `focus_follows_mouse` en `config.json`). El clima sale de donde estés (por tu IP); si prefieres una ciudad fija, ponla en `%APPDATA%\Kyora\config.json`: `"weather": {"city": "Tu ciudad"}` y reinicia Kyora.

## 3. Cómo se ve y cómo se ajusta

- **Todo el diseño** está en `Platform\Desktop\kyora\ui\theme.py`: colores, el escritorio (`desk_veil`, `clock_px`, `band_height`, `band_shade`), las ventanas emergentes (`chamfer`, `card_alpha`, `card_edge`), contorno de la ventana activa y tiempos de las animaciones. Edita el valor, guarda y reinicia Kyora.
  - `window_gap`: separación entre ventanas del mosaico (6).
  - `animate_windows` (`true`): las ventanas se deslizan a su hueco al abrirse o repartirse (`false`: aparecen de golpe).
- `window_margin_single`, `window_margin_multi`: margen entre el mosaico y el borde de la pantalla (12, con una ventana o con varias).
  - `dock_corner`, `dock_tab`, `dock_shadow_size`, `dock_shadow_alpha`: esquinas, pestañitas y sombra de los paneles de los bordes. `scrim_alpha`, `scrim_ms`: cuánto y con qué rapidez se oscurece la pantalla al salir un panel.
  - `focus_width`, `focus_gap`, `focus_radius`: el contorno de la ventana activa, justo sobre su borde (radio 8, el de Windows 11).
  - `focus_glow`, `focus_glow_alpha`: intensidad de la luz del contorno, que se enciende cerca del cursor.
- **Ventanas:** Kyora no toca su aspecto: esquinas, borde y sombra son los de Windows. Solo las coloca en el mosaico.
- **Los colores:** con el fondo HUD (lo normal) el acento es siempre el azul del holograma (`hud_accent` en `theme.py`). Con `"desk": {"style": "wallpaper"}`, salen de tu fondo de pantalla: el acento (borde de la ventana activa, selección, anillos) es su color vivo más presente; los paneles, siempre oscuros, llevan su tono; el texto y los iconos, claros con un toque del acento. Se calculan al arrancar y cada vez que cambias el fondo con `Ctrl+Shift+W` (o `Ctrl+Shift+W` en el buscador); si lo cambias desde Windows, reinicia Kyora.
- **Escritorios:** cada uno guarda sus ventanas. `Ctrl+Shift+E` crea uno, `Ctrl+Shift+RePág/AvPág` se mueve entre ellos (con el efecto holograma) y `Ctrl+Shift+Alt+E` cierra el actual. Una ventanita enseña los números.

## 4. Que Kyora arranque al encender el equipo

1. Doble clic en `Scripts\Kyora\instalar_inicio.bat`. Registra una **tarea programada** de Windows llamada "Kyora" (no necesita permisos de administrador).
2. Al iniciar sesión, Kyora espera 5 segundos a que cargue el escritorio y arranca sin consola. Si Kyora se cae, no se reinicia sola hasta el siguiente inicio de sesión.
3. Para quitarlo: `Scripts\Kyora\quitar_inicio.bat`.

Cómo funciona, por qué se eligió este método y cómo comprobarlo: `Scripts\Kyora\ARRANQUE.md`.

## 5. Actualizar Kyora

1. Cierra Kyora (icono de ajustes → Ejecutables → Desconectar Kyora).
2. Haz una copia de seguridad de `%APPDATA%\Kyora\config.json` (tus atajos) si los personalizaste.
3. Reemplaza los archivos del proyecto con la versión nueva (la carpeta `Platform\Desktop\kyora` y la carpeta `Scripts`). **No borres** `Platform\Desktop\.venv` salvo que quieras reinstalar el entorno.
4. Doble clic en `Scripts\Kyora\actualizar_kyora.bat`. Cierra Kyora si seguía abierta, instala dependencias (`requirements-dev.txt`), pasa las pruebas y abre Kyora. Si algo falla se detiene y no abre una versión rota.
5. Si el archivo `config.json` es de una versión anterior, Kyora lo guarda como `config.old.json` y crea uno nuevo con los valores por defecto. Puedes copiar tus atajos de ahí.

**Reinstalar el entorno desde cero** (por ejemplo, equipo nuevo):

```
cd Platform\Desktop
py -3.12 -m venv .venv
.venv\Scripts\python.exe -m pip install -r requirements-dev.txt
```

## 6. Si algo no va bien

| Síntoma | Qué hacer |
|---|---|
| No arranca | Abre `Scripts\Kyora\iniciar_kyora.bat` (con consola) y mira el error; el registro completo está en `%APPDATA%\Kyora\kyora.log` |
| Faltan ventanas o la barra de tareas | `Scripts\Kyora\rescate_kyora.bat` |
| "Kyora ya está en marcha" | Ya hay una abierta; ciérrala con el icono de ajustes (Ejecutables) o con `Ctrl+Alt+Shift+Q` |
| Una ventana no se mueve | Si es de un programa ejecutado como administrador, Windows no deja a Kyora moverla (ejecuta Kyora también como administrador si lo necesitas) |
| Una aplicación no cabe en su hueco | En el mosaico, algunas (Calculadora, Fotos) imponen un tamaño mínimo: Kyora lo detecta y mueve la división para darle sitio. Si ni así cabe, reparte el espacio lo mejor que puede |
| La tecla Windows abre el menú | El gancho de teclado no se instaló (Kyora lo avisa al arrancar). Reinicia Kyora |
| Una ventana desapareció | Si quedó fuera de la pantalla, está en el aro de apps del escritorio de Kyora (`Ctrl+Shift+H`): un clic la trae. Si algo falla, `Scripts\Kyora\rescate_kyora.bat` |
| Los atajos no responden | Otra aplicación puede estar usando el mismo atajo; Kyora avisa cuáles fallaron. Cámbialos en `config.json` |

## 7. Qué hay en la carpeta

- `Scripts\Kyora\Kyora.vbs`: abre Kyora sin consola (doble clic o acceso directo). El arranque con Windows va por la tarea programada.
- `Scripts\Kyora\` y `Scripts\Mobile\`: los scripts esenciales de cada app; `Scripts\LEEME.md` explica cada uno y `Scripts\Kyora\ARRANQUE.md` el arranque automático.
- `Docs\COMANDOS.md`: todos los atajos y lo que hace cada pieza de los paneles.
- `Platform\Desktop\kyora\ui`: interfaz (Qt). `kyora\wm`: gestor de ventanas. `kyora\system`: Windows. `kyora\notes`: notas (archivos .md). `kyora\chat` y `kyora\music`: chat y música. `Platform\Desktop\tests`: pruebas.
- `Docs\General-Kyora-Context.md`: contexto general actualizado. `Docs\kyoraBase.md`: documento original del proyecto (histórico).
