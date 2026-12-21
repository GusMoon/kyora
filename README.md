# Kyora

Kyora es un ecosistema personal de un solo administrador. Lo forman tres partes que comparten un mismo backend:

- **Kyora de escritorio** (Windows 11, Python + PySide6): ventanas y escritorios, buscador, chat de archivos, música, notas, control de la PC y puente con Claude Code.
- **Kyora Mobile** (Android, Flutter): la app de administración en horizontal, con chat, archivos, música, bóveda de contraseñas, calendario, notas, Claude y control de la PC y de las televisiones por Wi-Fi.
- **HERA** (Android, Flutter): una segunda app para familia y amigos, con cuentas de visitante, un chat individual con el administrador, música, archivos, recordatorios y control de televisores.
- **Server** (Supabase): Postgres con seguridad por fila, Storage, Realtime y una función de cuentas, compartidos por todas las partes.

El punto de partida para entender el proyecto es el documento raíz del ecosistema. Los datos y el SQL están en una carpeta propia.

## Documentación

| Documento | Para qué |
|---|---|
| [docs/ecosystemRootDoc.md](docs/ecosystemRootDoc.md) | Documento raíz: qué es Kyora, funciones, particiones, arquitectura, administración del servidor y Git. |
| [docs/bridgePcMobile.md](docs/bridgePcMobile.md) | Puente entre la PC y el móvil. |
| [docs/comandos.md](docs/comandos.md) | Comandos y tareas habituales. |
| [docs/design/designSystem.md](docs/design/designSystem.md) | Sistema de diseño de Kyora Desktop, Kyora Mobile y HERA. |
| [docs/diseno.md](docs/diseno.md) | Norma completa de diseño de Kyora Desktop, con su historial. |
| [docs/changesNewDay.md](docs/changesNewDay.md) | Cambios de la reducción del 28/11/2026. |
| [docs/screenSketches/heraIniciative/](docs/screenSketches/heraIniciative/) | Bocetos de pantallas de HERA, en claro y oscuro. |

### Datos (`docs/data/`)

| Archivo | Para qué |
|---|---|
| [dataModelDoc.md](docs/data/dataModelDoc.md) | Modelo de datos: tablas, accesos, Edge Functions, Storage y protocolos. |
| [endpoints.md](docs/data/endpoints.md) | Endpoints de Supabase que usan las apps, con ejemplos. |
| [schema.sql](docs/data/schema.sql) | Esquema base. Se puede ejecutar varias veces; no borra nada. |
| [server.sql](docs/data/server.sql) | Módulo del Server de archivos sin borrado automático. |
| [claude.sql](docs/data/claude.sql) | Módulo de los avisos de Claude Code. |
| [puente.sql](docs/data/puente.sql) | Módulo del puente PC ↔ móvil con Claude Code. |
| [calendar.sql](docs/data/calendar.sql) | Módulo del calendario de Kyora Mobile. |
| [hera.sql](docs/data/hera.sql) | Módulo de HERA: chat familiar, contraseñas y ubicación. |
| [vaciado.sql](docs/data/vaciado.sql) | Limpieza destructiva. Solo para una base existente, con respaldo previo. |

Orden de instalación en una base nueva: `schema.sql` y después los módulos opcionales (`server.sql`, `claude.sql`, `puente.sql`, `calendar.sql`, `hera.sql`).

## Código y configuración

| Ruta | Contenido |
|---|---|
| [platform/desktop/](platform/desktop/) | Kyora de escritorio (Python, pruebas con pytest). |
| [platform/mobile/](platform/mobile/) | Kyora Mobile y HERA (Flutter). Léelo en [platform/mobile/README.md](platform/mobile/README.md). |
| [server/supabase/](server/supabase/) | Carpeta de Supabase: funciones de cuentas y puesta en marcha. Léelo en [server/supabase/README.md](server/supabase/README.md). |
| [docs/scripts/rootScripts.md](docs/scripts/rootScripts.md) | Explicación de todos los scripts que quedan: actualizar Kyora, arrancarla con Windows y compilar la app del móvil. |
| [globalAssets/](globalAssets/) | Fuentes y logo compartidos. |

Las credenciales (`server/supabase/.env`) y los APK no están en Git.
