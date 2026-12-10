# Scripts de Kyora

Aquí están solo los scripts esenciales. Para abrir Kyora a diario no hace falta ninguno: usa **`Scripts\Kyora\Kyora.vbs`** o el acceso directo. Abre Kyora sin ventana de consola.

| Script | Para qué sirve | Cuándo usarlo |
|---|---|---|
| `iniciar_kyora.bat` | Abre Kyora **con consola**, para ver los errores si algo falla. Con `--no-taskbar` no oculta la barra de tareas de Windows. | Cuando Kyora no arranca, o para probar algo con cuidado. |
| `cerrar_kyora.bat` | Cierra Kyora y su proceso del teclado a la fuerza y devuelve las ventanas ocultas y la barra de tareas. | Si Kyora no responde o quieres cerrarla sin usar `Win+C`. |
| `rescate_kyora.bat` | Vuelve a mostrar las ventanas que Kyora ocultó y la barra de tareas de Windows. | Si Kyora se cerró mal y faltan ventanas o la barra de tareas. |
| `actualizar_kyora.bat` | Cierra Kyora, instala las dependencias, pasa las pruebas y la vuelve a abrir. Si algo falla, se detiene y **no** abre una versión rota. | Después de reemplazar los archivos de Kyora por una versión nueva. |
| `probar_server.bat` | Comprueba el Server desde la PC: inicia sesión en tu Supabase y lista los últimos archivos. Con `--send` sube además un archivo de prueba pequeño (se queda hasta que lo borres). Si algo falla dice qué es y cómo arreglarlo. | Después de rellenar `Server\supabase\.env`, o si el Server no conecta. |
| `preparar_movil.bat` | Crea `Platform\Mobile\env.json` (la URL y la clave pública de tu Supabase, **sin** correo ni contraseña) y descarga los paquetes de la app del móvil. | Una vez, antes de compilar la app (o si cambias de proyecto de Supabase). |
| `compilar_admin.bat` | Compila **Kyora Mobile** (la app del móvil: solo cuentas de administrador) y deja `Platform\Mobile\KyoraMobile.apk`. | Para instalar o actualizar la app del administrador. |
| `compilar_movil.bat` | Lo mismo que `compilar_admin.bat`. | Por costumbre o desde otros scripts. |
| `iniciar_movil.bat` | Ejecuta Kyora Mobile en un teléfono Android conectado por USB (con la depuración USB activada). | Para probar cambios en la app sin crear el APK. |
| `instalar_inicio.bat` | Hace que Kyora arranque sola al iniciar sesión: registra una **tarea programada** de Windows (ver `ARRANQUE.md`). No necesita administrador. | Una vez, si quieres que Kyora arranque con el equipo. |
| `quitar_inicio.bat` | Quita ese arranque automático (borra la tarea programada). | Si ya no quieres que Kyora arranque sola. |

## Qué hace cada uno, paso a paso

**`iniciar_kyora.bat`**
1. Entra en la carpeta `Platform\Desktop`.
2. Arranca Kyora con el Python del entorno (`Platform\Desktop\.venv`). Le pasa lo que escribas detrás, por ejemplo `--no-taskbar`.
3. Si Kyora termina con un error, deja la consola abierta y te dice dónde está el registro (`%APPDATA%\Kyora\kyora.log`).

**`rescate_kyora.bat`**
1. Ejecuta `python -m kyora --rescue`.
2. Kyora muestra otra vez las ventanas que dejó ocultas, restaura la barra de tareas y dice cuántas ventanas devolvió.

**`actualizar_kyora.bat`**
1. Cierra Kyora si estaba abierta y hace un rescate por si acaso.
2. Instala las dependencias de `Platform\Desktop\requirements-dev.txt`.
3. Pasa todas las pruebas. Si alguna falla, se detiene.
4. Abre Kyora: por la tarea programada si el arranque automático está instalado, y si no, con `Scripts\Kyora\Kyora.vbs`.

**`probar_server.bat`**
1. Lee las credenciales de `Server\supabase\.env` (o de `%APPDATA%\Kyora\chat.env` si existe).
2. Inicia sesión, saca (o crea) la conversación *General* y, con `--send`, sube el archivo de prueba `prueba-kyora.txt`.
3. Enseña los últimos archivos con su dispositivo. Nunca imprime tu correo ni tu contraseña.

**`preparar_movil.bat`** → **`compilar_movil.bat`**
1. `preparar_movil.bat` escribe `Platform\Mobile\env.json` y ejecuta `flutter pub get`.
2. `compilar_admin.bat` (o `compilar_movil.bat`) analiza el código, compila el APK (`flutter build apk --release --flavor admin`) y lo copia a `Platform\Mobile\KyoraMobile.apk`. Necesita Flutter 3.47 o posterior, Java 17 y el SDK de Android (ver `Platform\Mobile\README.md`).

**`entorno_movil.bat`** (ayudante, no se ejecuta a mano)
- Los tres scripts del móvil lo llaman para usar Flutter, Java y el SDK de Android de `%LOCALAPPDATA%\kyora-tools`, sin tocar el `PATH` ni las variables de Windows.

**`instalar_inicio.bat`** / **`quitar_inicio.bat`**
- Llaman a `tarea_inicio.ps1`, que registra o borra la tarea programada `Kyora`. Al instalar, quitan también el acceso directo antiguo de la carpeta de Inicio, si existe.
- Para probarlos sin tocar la tarea real, pásales un nombre de prueba: `instalar_inicio.bat KyoraPrueba` y después `quitar_inicio.bat KyoraPrueba`.

**`tarea_inicio.ps1`** (ayudante, no se ejecuta a mano)
- Acepta `instalar`, `quitar` o `estado`. El estado muestra cuándo se activa, qué ejecuta y su última ejecución.

## Arranque automático

Está explicado aparte, con lo que hace la tarea, por qué se eligió este método, sus límites y cómo comprobarlo: **[`ARRANQUE.md`](ARRANQUE.md)**.
