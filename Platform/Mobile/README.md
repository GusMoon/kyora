# Mobile · la app del móvil (Android) de Kyora

**Kyora Mobile** (antes «Kyra»): tu música, tus archivos con la PC y la nube, el calendario y los avisos de Claude Code, en el teléfono y **siempre en horizontal**. Usa **tu misma cuenta de Supabase** que la PC; la PC se identifica como `pc` y el móvil como `movil`.

```
Kyora (PC)  ──►  Supabase (base de datos + archivos + tiempo real)  ──►  Mobile (móvil)
            ◄──                                                     ◄──
```

Solo entran **cuentas de administrador verificadas**. Cualquier otra se rechaza y se le cierra la sesión.

## Cómo se ve

Estilo **holograma**: fondo azul marino con líneas de barrido, tarjetas cuadradas de esquinas redondeadas con un filo luminoso, iconos propios de trazo y rótulos en mayúsculas anchas (Orbitron). No hay fondo de pantalla que elegir. **Mientras suena una canción, el color de su portada tiñe toda la app**; al pausar vuelve el azul.

- Arriba a la izquierda, siempre, **KYORA ECOSYSTEM** (tocarlo vuelve al inicio), la hora y la sección abierta; a la derecha, Wi-Fi, datos, BT y batería.
- Abajo en el centro, siempre, la **barra de 6 apps** que eliges (mantener un lugar para cambiarlo).
- Fuera de Music, si hay una canción cargada, su **ficha** abajo a la izquierda: tocarla vuelve a Music.
- El inicio son seis fichas: **Calendar, Notes, Music, Server, Chat y Config**. **Notes** guarda las notas solo en el teléfono, se pueden dictar por voz (micrófono) y deja subir cada una al servidor («Mi nube») como `.md`. En las esquinas de abajo hay dos botones invisibles: el de la izquierda retrocede y el de la derecha regresa a la sección de la que retrocediste.

## Gestos (en cualquier sección)

| Gesto | Qué hace |
|---|---|
| **Deslizar hacia arriba** | La **cuadrícula de todas las apps**. El riel A–Z de la derecha filtra por letra. **Dos toques en una zona vacía** crean una **división** con el nombre que quieras; mantén una app y suéltala sobre una división para meterla (o mantenla sin moverla para su menú). |
| **Deslizar a la izquierda** | El **panel de estado** a la derecha: Wi-Fi, datos, BT, clima, batería, RAM, almacenamiento del teléfono y del servidor. |
| «Atrás» | Cierra lo de encima, luego lo abierto en la sección, luego vuelve al inicio. |

Dentro de una lista o un carrusel el deslizamiento mueve la lista; desde la barra de apps, la de arriba o los fondos, abre lo de arriba.

## Las secciones

| Sección | Qué |
|---|---|
| **Calendar** | La fecha y el clima, el mes en cuadrícula, la lista de calendarios (ocultar o mostrar, crear) y el día por horas con la línea de la hora actual. Tocar una hora crea un evento; tocar uno lo edita o lo borra. Se guarda en el teléfono y se sincroniza con Supabase (necesita `Server\supabase\calendar.sql`). |
| **Music** | Carrusel de álbumes en paralelogramo con el título, la barra de avance y los controles. Tocar el del centro lo pone; **mantener uno abre su lista de canciones**. Al entrar empieza a sonar sola («Reproducir al entrar», en Config). Velocidad y tono, favoritas, mover, renombrar y borrar canciones. |
| **Server** | Dos modelos de líneas: el **teléfono** (tu carpeta local) y los **servidores** (Supabase: Mi nube, Server PC y Música enviada). Tocar uno abre su navegador: fuentes, índice, pila de carpetas en perspectiva y ficha del archivo (abrir, compartir, subir, bajar, borrar, **enviar a la PC**). |
| **Chat** | Claude Code de tu PC como conversación. Arriba a la izquierda, **si la PC está encendida o apagada** (solo ese texto) y qué hace Claude. Los avisos por proyecto; el interruptor **«Control móvil»** y, con él, el **compositor**: escribe o dicta (micrófono) un prompt que entra en Claude cuando termine su turno (y su respuesta vuelve al Chat como aviso «terminó»), y contesta sus permisos con **Aceptar / Denegar / En la PC**. Necesita `Server\supabase\claude.sql` y `puente.sql` y los hooks de `Platform\Desktop\tools\instalar_hooks_claude.py`. |
| **Config** | Cuenta, barra de apps, **iconos**, pantalla de inicio (launcher), clima, música, servidor (límites del plan), carpeta local, contraseñas (bóveda cifrada) y usuarios. |

