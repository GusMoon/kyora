-- =====================================================================================================================
-- Kyora · Server: solo archivos (sin mensajes de texto) y SIN borrado automático.
--
-- Para un proyecto que ya existe: pega este archivo entero en Supabase > SQL Editor y pulsa Run. Se puede ejecutar varias
-- veces sin error. En un proyecto nuevo no hace falta: schema.sql ya incluye todo esto.
--
-- Qué hace:
--   1. Quita la tarea programada que borraba archivos (kyora-cleanup-expired). A partir de aquí nada se borra solo: ni los
--      archivos del Server ni las canciones enviadas al móvil. Se borran cuando tú los borras desde la PC o el móvil.
--   2. El Server solo admite archivos: send_message exige adjuntos y un disparador rechaza mensajes de texto.
-- Qué NO hace: no borra ningún dato. Los mensajes de texto antiguos se quedan guardados (las apps ya no los enseñan).
--
-- Opcional, desde la consola:  supabase functions delete cleanup-expired
-- =====================================================================================================================

-- 1. Sin borrado automático ------------------------------------------------------------------------------------------

do $$ begin
  perform cron.unschedule('kyora-cleanup-expired');
exception when others then null;   -- no estaba programada (o pg_cron no está activado)
end $$;

-- 2. Solo archivos ----------------------------------------------------------------------------------------------------

create or replace function public.send_message(
  p_id               uuid,
  p_conversation_id  uuid,
  p_body             text        default null,   -- ya no se usa (se conserva para no cambiar la firma)
  p_sent_at          timestamptz default now(),
  p_device           text        default 'unknown',
  p_attachments      jsonb       default '[]'::jsonb
)
returns jsonb
language plpgsql security invoker set search_path = public
as $$
declare
  v_attachments jsonb := coalesce(p_attachments, '[]'::jsonb);
  v_kind        public.message_kind;
  v_mime        text;
  v_rows        integer := 0;
begin
  if auth.uid() is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if jsonb_typeof(v_attachments) <> 'array' then
    raise exception 'attachments_must_be_an_array' using errcode = '22023';
  end if;
  if jsonb_array_length(v_attachments) = 0 then
    raise exception 'attachments_required' using errcode = '22023';
  end if;

  v_mime := lower(coalesce(v_attachments -> 0 ->> 'mime_type', ''));   -- la clase la da el primer archivo
  v_kind := case
              when v_mime like 'image/%' then 'image'
              when v_mime like 'audio/%' then 'audio'
              when v_mime like 'video/%' then 'video'
              when v_mime = ''           then 'other'
              else 'file'
            end::public.message_kind;

  insert into public.messages (id, conversation_id, kind, body, status, sent_at, sender_device)
  values (p_id, p_conversation_id, v_kind, null, 'sent',
          coalesce(p_sent_at, now()), coalesce(nullif(btrim(p_device), ''), 'unknown'))
  on conflict (id) do nothing;
  get diagnostics v_rows = row_count;

  if v_rows > 0 then
    insert into public.attachments (message_id, storage_path, file_name, mime_type, size_bytes,
                                    width, height, duration_ms, thumb_path)
    select p_id,
           a ->> 'storage_path',
           coalesce(nullif(a ->> 'file_name', ''), 'archivo'),
           coalesce(nullif(a ->> 'mime_type', ''), 'application/octet-stream'),
           coalesce((a ->> 'size_bytes')::bigint, 0),
           (a ->> 'width')::integer,
           (a ->> 'height')::integer,
           (a ->> 'duration_ms')::integer,
           a ->> 'thumb_path'
      from jsonb_array_elements(v_attachments) a;
  elsif not exists (select 1 from public.messages where id = p_id) then
    raise exception 'message_id_taken' using errcode = '42501';   -- ese id es de otra cuenta
  end if;

  return public.message_json(p_id);
end;
$$;

-- Tampoco se puede escribir texto saltándose la función (insertando en la tabla).
create or replace function public.messages_no_text()
returns trigger
language plpgsql set search_path = public
as $$
begin
  if new.body is not null or new.kind = 'text' then
    raise exception 'text_not_allowed' using errcode = '22023';
  end if;
  return new;
end;
$$;

drop trigger if exists messages_no_text on public.messages;
create trigger messages_no_text before insert or update of body, kind on public.messages
  for each row execute function public.messages_no_text();

-- Si algún día quieres borrar los mensajes de texto antiguos (no se puede deshacer), quita los guiones y ejecuta:
-- delete from public.messages m where not exists (select 1 from public.attachments a where a.message_id = m.id);
