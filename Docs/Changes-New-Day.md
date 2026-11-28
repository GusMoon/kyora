# Changes-New-Day

Proyecto Kyora · 28/11/2026

Decisiones tomadas con Gustavo. Este documento registra lo decidido; no ejecuta cambios.

## 1. Decisiones

| Tema | Decisión |
|---|---|
| Sistema de usuarios | Solo se deja de desarrollar. No se elimina código ni tablas de cuentas (`profiles`, `is_admin()`, RLS). |
| Chat familiar | Se va (tablas `family_*`, bucket `family-files` y su código). Ver pendientes sobre `dm_*`. |
| KyraFamily | Se elimina. Queda solo KyraAdmin. |
| Kyra (móvil) | Se queda con chat, música, configuración, contraseñas y diseño visual. Se van calendario, finanzas, alarmas, hábitos y demás funciones no listadas. |
| IA local (Ollama), avatar y Segundo Cerebro | Se archivan (no se borran). |
| Nube (`cloud/` en Storage) | Se vacía el contenido, pero se conserva la lógica. |
| Carpeta `Family` | Se renombra a `Platform`, en un commit aparte y después del respaldo. |

## 2. Qué se conserva

- **PC (Kyora):** chat con Supabase (servidor de archivos), música de YouTube, configuración, diseño visual (fondos y elementos visuales).
- **Móvil (Kyra, solo KyraAdmin):** chat, música, configuración, contraseñas, diseño visual.
- **Supabase:** Storage, sistema de cuentas (sin desarrollo nuevo), música.

## 3. Tablas de Supabase

| Tabla / grupo | Estado |
|---|---|
| `profiles`, funciones de cuentas e `is_admin()` | Conservar |
| `conversations`, `messages`, `attachments` | Conservar |
| `music_tracks` | Conservar |
| `vault_meta`, `vault_entries` (contraseñas) | Conservar |
| Bucket `chat-files` (Storage) | Conservar |
| `family_*`, bucket `family-files` | Eliminar |
| `tasks`, `tags`, `task_tags` | Eliminar (no listadas) |
| `habits`, `habit_checks` | Eliminar |
| `events`, `reminders` | Eliminar |
| `finance_categories`, `finance_entries` | Eliminar |
| `feature_requests` | Eliminar |
| `chat_commands`, `dm_*` | Pendiente de confirmar |

## 4. Pendientes antes de borrar nada

- Respaldo: commit de todo el trabajo sin confirmar (42 modificados, 9 borrados, 27 sin seguir) en una rama nueva, más tag.
- Exportar la base de Supabase (`pg_dump` o CSV) antes de cualquier `DROP`.
- Confirmar si `dm_*` (chats privados de Kyra) y `chat_commands` se quedan o se van.
- Archivar IA, avatar y Segundo Cerebro en una rama `ideas/ia` antes de quitarlos de la rama principal.
- Quitar el código que consulta cada tabla antes de eliminarla en Supabase.
- Editar `schema.sql` y `cleanup-expired` (y su `pg_cron`) para que no recreen ni consulten tablas eliminadas.
- Vaciar `cloud/` en Storage, sin tocar la lógica que la usa.
- Renombrar `Family` a `Platform` y recrear el `.venv` con `py -3.14 -m venv`; actualizar los `.bat` de `Scripts/`.

## 5. Orden propuesto

1. Respaldo del repositorio y de la base de datos.
2. Archivar IA, avatar y Segundo Cerebro.
3. Quitar Merida, KyraFamily, chat familiar y funciones no listadas (código y pruebas).
4. Renombrar `Family` a `Platform`.
5. Actualizar `schema.sql` y la limpieza automática.
6. Eliminar tablas y vaciar `cloud/` en Supabase.