## Iconos de las apps

Mobile trae un **paquete de 45 iconos** de trazo en su estilo (teléfono, mensajes, correo, cámara, mapas, juegos, banco, viajes, herramientas…). Mantén una app en la cuadrícula (o un lugar de la barra de abajo) → **Cambiar icono…** → elige uno; «Original» devuelve el de siempre y «Sugerido» pone el que le va por su nombre. En Config › Iconos, **«Usar el paquete en todas las apps»** pone el sugerido en las que no elegiste y «Quitar los iconos elegidos» deshace lo hecho a mano.

## Barras de Android

La barra de estado y la de gestos de Android van **ocultas**: salen unos segundos al deslizar desde el borde de arriba (o de abajo) y se esconden solas. Mobile las vuelve a esconder al volver de otra app y al cerrar el teclado. Con el teclado abierto (escribiendo un prompt) también se quitan las barras de Mobile para que quepa el campo.

## Instalar en tu teléfono

1. En la PC, ejecuta **`scripts\Mobile\compilar_movil.bat`**. Crea **`Platform\Mobile\KyoraMobile.apk`** (la primera vez tarda varios minutos).
2. Pasa el APK al teléfono (cable, Drive, correo…) y ábrelo. Android pedirá permiso para instalar apps desconocidas.
3. Entra con **el mismo correo y contraseña** que pusiste en `Server\supabase\.env`.
4. Para el calendario, ejecuta una vez `Server\supabase\calendar.sql` en el SQL Editor de Supabase.

Si ya tenías KyraAdmin, se actualiza encima: el identificador (`com.kyora.kyora_chat`) no cambia y se conservan tus datos.

## Desarrollar

Necesita **Flutter 3.47** o posterior (Dart 3.13.7), **Java 17** y el **SDK de Android** (plataforma 36, build-tools 36.0.0 y NDK 28.2.13676358). En esta PC están en `%LOCALAPPDATA%\kyora-tools` (`v3.47.9\flutter`, `jdk-17`, `android-sdk`); los scripts de `scripts\Mobile` los encuentran solos.

El código de la PC (Kyora de escritorio) está en `Platform\Desktop`.

El APK de *release* se firma con la llave de depuración de la PC (`%USERPROFILE%\.android\debug.keystore`). **Guarda una copia de ese archivo**: un APK firmado con otra llave no se instala encima del que ya tienes.

- Teléfono por USB: activa *Depuración USB* y ejecuta `scripts\Mobile\iniciar_movil.bat` (`-d <id>` si hay varios).
- `flutter analyze` y `flutter test` desde `Platform\Mobile` (sin red). Las pruebas de pantalla usan un teléfono en horizontal de 873 × 393 (`useLandscape` en `test/sections.dart`). Las pruebas en vivo necesitan `KYORA_LIVE=1` y usan tu Supabase real.
- `env.json` (URL y clave pública) lo genera `scripts\Mobile\preparar_movil.bat` y no se sube a git.

| Carpeta | Contenido |
|---|---|
| `lib/ui/holo/` | El estilo holograma: colores y letras (`holo.dart`), fondo, tarjetas, iconos propios, iconos de apps teñidos, menús y la proyección isométrica. |
| `lib/ui/mobile_shell.dart` | El contenedor: barra de arriba, inicio, barra de apps, ficha de lo que suena y gestos. |
| `lib/ui/apps/`, `lib/ui/status/` | La cuadrícula de apps y el panel de estado. |
| `lib/ui/calendar/`, `music/`, `server/`, `chat/`, `config/` | Las secciones. |
| `lib/data/`, `lib/state/` | Contrato con Supabase, almacenes locales y controladores. |
| `android/` | `MainActivity.kt` (música, apps, sistema, Vault) y `ListenService.kt` (escuchar los avisos en segundo plano). |

El contrato con Supabase está en `Server\supabase\MODELO.md` y `endpoints.md`.

## Si algo no va

| Síntoma | Qué hacer |
|---|---|
| «Correo o contraseña incorrectos» | Usa el usuario de *Authentication > Users*. |
| «Mobile es solo para cuentas de administrador» | Entra con la cuenta de administrador. |
| «Falta crear la base de datos» | Ejecuta `Server\supabase\schema.sql` en el SQL Editor. |
| «Falta crear el calendario» | Ejecuta `Server\supabase\calendar.sql` en el SQL Editor. |
| «Esta app se compiló sin los datos de Supabase» | Ejecuta `scripts\Mobile\preparar_movil.bat` y vuelve a compilar. |
| «Sin conexión» | Revisa internet; la app reintenta sola. |
