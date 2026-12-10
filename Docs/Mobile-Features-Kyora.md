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

- Pantalla de inicio con seis fichas: **Calendar, Notes, Music, Server, Chat, Config**.
- Barra superior con «KYORA ECOSYSTEM» (vuelve al inicio), la hora, la sección abierta y los iconos de estado.
- Barra inferior con **6 apps favoritas** que se pueden cambiar (mantener un lugar para editarlo).
- Ficha de la canción que suena, abajo a la izquierda; tocarla vuelve a Music.
- Botón «Atrás» y botón de «Regresar» en las esquinas inferiores.
- Gestos:
  - Deslizar hacia arriba → cuadrícula de todas las apps, con filtro A–Z.
  - Deslizar a la izquierda → panel de estado.
  - Dos toques en zona vacía → crear una división (carpeta) con nombre.
  - Mantener una app → menú (cambiar de app, cambiar icono, dejar el lugar vacío).
- Pantalla de inicio (launcher): puede configurarse como launcher predeterminado del teléfono (Config › Pantalla de inicio).
- Gestos configurables (Config › Gestos).
- Barras de Android ocultas: aparecen al deslizar desde el borde y se esconden solas.
- Estilo holograma con fondo que se tiñe con el color de la portada de la canción en reproducción.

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
- Varios calendarios: crear, ocultar y mostrar.
- Agenda:
  - **Hábitos**: días asignados, racha y casilla del día actual.
  - **Recordatorios**: con fecha y hora.
  - **Tareas**: con fecha límite opcional; quitar las hechas.
- Sincronización con Supabase (requiere `Server/supabase/calendar.sql`); también se guarda en el teléfono.

## 5. Notes

- Crear, editar y borrar notas. Se guardan solo en el teléfono.
- Dictado por voz (micrófono).
- Subir una nota al servidor («Mi nube») como archivo `.md`.

## 6. Music

- Carrusel de álbumes en paralelogramo.
- Reproducir: tocar el álbum central lo pone; al entrar puede empezar a sonar sola («Reproducir al entrar», en Config).
- Controles: reproducir/pausar, siguiente, anterior, barra de avance.
- Abrir la lista de canciones de un álbum (mantener el álbum).
- Aleatorio de un álbum o de toda la música.
- Velocidad y tono.
- Favoritas.
- Álbumes:
  - Crear, renombrar, cambiar la portada y borrar.
  - Álbum especial «Enviadas desde la PC».
- Canciones: poner ahora, renombrar, mover a otro álbum y borrar.
- Carpeta de la música (Config › Música): leer, crear carpetas y mover/borrar canciones.
- Duración y carátula de cada canción (lectura de metadatos).
- Reproducción en segundo plano con controles en la notificación.
- Visualizador de niveles de audio (espectro).

## 7. Server (archivos)

- Dos modelos de líneas: **LOCAL** (teléfono) y **SERVIDOR** (Supabase).
- **Local**:
  - Explorar carpetas del teléfono y elegir una carpeta con el selector.
  - Acceso a todos los archivos (permiso de Android).
  - Favoritas de carpetas (con prioridad y quitar).
  - Ver, compartir, renombrar, borrar y subir al servidor.
  - Traer archivos aquí (importar desde otras fuentes).
  - Volver a leer la carpeta.
- **Servidor**:
  - Carpetas: Mi nube, Server PC y Música enviada.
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

Panel de estado (deslizar a la izquierda):

- Wi-Fi, datos móviles y Bluetooth (con accesos directos a sus ajustes).
- Batería.
- Clima.
- Memoria RAM usada.
- Almacenamiento del teléfono y del servidor.

Accesos rápidos del sistema desde la app: Wi-Fi, Bluetooth, red, datos móviles, linterna, ajustes de accesibilidad.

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
- Permisos: ubicación (clima), contactos, archivos, cámara, micrófono, notificaciones.

## 15. Requisitos y limitaciones

- **Solo Android**. No hay versión de iPhone.
- **Solo cuentas de administrador**.
- **Siempre en horizontal**.
- Base de datos de Supabase: ejecutar `Server/supabase/calendar.sql` (calendario y agenda), `claude.sql` y `puente.sql` (Chat).
- Notas: solo en el teléfono salvo que se suban al servidor.
- Chat: necesita la PC encendida y los hooks instalados para responder y enviar prompts.
- Compilar el APK: `scripts/Mobile/compilar_movil.bat`.
