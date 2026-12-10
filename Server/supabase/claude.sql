-- =====================================================================================================================
-- Kyora · Avisos de Claude Code en el mismo Server (sin tablas nuevas).
--
-- Para un proyecto que ya existe: pega este archivo entero en Supabase > SQL Editor y pulsa Run, DESPUÉS de server.sql. Se
-- puede ejecutar varias veces sin error. En un proyecto nuevo no hace falta: schema.sql ya incluye todo esto.
--
-- Qué hace:
--   1. ensure_default_conversation(p_name) busca la conversación de tu cuenta POR NOMBRE ("General" si no se dice) y la
--      crea si falta. Antes devolvía la más antigua; ahora cada app pide la suya: el Server usa "General" y los avisos
--      de Claude Code, "Claude".
--   2. Solo en la conversación "Claude" se admiten mensajes de texto sin archivos (los avisos: «kyora · terminó» y el
--      último texto de Claude). En el resto, el Server sigue siendo solo de archivos.
-- Qué NO hace: no borra ni cambia ningún dato.
-- =====================================================================================================================

-- 1. La conversación por nombre ---------------------------------------------------------------------------------------

drop function if exists public.ensure_default_conversation();

create or replace function public.ensure_default_conversation(p_name text default 'General')
returns uuid
language plpgsql security invoker set search_path = public
as $$
declare
  v_name text := coalesce(nullif(btrim(p_name), ''), 'General');
  v_id   uuid;
begin
  if auth.uid() is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if length(v_name) > 40 then
    raise exception 'conversation_name_too_long' using errcode = '22023';
  end if;
  select id into v_id from public.conversations where owner_id = auth.uid() and name = v_name;
  if v_id is null and v_name = 'General' then   -- cuentas antiguas: la primera conversación es la del Server
    select id into v_id from public.conversations where owner_id = auth.uid() order by created_at, id limit 1;
  end if;
  if v_id is null then
    insert into public.conversations (name) values (v_name)
      on conflict (owner_id, name) do nothing
      returning id into v_id;
    if v_id is null then
      select id into v_id from public.conversations where owner_id = auth.uid() and name = v_name;
    end if;
  end if;
  return v_id;
end;
$$;

revoke all on function public.ensure_default_conversation(text) from public, anon;
grant execute on function public.ensure_default_conversation(text) to authenticated;

-- ¿Es la conversación de los avisos de Claude Code?
create or replace function public.is_claude_conversation(p_conversation_id uuid)
returns boolean
language sql stable security invoker set search_path = public
as $$
  select exists (select 1 from public.conversations c where c.id = p_conversation_id and c.name = 'Claude');
$$;

revoke all on function public.is_claude_conversation(uuid) from public, anon;
grant execute on function public.is_claude_conversation(uuid) to authenticated;

-- 2. Texto solo en "Claude" -------------------------------------------------------------------------------------------

-- Registra un envío. En el Server son archivos ya subidos a Storage; en la conversación "Claude" también puede ser solo
-- texto (p_body, hasta 4000 caracteres). Es atómico y se puede repetir con el mismo p_id sin duplicar.
create or replace function public.send_message(
  p_id               uuid,
  p_conversation_id  uuid,
  p_body             text        default null,   -- solo en la conversación "Claude"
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
  v_body        text := null;
  v_rows        integer := 0;
begin
  if auth.uid() is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if jsonb_typeof(v_attachments) <> 'array' then
    raise exception 'attachments_must_be_an_array' using errcode = '22023';
  end if;
  if jsonb_array_length(v_attachments) = 0 then
    if not public.is_claude_conversation(p_conversation_id) then
      raise exception 'attachments_required' using errcode = '22023';
    end if;
    v_body := left(nullif(btrim(coalesce(p_body, '')), ''), 4000);
    if v_body is null then
      raise exception 'body_required' using errcode = '22023';
    end if;
    v_kind := 'text';
  else
    v_mime := lower(coalesce(v_attachments -> 0 ->> 'mime_type', ''));   -- la clase la da el primer archivo
    v_kind := case
                when v_mime like 'image/%' then 'image'
                when v_mime like 'audio/%' then 'audio'
                when v_mime like 'video/%' then 'video'
                when v_mime = ''           then 'other'
                else 'file'
              end::public.message_kind;
  end if;

  insert into public.messages (id, conversation_id, kind, body, status, sent_at, sender_device)
  values (p_id, p_conversation_id, v_kind, v_body, 'sent',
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

-- Tampoco se puede escribir texto saltándose la función, salvo en "Claude".
create or replace function public.messages_no_text()
returns trigger
language plpgsql set search_path = public
as $$
begin
  if (new.body is not null or new.kind = 'text') and not public.is_claude_conversation(new.conversation_id) then
    raise exception 'text_not_allowed' using errcode = '22023';
  end if;
  return new;
end;
$$;

drop trigger if exists messages_no_text on public.messages;
create trigger messages_no_text before insert or update of body, kind on public.messages
  for each row execute function public.messages_no_text();
