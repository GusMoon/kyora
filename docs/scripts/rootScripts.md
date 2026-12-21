# Scripts de Kyora

Esta carpeta tiene solo los scripts que se usan para **actualizar y arrancar Kyora en la PC** y para **compilar la app del móvil**. Están en dos subcarpetas:

- `kyora\`: Kyora de escritorio (actualizar, arrancar con Windows).
- `mobile\`: Kyora Mobile y HERA (compilar los APK).

Todas las rutas que usan los scripts son relativas a su propia carpeta, así que se pueden ejecutar con doble clic desde el Explorador. Las rutas de este documento son desde la raíz del repositorio.

Para abrir Kyora a diario no hace falta ningún script: usa el acceso directo o `platform\desktop\kyora.vbs`. Para lo demás, mira la sección [Lo que se quitó](#lo-que-se-quitó).

## Resumen

| Script | Qué hace | Cuándo usarlo |
|---|---|---|
| `kyora\actualizarKyora.bat` | Cierra Kyora, instala dependencias, pasa las pruebas y la vuelve a abrir. Si algo falla, no la abre. | Después de cambiar el código de Kyora de escritorio. |
| `kyora\instalarInicio.bat` | Hace que Kyora arranque sola al iniciar sesión (tarea programada). | Una vez, para instalarla en la PC. |
| `kyora\kyora.vbs` | Abre Kyora sin ventana de consola. | Para abrirla a mano. |
| `kyora\tareaInicio.ps1` | Registra, borra o muestra la tarea de arranque. | Lo usa `instalarInicio.bat`; no se ejecuta a mano. |
| `mobile\compilarAdmin.bat` | Compila **Kyora Mobile** (administrador) en `platform\mobile\kyoraMobile.apk`. | Para instalar o actualizar la app del administrador. |
| `mobile\compilarHera.bat` | Compila **HERA** en `platform\mobile\heraMobile.apk`. | Para instalar o actualizar HERA. |
| `mobile\compilarMovil.bat` | Igual que `compilarAdmin.bat`. | Como punto de entrada habitual. |
| `mobile\prepararMovil.bat` | Crea `platform\mobile\env.json` y descarga los paquetes de Flutter. | Una vez, o si cambias de proyecto de Supabase. |
| `mobile\entornoMovil.bat` | Pone Flutter, Java y el SDK de Android en el entorno del script. | No se ejecuta a mano; lo llaman los demás. |

---

## Kyora de escritorio (`kyora\`)

### `actualizarKyora.bat`

**Uso:** doble clic, o desde una terminal `docs\scripts\kyora\actualizarKyora.bat`.

**Qué hace, en orden:**

1. **Cierra Kyora** a la fuerza (los procesos `python -m kyora`) y la devuelve al estado normal de Windows con `python -m kyora --rescue`.
2. **Instala las dependencias** de `platform\desktop\requirements-dev.txt`.
3. **Pasa las pruebas** con `pytest`. Si una falla, se detiene.
4. **Abre Kyora**: si la tarea de arranque está instalada, la abre con `schtasks /run /tn Kyora`; si no, con `kyora.vbs`.

Si algo falla en los pasos 2 o 3, el script se detiene, muestra el error y **no abre Kyora**, para no dejar en marcha una versión rota. En ese caso, revisa los mensajes y vuelve a ejecutarlo.

No hace falta reiniciar el equipo: Kyora carga el código al abrirse.

### `instalarInicio.bat`

**Uso:** doble clic, una vez. Se puede repetir sin problema: reemplaza la tarea. **No necesita permisos de administrador.**

Hace que Kyora arranque sola al iniciar sesión en Windows, mediante una **tarea programada** llamada `Kyora`. Al terminar, muestra el estado de la tarea.

Para probar sin tocar la tarea real, pásale un nombre de prueba: `instalarInicio.bat KyoraPrueba`, y después borra esa tarea con `schtasks /delete /tn KyoraPrueba /f`.

Si existía un acceso directo `Kyora.lnk` en la carpeta Inicio (el método anterior), lo borra, para que Kyora no se abra dos veces.

**Qué configura la tarea:**

| Ajuste | Valor | Por qué |
|---|---|---|
| Cuándo | Al iniciar sesión, este usuario | Kyora es una interfaz gráfica: necesita el escritorio. |
| Retraso | 5 segundos | Deja cargar el escritorio y la barra de Windows. |
| Programa | `platform\desktop\.venv\Scripts\pythonw.exe -m kyora` | Python sin consola. Se ejecuta directamente, así la tarea figura **En ejecución** mientras Kyora vive. |
| Carpeta de trabajo | `platform\desktop\` | Igual que al abrirla a mano. |
| Con batería | Arranca y no se detiene | Por defecto, Windows no arranca una tarea con batería. |
| Límite de tiempo | Sin límite | Por defecto, Windows detiene una tarea a las 72 horas, y Kyora está abierta todo el día. |
| Varias instancias | Se ignora la nueva | No abre una segunda Kyora. |
| Si se pasó el inicio | Arranca en cuanto pueda | Por si el equipo estaba apagado o suspendido a esa hora. |
| Privilegios | Normales | Los mismos que al abrirla con doble clic. |

**Límites:**

- **No reinicia Kyora si se cae.** Si se cierra por un fallo, vuelve en el siguiente inicio de sesión, o con `schtasks /run /tn Kyora`.
- **No la reabre si la cierras tú** con `Ctrl+Alt+Q` o `Ctrl+Alt+Shift+Q`. Es lo esperado.
- **Solo al iniciar sesión**: no arranca antes ni al desbloquear la pantalla.
- **Depende de `platform\desktop\.venv`.** Si mueves la carpeta de Kyora, vuelve a ejecutar `instalarInicio.bat` desde la carpeta nueva.
- **Solo para este usuario de Windows.**

### `kyora.vbs`

**Uso:** doble clic, o con el argumento `/inicio` (espera 5 segundos antes de arrancar, para el arranque con Windows).

Abre Kyora con `pythonw -m kyora`, sin ventana de consola. `actualizarKyora.bat` lo usa si no hay tarea de arranque instalada.

### `tareaInicio.ps1`

**Uso:** no se ejecuta a mano, aunque se puede:

```
powershell -NoProfile -ExecutionPolicy Bypass -File docs\scripts\kyora\tareaInicio.ps1 estado
```

Acepta tres acciones: `instalar`, `quitar` y `estado`. `estado` muestra si la tarea existe, qué ejecuta y su última ejecución. Si la última ejecución figura como «nunca», la tarea todavía no ha arrancado desde que se instaló.

---

## Kyora Mobile y HERA (`mobile\`)

Todos los compiladores usan Flutter, Java 17 y el SDK de Android. `entornoMovil.bat` los busca en `%LOCALAPPDATA%\kyora-tools`, sin tocar el `PATH` de Windows. La primera compilación tarda varios minutos.

### `compilarAdmin.bat`

**Uso:** doble clic.

1. Si falta `platform\mobile\env.json`, lo crea con `prepararMovil.bat`.
2. Analiza el código con `flutter analyze`.
3. Compila el APK de Kyora Mobile (`--release --flavor admin`).
4. Lo copia a `platform\mobile\kyoraMobile.apk` y abre el Explorador en esa carpeta.

Para instalarlo en el teléfono, permite «instalar apps desconocidas» para la app desde la que lo abras.

### `compilarHera.bat`

**Uso:** doble clic. Igual que `compilarAdmin.bat`, pero compila HERA (`--flavor hera`, con `lib\hera\main.dart`) y lo deja en `platform\mobile\heraMobile.apk`.

Para pasarlo a la familia: cada persona necesita su cuenta de visitante, creada desde Kyora Mobile (Configuración › Usuarios).

### `compilarMovil.bat`

**Uso:** doble clic. Solo llama a `compilarAdmin.bat`. Está para tener un punto de entrada habitual.

### `prepararMovil.bat`

**Uso:** una vez, o si cambias de proyecto de Supabase. Los compiladores lo ejecutan solos si falta `env.json`.

1. Crea `platform\mobile\env.json` con la URL y la clave pública de `server\supabase\.env`. **Nunca** copia el correo ni la contraseña.
2. Descarga los paquetes de Flutter con `flutter pub get`.

### `entornoMovil.bat`

**Uso:** no se ejecuta a mano. Lo llaman los demás scripts de `mobile\`.

---

## Lo que se quitó

Estos scripts se quitaron. Siguen en el historial de Git si hicieran falta. Esto es lo que se hace ahora en su lugar:

| Antes | Ahora |
|---|---|
| `iniciarKyora.bat` (abrir con consola) | `platform\desktop\.venv\Scripts\python -m kyora` desde `platform\desktop`. Con `--no-taskbar` no oculta la barra de Windows. |
| `cerrarKyora.bat` | `Ctrl+Alt+Q` (o `Ctrl+Alt+Shift+Q`). |
| `rescateKyora.bat` | `platform\desktop\.venv\Scripts\python -m kyora --rescue`. Devuelve las ventanas y la barra de tareas. |
| `probarServer.bat` | `platform\desktop\.venv\Scripts\python -m kyora.chat.check`; con `--send` sube además un archivo de prueba. |
| `quitarInicio.bat` (no arrancar con Windows) | `schtasks /delete /tn Kyora /f` |
| `iniciarMovil.bat` (probar en el teléfono) | `flutter run --flavor admin --dart-define-from-file=env.json` desde `platform\mobile`. |

El menú `>config` de Kyora solo ofrece ahora «Reiniciar», «Actualizar», «Arrancar con Windows» y «Desconectar».

## Si algo falla

| Síntoma | Qué hacer |
|---|---|
| No arrancó al iniciar sesión | Ejecuta `tareaInicio.ps1 estado` y mira **Última ejecución**. Después, la primera línea de la sesión en `kyora.log`. |
| Kyora no arranca | Ejecuta `python -m kyora` desde `platform\desktop` para ver el error en consola. |
| La tarea figura «En cola» | Algo impide el arranque, por ejemplo el ajuste de batería. Vuelve a ejecutar `instalarInicio.bat`. |
| Moví la carpeta de Kyora | Ejecuta de nuevo `instalarInicio.bat` desde la carpeta nueva. |
| Falla la compilación del móvil | Lee los mensajes de arriba. Si falta `env.json`, ejecuta `prepararMovil.bat`. |

**El registro de Kyora** está en `%APPDATA%\kyora\kyora.log`. Cada arranque y cierre queda anotado, y los errores van con su `Traceback`. Para seguirlo en vivo: `Get-Content "$env:APPDATA\kyora\kyora.log" -Wait`.

## Pruebas

| Quiero probar… | Hago… |
|---|---|
| El código, sin abrir nada | `platform\desktop\.venv\Scripts\python -m pytest` |
| La tarea, sin reiniciar | `schtasks /run /tn Kyora` y luego `tareaInicio.ps1 estado` |
| El arranque real | Cerrar sesión, volver a entrar y mirar `kyora.log` |

---

Documentación general del repositorio: [README.md](../../README.md).
