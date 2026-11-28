-- =====================================================================================================================
-- Kyora · VACIADO: quita de tu base de datos de Supabase lo que Kyora dejó de usar (decisiones del 28/11/2026).
--
--   ESTE ARCHIVO BORRA DATOS Y NO SE PUEDE DESHACER. Se ejecuta UNA sola vez.
--
-- Borra:  tareas (tasks, tags, task_tags), hábitos (habits, habit_checks), calendario (events, reminders),
--         finanzas (finance_categories, finance_entries), mejoras (feature_requests), el chat familiar (family_*),
--         el chat privado 1 a 1 (dm_*), sus funciones y las políticas del bucket family-files.
-- NO toca: cuentas (profiles, is_admin), chat (conversations, messages, attachments), música (music_tracks),
--          contraseñas (vault_meta, vault_entries, sync_guard), chat_commands, server_stats ni el bucket chat-files.
--
-- ANTES de ejecutarlo (en este orden; ver MODELO.md, «Aplicar los cambios»):
--   1. Haz el respaldo de los datos (la consulta de exportación de MODELO.md) y descarga los archivos que quieras guardar.
--   2. Despliega las funciones nuevas: cleanup-expired y admin-users (la versión anterior consulta tablas que aquí se borran).
--   3. Instala la app nueva en el teléfono y abre la versión nueva de Kyora en la PC.
--
-- Los ARCHIVOS de Storage no se pueden borrar con SQL (Supabase lo bloquea y dejaría archivos huérfanos). Hazlo en el panel:
--   · Storage > chat-files > <tu id de usuario> > cloud   → selecciona todo y bórralo (la carpeta volverá a crearse sola).
--   · Storage > family-files > «Empty bucket» y después «Delete bucket».
--
-- Cómo ejecutarlo: Supabase > SQL Editor > pega TODO el archivo, cambia 'NO' por 'BORRAR' en la línea marcada y pulsa Run.
-- Todo va en una transacción: si algo falla, no se borra nada. Después ejecuta schema.sql.
-- =====================================================================================================================

begin;

do $$
declare
  confirmacion text := 'NO';   -- <<<<<<  escribe aquí BORRAR para confirmar
begin
  if confirmacion <> 'BORRAR' then
    raise exception 'Vaciado cancelado: no se confirmó. Lee la cabecera de vaciado.sql.';
  end if;
end $$;


-- 1. Políticas del bucket family-files (viven en storage.objects, así que no caen al borrar las tablas; dependen de
--    is_family_member(), que se borra más abajo).
drop policy if exists "family-files: member select" on storage.objects;
drop policy if exists "family-files: member insert" on storage.objects;
drop policy if exists "family-files: member update" on storage.objects;
drop policy if exists "family-files: sender delete" on storage.objects;


-- 2. dm_visible devuelve filas de dm_messages: tiene que irse antes que la tabla.
drop function if exists public.dm_visible(uuid);


-- 3. Las tablas, en una sola sentencia (así se resuelven las claves ajenas entre ellas). SIN «cascade» a propósito: si
--    algo que no está en esta lista dependiera de una de ellas, esto falla y no se borra nada.
--    Con cada tabla caen sus índices, políticas, disparadores y su publicación en Realtime.
drop table if exists
  public.family_call_signals,
  public.family_calls,
  public.family_attachments,
  public.family_messages,
  public.family_members,
  public.events,
  public.task_tags,
  public.tasks,
  public.tags,
  public.habit_checks,
  public.habits,
  public.reminders,
  public.finance_entries,
  public.finance_categories,
  public.feature_requests,
  public.dm_hidden_messages,
  public.dm_thread_state,
  public.dm_messages,
  public.dm_threads;


-- 4. Funciones del chat familiar.
drop function if exists public.family_send_message(uuid, text, timestamptz, text, jsonb);
drop function if exists public.family_list_messages(timestamptz, timestamptz, integer);
drop function if exists public.family_message_json(uuid);
drop function if exists public.add_family_member(text);
drop function if exists public.remove_family_member(text);
drop function if exists public.family_members();
drop function if exists public.is_family_member();


-- 5. Funciones del chat privado 1 a 1.
drop function if exists public.dm_open_thread(uuid);
drop function if exists public.dm_list_threads();
drop function if exists public.dm_list_messages(uuid, timestamptz, timestamptz, integer);
drop function if exists public.dm_send(uuid, uuid, text, timestamptz, text);
drop function if exists public.dm_hide_message(uuid);
drop function if exists public.dm_clear_thread(uuid);
drop function if exists public.dm_mark_read(uuid);
drop function if exists public.dm_directory();
drop function if exists public.dm_thread_json(uuid);
drop function if exists public.dm_person_json(uuid);
drop function if exists public.dm_is_participant(uuid);
drop function if exists public.dm_can_chat();
drop function if exists public.dm_admin_threads();
drop function if exists public.dm_admin_messages(uuid, timestamptz, integer);
drop function if exists public.dm_admin_delete_message(uuid);
drop function if exists public.dm_admin_delete_thread(uuid);

commit;


-- Comprobación: deben quedar exactamente 8 tablas (attachments, chat_commands, conversations, messages, music_tracks,
-- profiles, vault_entries, vault_meta) y ninguna función family_* ni dm_*.
select 'tabla' as tipo, c.relname as nombre
  from pg_class c join pg_namespace n on n.oid = c.relnamespace
 where n.nspname = 'public' and c.relkind = 'r'
union all
select 'función', p.proname
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public'
order by 1 desc, 2;
