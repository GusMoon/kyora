# Kyra · la app del móvil (Android) de Kyora

**KyraAdmin**: el chat con la PC, la música que te mandas, tus contraseñas y la nube, en el teléfono. Usa **tu misma cuenta de Supabase** que la PC; la PC se identifica como `pc` y el móvil como `movil`.

```
Kyora (PC)  ──►  Supabase (base de datos + archivos + tiempo real)  ──►  Kyra (móvil)
            ◄──                                                     ◄──
```

Solo entran **cuentas de administrador verificadas**. Cualquier otra se rechaza y se le cierra la sesión. Desde el 28/11/2026 no existe KyraFamily; lo que se retiró y cómo recuperarlo está en `Docs/Changes-New-Day.md`.

## Qué hace

| Parte | Qué |
|---|---|
| **Inicio** | La hora, el clima (con el detalle por horas), el estado del teléfono, accesos de red y el reproductor. |
| **Pantalla de inicio (launcher)** | Opcional: Kyra puede ser tu launcher, con la lista de apps y las 8 apps rápidas. |
| **Gestos** | Pellizcar abre las funciones; separar los dedos, las apps; tocar dos veces el fondo apaga la pantalla (requiere el permiso de accesibilidad). |
| **Música** | Las canciones que la PC manda con «Descargar», tus álbumes y tu música del teléfono; velocidad y tono, favoritas. |
| **Nube** (en Configuración) | Cuánto ocupa tu Supabase (avisa al 80 %), los archivos del servidor, la carpeta local (**Vault**, desde la que se sube a la nube) y el **chat con la PC**. |
| **Contraseñas** (en Configuración) | Bóveda cifrada en el teléfono con tu contraseña maestra. Sin ella no hay recuperación. |
| **Usuarios** (en Configuración) | Crear cuentas, ver quién está en línea, cambiar rol o quitar. |
| **Configuración** | Fondo de pantalla (los colores salen de él), pantalla de inicio, clima, música, servidor, gestos y cuenta. |

El chat: historial de la conversación *General*, tiempo real, mensajes **en espera** que salen solos al volver la conexión, fotos y archivos de hasta 50 MB, y mantener pulsado para copiar o borrar.

## Instalar en tu teléfono

1. En la PC, ejecuta **`Scripts\Kyra\compilar_movil.bat`**. Crea **`Platform\Kyra\KyraAdmin.apk`** (la primera vez tarda varios minutos).
2. Pasa el APK al teléfono (cable, Drive, correo…).
3. Ábrelo. Android pedirá permiso para instalar apps desconocidas desde la app que usaste.
4. Entra con **el mismo correo y contraseña** que pusiste en `Server\supabase\.env`.

Si ya tenías KyraAdmin, se actualiza encima: el identificador (`com.kyora.kyora_chat`) no cambia. Si tenías KyraFamily, desinstálala a mano.

## Desarrollar

Necesita **Flutter 3.47** o posterior (Dart 3.13.7), Java y el SDK de Android.

- Teléfono por USB: activa *Depuración USB* y ejecuta `Scripts\Kyra\iniciar_movil.bat` (`-d <id>` si hay varios).
- `flutter analyze` y `flutter test` desde `Platform\Kyra` (sin red). Las pruebas en vivo necesitan `KYORA_LIVE=1` y usan tu Supabase real.
- `env.json` (URL y clave pública) lo genera `Scripts\Kyra\preparar_movil.bat` y no se sube a git. La app no lleva tu correo ni tu contraseña.

| Carpeta | Contenido |
|---|---|
| `lib/data/` | Contrato con Supabase (`chat_repository.dart`) y almacenes locales. |
| `lib/state/` | Controladores (chat, música, nube, contraseñas, servidor…). |
| `lib/ui/` | Pantallas y componentes (`ui/widgets`, `ui/cyber`, `ui/hud`, `ui/nav`). |
| `lib/models/`, `lib/util/` | Modelos y utilidades. |
| `android/` | `MainActivity.kt` (música, apps, sistema, Vault) y `KyraLockService.kt` (apagar la pantalla). |

El contrato con Supabase está en `Server\supabase\MODELO.md` y `endpoints.md`.

## Si algo no va

| Síntoma | Qué hacer |
|---|---|
| «Correo o contraseña incorrectos» | Usa el usuario de *Authentication > Users*. |
| «Kyra es solo para cuentas de administrador» | Entra con la cuenta de administrador. |
| «Falta crear la base de datos» | Ejecuta `Server\supabase\schema.sql` en el SQL Editor. |
| «Esta app se compiló sin los datos de Supabase» | Ejecuta `Scripts\Kyra\preparar_movil.bat` y vuelve a compilar. |
| «Sin conexión» | Revisa internet; la app reintenta sola. |
| Comprobar PC → base de datos | `Scripts\Kyora\probar_chat.bat --send`. |

No incluye: avisos con la app cerrada, guardar canciones con la app cerrada, ni iPhone.
