-- =====================================================================================================================
-- Kyora · esquema completo de Supabase (chat, música, cuentas, comandos y contraseñas)
--
-- Pégalo entero en Supabase > SQL Editor y pulsa Run. Se puede ejecutar varias veces sin error (es idempotente).
-- Crea: los tipos, las tablas, la seguridad por fila (RLS), el bucket privado de archivos con sus políticas, la publicación
-- para Realtime y las funciones RPC que usan las apps como «endpoints». El detalle está en MODELO.md.
--
-- Este archivo NO borra nada. Para quitar de una base ya existente lo que Kyora dejó de usar: vaciado.sql (una sola vez).
--
-- Modelo: el ADMINISTRADOR (tú) con varios dispositivos (PC y móvil) entra con la misma cuenta de Supabase Auth.
-- Cada fila es de su dueño (owner_id = auth.uid()); nadie más ve ni toca nada, salvo la música: cada canción que la PC
-- manda a un PASANTE la ve y la baja ese pasante. Los pasantes no usan el chat.
-- =====================================================================================================================

-- ---------------------------------------------------------------------------------------------------------------------
-- 1. Tipos
-- ---------------------------------------------------------------------------------------------------------------------

-- Qué clase de contenido es un mensaje (cualquiera: texto, fotos, audios, vídeos, archivos y todo lo demás).
do $$ begin
  create type public.message_kind as enum ('text', 'image', 'file', 'audio', 'video', 'other');
exception when duplicate_object then null; end $$;

-- Estado de envío: 'pending' = en espera (el dispositivo aún no consiguió enviarlo), 'sent' = enviado.
-- Para añadir más estados después: alter type public.message_status add value 'delivered';
do $$ begin
  create type public.message_status as enum ('pending', 'sent');
exception when duplicate_object then null; end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- 2. Tablas
-- ---------------------------------------------------------------------------------------------------------------------

-- Conversaciones (canales). Kyora crea "General" (el Server) y "Claude" (los avisos de Claude Code) la primera vez
-- que se piden (ensure_default_conversation).
create table if not exists public.conversations (
  id          uuid        primary key default gen_random_uuid(),
  owner_id    uuid        not null default auth.uid() references auth.users (id) on delete cascade,
  name        text        not null default 'General' check (length(btrim(name)) > 0),
  created_at  timestamptz not null default now()
);
create unique index if not exists conversations_owner_name_key on public.conversations (owner_id, name);

-- Mensajes. El id lo genera el dispositivo que envía: así, si reintenta un envío (sin internet, corte...), no se duplica.
create table if not exists public.messages (
  id              uuid                  primary key,
  conversation_id uuid                  not null references public.conversations (id) on delete cascade,
  owner_id        uuid                  not null default auth.uid() references auth.users (id) on delete cascade,
  sender_device   text                  not null default 'unknown',      -- 'pc', 'phone'...
  kind            public.message_kind   not null default 'text',
  body            text,                                                  -- el texto (o el pie de una foto o archivo)
  status          public.message_status not null default 'sent',
  sent_at         timestamptz           not null default now(),          -- la hora de envío, según el dispositivo
  created_at      timestamptz           not null default now(),          -- la hora en que llegó al servidor
  edited_at       timestamptz,
  deleted_at      timestamptz,                                           -- borrado suave: el mensaje deja de salir
  metadata        jsonb                 not null default '{}'::jsonb,    -- lo que haga falta (respuesta a otro mensaje...)
  constraint messages_text_needs_body check (kind <> 'text' or coalesce(length(body), 0) > 0)
);
create index if not exists messages_conversation_sent_idx on public.messages (conversation_id, sent_at desc, id desc);
create index if not exists messages_conversation_created_idx on public.messages (conversation_id, created_at);
-- Cuándo confirmó otro dispositivo que ya guardó el envío (confirm_messages_received). Es solo informativo: nada se borra
-- solo; los archivos se quedan hasta que el dueño los borra.
alter table public.messages add column if not exists received_at timestamptz;
create index if not exists messages_received_idx on public.messages (received_at) where received_at is not null;

-- Adjuntos de un mensaje (varios por mensaje). El archivo vive en Storage (bucket chat-files); aquí solo sus datos.
create table if not exists public.attachments (
  id            uuid        primary key default gen_random_uuid(),
  message_id    uuid        not null references public.messages (id) on delete cascade,
  owner_id      uuid        not null default auth.uid() references auth.users (id) on delete cascade,
  storage_path  text        not null,                                   -- <owner_id>/<conversation_id>/<message_id>/<archivo>
  file_name     text        not null,
  mime_type     text        not null default 'application/octet-stream',
  size_bytes    bigint      not null default 0 check (size_bytes >= 0),
  width         integer,                                                -- fotos y vídeos
  height        integer,
  duration_ms   integer,                                                -- audios y vídeos
  thumb_path    text,                                                   -- miniatura en Storage (opcional)
  created_at    timestamptz not null default now()
);
create index if not exists attachments_message_idx on public.attachments (message_id);

-- ---------------------------------------------------------------------------------------------------------------------
-- 2b. Perfiles y roles: 'admin' (tú: chat y música) o 'intern' (pasante: solo recibe música).
--     Toda cuenta nueva entra como pasante. Los usuarios que ya existían al ejecutar esto por primera vez
--     (tú) quedan como administrador.
-- ---------------------------------------------------------------------------------------------------------------------

create table if not exists public.profiles (
  id          uuid        primary key references auth.users (id) on delete cascade,
  username    text        not null check (char_length(btrim(username)) between 3 and 24),
  email       text,
  role        text        not null default 'intern' check (role in ('admin', 'intern')),
  created_at  timestamptz not null default now(),
  -- Cuentas que crea el administrador (ver §7b): verified = la persona ya canjeó su código de 6 dígitos.
  verified         boolean     not null default false,
  code_hash        text,
  code_expires_at  timestamptz,
  code_attempts    integer     not null default 0,
  last_seen        timestamptz
);
create unique index if not exists profiles_username_key on public.profiles (lower(username));

-- Tabla que ya existía sin esas columnas: se añaden, y SOLO esta vez las cuentas que ya había quedan verificadas
-- (así no se vuelve a pedir código a nadie; volver a ejecutar el script no verifica cuentas nuevas).
do $$ begin
  if not exists (select 1 from information_schema.columns
                  where table_schema = 'public' and table_name = 'profiles' and column_name = 'verified') then
    alter table public.profiles add column verified boolean not null default true;
    alter table public.profiles alter column verified set default false;
    alter table public.profiles add column if not exists code_hash text;
    alter table public.profiles add column if not exists code_expires_at timestamptz;
    alter table public.profiles add column if not exists code_attempts integer not null default 0;
    alter table public.profiles add column if not exists last_seen timestamptz;
  end if;
end $$;

-- ¿Quien llama es administrador? (security definer: así las políticas pueden consultarlo sin depender de la seguridad por fila)
create or replace function public.is_admin()
returns boolean
language sql stable security definer set search_path = public
as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role = 'admin' and verified);
$$;
revoke all on function public.is_admin() from public, anon;
grant execute on function public.is_admin() to authenticated;

alter table public.profiles enable row level security;
revoke all on public.profiles from anon;
drop policy if exists "profiles: own select" on public.profiles;
create policy "profiles: own select" on public.profiles for select to authenticated
  using (id = (select auth.uid()));
-- Sin políticas de insert/update/delete: los perfiles solo los crea el trigger de abajo. Cada quien lee el suyo; el administrador
-- lee todos (así puede comprobar que un pasante existe al mandarle música). is_admin() es security definer: no hay recursión.
drop policy if exists "profiles: admin select" on public.profiles;
create policy "profiles: admin select" on public.profiles for select to authenticated
  using ((select public.is_admin()));

-- Cada usuario nuevo de Supabase Auth recibe su perfil de pasante. El nombre de usuario viaja en los metadatos del registro
-- (auth.signUp(..., data: {username})); si falta, está repetido o no es válido, se le pone uno provisional.
create or replace function public.handle_new_user()
returns trigger
language plpgsql security definer set search_path = public
as $$
declare
  v_name text := btrim(coalesce(new.raw_user_meta_data ->> 'username', ''));
begin
  if char_length(v_name) not between 3 and 24 then
    v_name := 'usuario-' || substr(new.id::text, 1, 6);
  end if;
  begin
    insert into public.profiles (id, username, email, role) values (new.id, v_name, new.email, 'intern');
  exception when unique_violation then
    insert into public.profiles (id, username, email, role)
    values (new.id, left(v_name, 17) || '-' || substr(new.id::text, 1, 6), new.email, 'intern');
  end;
  return new;
end;
$$;
revoke all on function public.handle_new_user() from public, anon, authenticated;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- Solo la primera vez (tabla vacía): quienes ya existían son administradores.
insert into public.profiles (id, username, email, role, verified)
select u.id,
       case when char_length(regexp_replace(split_part(coalesce(u.email, ''), '@', 1), '[^A-Za-z0-9_.-]', '', 'g')) >= 3
            then left(regexp_replace(split_part(u.email, '@', 1), '[^A-Za-z0-9_.-]', '', 'g'), 24)
            else 'admin-' || substr(u.id::text, 1, 6) end,
       u.email, 'admin', true
  from auth.users u
 where not exists (select 1 from public.profiles)
on conflict do nothing;

-- ---------------------------------------------------------------------------------------------------------------------
-- 3. Seguridad por fila (RLS): cada uno ve y toca solo lo suyo
-- ---------------------------------------------------------------------------------------------------------------------

alter table public.conversations enable row level security;
alter table public.messages      enable row level security;
alter table public.attachments   enable row level security;

revoke all on public.conversations, public.messages, public.attachments from anon;

-- conversations
drop policy if exists "conversations: owner select" on public.conversations;
drop policy if exists "conversations: owner insert" on public.conversations;
drop policy if exists "conversations: owner update" on public.conversations;
drop policy if exists "conversations: owner delete" on public.conversations;
create policy "conversations: owner select" on public.conversations for select to authenticated
  using (owner_id = (select auth.uid()));
create policy "conversations: owner insert" on public.conversations for insert to authenticated
  with check (owner_id = (select auth.uid()) and (select public.is_admin()));   -- los pasantes no usan el chat
create policy "conversations: owner update" on public.conversations for update to authenticated
  using (owner_id = (select auth.uid())) with check (owner_id = (select auth.uid()));
create policy "conversations: owner delete" on public.conversations for delete to authenticated
  using (owner_id = (select auth.uid()));

-- messages (solo se puede escribir en conversaciones propias)
drop policy if exists "messages: owner select" on public.messages;
drop policy if exists "messages: owner insert" on public.messages;
drop policy if exists "messages: owner update" on public.messages;
drop policy if exists "messages: owner delete" on public.messages;
create policy "messages: owner select" on public.messages for select to authenticated
  using (owner_id = (select auth.uid()));
create policy "messages: owner insert" on public.messages for insert to authenticated
  with check (
    owner_id = (select auth.uid())
    and (select public.is_admin())
    and exists (select 1 from public.conversations c where c.id = conversation_id and c.owner_id = (select auth.uid()))
  );
create policy "messages: owner update" on public.messages for update to authenticated
  using (owner_id = (select auth.uid())) with check (owner_id = (select auth.uid()));
create policy "messages: owner delete" on public.messages for delete to authenticated
  using (owner_id = (select auth.uid()));

-- attachments (solo en mensajes propios)
drop policy if exists "attachments: owner select" on public.attachments;
drop policy if exists "attachments: owner insert" on public.attachments;
drop policy if exists "attachments: owner update" on public.attachments;
drop policy if exists "attachments: owner delete" on public.attachments;
create policy "attachments: owner select" on public.attachments for select to authenticated
  using (owner_id = (select auth.uid()));
create policy "attachments: owner insert" on public.attachments for insert to authenticated
  with check (
    owner_id = (select auth.uid())
    and (select public.is_admin())
    and exists (select 1 from public.messages m where m.id = message_id and m.owner_id = (select auth.uid()))
  );
create policy "attachments: owner update" on public.attachments for update to authenticated
  using (owner_id = (select auth.uid())) with check (owner_id = (select auth.uid()));
create policy "attachments: owner delete" on public.attachments for delete to authenticated
  using (owner_id = (select auth.uid()));

-- ---------------------------------------------------------------------------------------------------------------------
-- 4. Storage: bucket privado "chat-files" (50 MB por archivo, el máximo del plan gratuito; súbelo si tu plan lo permite)
--    Los archivos van en  <owner_id>/<conversation_id>/<message_id>/<archivo>  y solo los ve su dueño.
-- ---------------------------------------------------------------------------------------------------------------------

insert into storage.buckets (id, name, public, file_size_limit)
values ('chat-files', 'chat-files', false, 52428800)
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit;

drop policy if exists "chat-files: owner select" on storage.objects;
drop policy if exists "chat-files: owner insert" on storage.objects;
drop policy if exists "chat-files: owner update" on storage.objects;
drop policy if exists "chat-files: owner delete" on storage.objects;
create policy "chat-files: owner select" on storage.objects for select to authenticated
  using (bucket_id = 'chat-files' and (storage.foldername(name))[1] = (select auth.uid())::text);
-- Solo el administrador sube archivos: un pasante registrado no puede usar tu almacenamiento.
create policy "chat-files: owner insert" on storage.objects for insert to authenticated
  with check (bucket_id = 'chat-files' and (storage.foldername(name))[1] = (select auth.uid())::text
              and (select public.is_admin()));
create policy "chat-files: owner update" on storage.objects for update to authenticated
  using (bucket_id = 'chat-files' and (storage.foldername(name))[1] = (select auth.uid())::text
         and (select public.is_admin()))
  with check (bucket_id = 'chat-files' and (storage.foldername(name))[1] = (select auth.uid())::text
              and (select public.is_admin()));
create policy "chat-files: owner delete" on storage.objects for delete to authenticated
  using (bucket_id = 'chat-files' and (storage.foldername(name))[1] = (select auth.uid())::text);

-- ---------------------------------------------------------------------------------------------------------------------
-- 5. Realtime: los mensajes y adjuntos nuevos llegan al instante a todos tus dispositivos
-- ---------------------------------------------------------------------------------------------------------------------

alter table public.messages    replica identity full;   -- los cambios y borrados traen la fila completa
alter table public.attachments replica identity full;

do $$ begin
  alter publication supabase_realtime add table public.messages;
exception when duplicate_object then null; when undefined_object then null; end $$;
do $$ begin
  alter publication supabase_realtime add table public.attachments;
exception when duplicate_object then null; when undefined_object then null; end $$;

-- ---------------------------------------------------------------------------------------------------------------------
-- 6. Funciones RPC (los "endpoints" de Kyora): POST /rest/v1/rpc/<nombre>
--    Se ejecutan con tus permisos (security invoker): la seguridad por fila de arriba sigue mandando.
-- ---------------------------------------------------------------------------------------------------------------------

-- Un mensaje (con sus adjuntos) como JSON: {…fila del mensaje…, "attachments": [ … ]}
create or replace function public.message_json(p_message_id uuid)
returns jsonb
language sql stable security invoker set search_path = public
as $$
  select to_jsonb(m) || jsonb_build_object(
           'attachments',
           coalesce((select jsonb_agg(to_jsonb(a) order by a.created_at, a.id)
                       from public.attachments a where a.message_id = m.id), '[]'::jsonb))
    from public.messages m
   where m.id = p_message_id;
$$;

-- La conversación de tu cuenta por nombre ("General", la del Server, si no se dice; "Claude", la de los avisos de
-- Claude Code): la crea la primera vez y devuelve su id. (Antes no tenía parámetro: esa versión se quita.)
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

-- ¿Es la conversación de los avisos de Claude Code?
create or replace function public.is_claude_conversation(p_conversation_id uuid)
returns boolean
language sql stable security invoker set search_path = public
as $$
  select exists (select 1 from public.conversations c where c.id = p_conversation_id and c.name = 'Claude');
$$;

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

-- El historial de una conversación, del más antiguo al más nuevo, con sus adjuntos.
--   p_before: solo lo enviado antes de esa hora (para cargar más hacia atrás)
--   p_after:  solo lo que llegó al servidor después de esa hora (para ponerse al día tras una desconexión)
create or replace function public.list_messages(
  p_conversation_id uuid,
  p_before          timestamptz default null,
  p_after           timestamptz default null,
  p_limit           integer     default 50
)
returns jsonb
language sql stable security invoker set search_path = public
as $$
  select coalesce(jsonb_agg(public.message_json(t.id) order by t.sent_at, t.id), '[]'::jsonb)
    from (
      select m.id, m.sent_at
        from public.messages m
       where m.conversation_id = p_conversation_id
         and m.deleted_at is null
         and (p_before is null or m.sent_at < p_before)
         and (p_after  is null or m.created_at > p_after)
       order by m.sent_at desc, m.id desc
       limit least(greatest(coalesce(p_limit, 50), 1), 200)
    ) t;
$$;

-- Borra un mensaje (borrado suave: deja de salir en el historial y en los dispositivos).
create or replace function public.delete_message(p_id uuid)
returns jsonb
language plpgsql security invoker set search_path = public
as $$
begin
  if auth.uid() is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  update public.messages set deleted_at = now() where id = p_id and deleted_at is null;
  return public.message_json(p_id);
end;
$$;

-- «Recibido» de los mensajes: el dispositivo de destino (la PC) avisa de los que ya guardó. Solo cuentan los mensajes de la
-- cuenta que llama que se mandaron desde OTRO dispositivo (p_device es el de quien confirma), y repetirlo no cambia la hora.
-- Devuelve cuántos se marcaron ahora.
create or replace function public.confirm_messages_received(p_ids uuid[], p_device text default 'unknown')
returns integer
language plpgsql security invoker set search_path = public
as $$
declare
  v_rows integer := 0;
begin
  if auth.uid() is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  update public.messages
     set received_at = now()
   where id = any(coalesce(p_ids, '{}'::uuid[]))
     and owner_id = auth.uid()
     and received_at is null
     and sender_device <> coalesce(nullif(btrim(p_device), ''), 'unknown');
  get diagnostics v_rows = row_count;
  return v_rows;
end;
$$;

-- Solo usuarios con sesión pueden llamarlas (nada de anónimos).
revoke all on function public.confirm_messages_received(uuid[], text)                     from public, anon;
grant execute on function public.confirm_messages_received(uuid[], text)                  to authenticated;
revoke all on function public.message_json(uuid)                                          from public, anon;
revoke all on function public.ensure_default_conversation(text)                           from public, anon;
revoke all on function public.is_claude_conversation(uuid)                                from public, anon;
revoke all on function public.send_message(uuid, uuid, text, timestamptz, text, jsonb)    from public, anon;
revoke all on function public.list_messages(uuid, timestamptz, timestamptz, integer)      from public, anon;
revoke all on function public.delete_message(uuid)                                        from public, anon;
grant execute on function public.message_json(uuid)                                       to authenticated;
grant execute on function public.ensure_default_conversation(text)                        to authenticated;
grant execute on function public.is_claude_conversation(uuid)                             to authenticated;
grant execute on function public.send_message(uuid, uuid, text, timestamptz, text, jsonb) to authenticated;
grant execute on function public.list_messages(uuid, timestamptz, timestamptz, integer)   to authenticated;
grant execute on function public.delete_message(uuid)                                    to authenticated;

-- ---------------------------------------------------------------------------------------------------------------------
-- 7. Música: lo que la PC manda con «Descargar» sube a Storage y llega a la cuenta que elijas en la PC (tú, «Yo», o un
--    pasante); su app lo ve y lo guarda en su carpeta.
--    El MP3 vive en el mismo bucket (chat-files), en  <admin_id>/music/<id_del_vídeo>/<archivo>  (se sube una sola vez
--    aunque vaya a varias personas); aquí solo sus datos: una fila por canción y destinatario.
--    El id de la fila lo crea la PC a partir del vídeo y del destinatario: mandar la misma canción otra vez no la duplica.
--    owner_id = quien la manda (el administrador); recipient_id = quien la recibe.
-- ---------------------------------------------------------------------------------------------------------------------

create table if not exists public.music_tracks (
  id            uuid        primary key,
  owner_id      uuid        not null default auth.uid() references auth.users (id) on delete cascade,
  recipient_id  uuid        references auth.users (id) on delete cascade,
  title         text        not null,
  file_name     text        not null,
  storage_path  text        not null,
  mime_type     text        not null default 'audio/mpeg',
  size_bytes    bigint      not null default 0 check (size_bytes >= 0),
  playlist      text,                                                   -- la lista de YouTube de la que viene (opcional)
  cover_url     text,                                                   -- la carátula (opcional)
  created_at    timestamptz not null default now()
);
-- Si la tabla ya existía (versión anterior, una sola cuenta): se añaden las columnas nuevas y lo viejo queda para su dueño.
alter table public.music_tracks add column if not exists recipient_id uuid references auth.users (id) on delete cascade;
alter table public.music_tracks add column if not exists cover_url text;
-- Cuándo confirmó quien la recibe que ya la tiene guardada en su teléfono (botón «Recibido»). Solo se escribe con
-- confirm_track_received; mientras sea null, nada de esta canción se borra de Supabase.
alter table public.music_tracks add column if not exists received_at timestamptz;
update public.music_tracks set recipient_id = owner_id where recipient_id is null;
alter table public.music_tracks alter column recipient_id set not null;
create index if not exists music_tracks_owner_created_idx on public.music_tracks (owner_id, created_at desc);
create index if not exists music_tracks_recipient_created_idx on public.music_tracks (recipient_id, created_at desc);

alter table public.music_tracks enable row level security;
revoke all on public.music_tracks from anon;

drop policy if exists "music_tracks: owner select" on public.music_tracks;
drop policy if exists "music_tracks: owner insert" on public.music_tracks;
drop policy if exists "music_tracks: owner update" on public.music_tracks;
drop policy if exists "music_tracks: owner delete" on public.music_tracks;
-- Las ve quien las manda y quien las recibe; solo el administrador las crea, cambia o borra.
create policy "music_tracks: owner select" on public.music_tracks for select to authenticated
  using (owner_id = (select auth.uid()) or recipient_id = (select auth.uid()));
create policy "music_tracks: owner insert" on public.music_tracks for insert to authenticated
  with check (owner_id = (select auth.uid()) and (select public.is_admin()));
create policy "music_tracks: owner update" on public.music_tracks for update to authenticated
  using (owner_id = (select auth.uid()) and (select public.is_admin()))
  with check (owner_id = (select auth.uid()) and (select public.is_admin()));
create policy "music_tracks: owner delete" on public.music_tracks for delete to authenticated
  using (owner_id = (select auth.uid()) and (select public.is_admin()));

-- El destinatario puede bajar el MP3 que le mandaron (su archivo está en la carpeta del administrador).
drop policy if exists "chat-files: recipient select" on storage.objects;
create policy "chat-files: recipient select" on storage.objects for select to authenticated
  using (bucket_id = 'chat-files'
         and exists (select 1 from public.music_tracks t
                      where t.storage_path = storage.objects.name and t.recipient_id = (select auth.uid())));

alter table public.music_tracks replica identity full;
do $$ begin
  alter publication supabase_realtime add table public.music_tracks;
exception when duplicate_object then null; when undefined_object then null; end $$;

-- Registra (o actualiza) una canción ya subida a Storage para un destinatario (por defecto, quien llama). Solo el
-- administrador. Repetirla con el mismo p_id no la duplica.
drop function if exists public.add_music_track(uuid, text, text, text, text, bigint, text);   -- la versión de una sola cuenta
create or replace function public.add_music_track(
  p_id            uuid,
  p_title         text,
  p_file_name     text,
  p_storage_path  text,
  p_mime_type     text   default 'audio/mpeg',
  p_size_bytes    bigint default 0,
  p_playlist      text   default null,
  p_recipient_id  uuid   default null,
  p_cover_url     text   default null
)
returns jsonb
language plpgsql security invoker set search_path = public
as $$
declare
  v_recipient uuid := coalesce(p_recipient_id, auth.uid());
  v_row       public.music_tracks;
begin
  if auth.uid() is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if not public.is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  if not exists (select 1 from public.profiles where id = v_recipient) then
    raise exception 'unknown_recipient' using errcode = '22023';
  end if;
  -- El MP3 se sube una vez y lo comparten sus destinatarios: no se registra una canción cuyo archivo ya no está.
  if not exists (select 1 from storage.objects where bucket_id = 'chat-files' and name = p_storage_path) then
    raise exception 'file_missing' using errcode = '22023';
  end if;
  insert into public.music_tracks (id, recipient_id, title, file_name, storage_path, mime_type, size_bytes, playlist, cover_url)
  values (p_id, v_recipient, coalesce(nullif(btrim(p_title), ''), p_file_name), p_file_name, p_storage_path,
          coalesce(nullif(p_mime_type, ''), 'audio/mpeg'), coalesce(p_size_bytes, 0), nullif(btrim(p_playlist), ''),
          nullif(btrim(p_cover_url), ''))
  on conflict (id) do update
     set title = excluded.title, file_name = excluded.file_name, storage_path = excluded.storage_path,
         mime_type = excluded.mime_type, size_bytes = excluded.size_bytes, playlist = excluded.playlist,
         cover_url = excluded.cover_url
   where public.music_tracks.owner_id = auth.uid()
  returning * into v_row;
  if v_row.id is null then
    raise exception 'track_id_taken' using errcode = '42501';   -- ese id es de otra cuenta
  end if;
  return to_jsonb(v_row);
end;
$$;

-- Las canciones que TÚ recibes (administrador: las que te mandas con «Yo»; pasante: las que te manda el administrador),
-- de la más nueva a la más antigua.
create or replace function public.list_music_tracks(p_limit integer default 100)
returns jsonb
language sql stable security invoker set search_path = public
as $$
  select coalesce(jsonb_agg(to_jsonb(t) order by t.created_at desc, t.id), '[]'::jsonb)
    from (
      select * from public.music_tracks
       where recipient_id = auth.uid()
       order by created_at desc, id
       limit least(greatest(coalesce(p_limit, 100), 1), 500)
    ) t;
$$;

-- «Recibido»: quien recibe la canción confirma que ya la guardó en su teléfono. Solo puede hacerlo el destinatario, solo sobre
-- sus canciones, y repetirlo no cambia la hora de la primera vez. Devuelve la fila. (Los destinatarios no pueden actualizar
-- la tabla directamente: esta es su única vía, y solo toca received_at.)
create or replace function public.confirm_track_received(p_id uuid)
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  v_row public.music_tracks;
begin
  if auth.uid() is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  update public.music_tracks
     set received_at = coalesce(received_at, now())
   where id = p_id and recipient_id = auth.uid()
  returning * into v_row;
  if v_row.id is null then
    raise exception 'unknown_track' using errcode = '22023';   -- no existe o no es tuya
  end if;
  return to_jsonb(v_row);
end;
$$;

-- Quién es quien llama: {id, username, email, role, created_at, verified}, o null si no tiene perfil. La app decide con esto qué
-- vista enseñar. (Sin code_hash ni intentos: eso no sale del servidor.)
create or replace function public.my_profile()
returns jsonb
language sql stable security definer set search_path = public
as $$
  select jsonb_build_object('id', p.id, 'username', p.username, 'email', p.email, 'role', p.role,
                            'created_at', p.created_at, 'verified', p.verified)
    from public.profiles p where p.id = auth.uid();
$$;

-- ¿Está libre ese nombre de usuario? Es lo único que puede preguntar alguien sin cuenta (para el registro); solo responde sí o no.
create or replace function public.username_available(p_username text)
returns boolean
language sql stable security definer set search_path = public
as $$
  select not exists (select 1 from public.profiles where lower(username) = lower(btrim(coalesce(p_username, ''))));
$$;

-- A quién se le puede mandar música (solo el administrador): tú primero (me = true) y luego los pasantes por nombre.
create or replace function public.list_recipients()
returns jsonb
language plpgsql stable security definer set search_path = public
as $$
begin
  if auth.uid() is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if not public.is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', p.id, 'username', p.username, 'role', p.role, 'me', p.id = auth.uid())
                     order by (p.id = auth.uid()) desc, lower(p.username))
      from public.profiles p), '[]'::jsonb);
end;
$$;

revoke all on function public.add_music_track(uuid, text, text, text, text, bigint, text, uuid, text) from public, anon;
revoke all on function public.list_music_tracks(integer)                                  from public, anon;
revoke all on function public.confirm_track_received(uuid)                                from public, anon;
revoke all on function public.my_profile()                                                from public, anon;
revoke all on function public.list_recipients()                                          from public, anon;
revoke all on function public.username_available(text)                                    from public;
grant execute on function public.add_music_track(uuid, text, text, text, text, bigint, text, uuid, text) to authenticated;
grant execute on function public.list_music_tracks(integer)                                  to authenticated;
grant execute on function public.confirm_track_received(uuid)                                to authenticated;
grant execute on function public.my_profile()                                                to authenticated;
grant execute on function public.list_recipients()                                          to authenticated;
grant execute on function public.username_available(text)                                    to anon, authenticated;

-- ---------------------------------------------------------------------------------------------------------------------
-- 7b. Cuentas que crea el administrador: código de 6 dígitos y presencia (quién está en línea)
--     Las cuentas ya NO se crean solas: el registro público se apaga (Authentication > «Allow new users to sign up» = OFF)
--     y solo la función admin-users (con la clave de servicio) las crea, con un correo inventado <nombre>@kyra.local.
--     Esa función guarda solo el HASH del código; la persona lo canjea una vez con claim_account y desde entonces entra solo
--     con su contraseña. Hasta canjearlo (verified = false) la cuenta no
--     cuenta como administradora (is_admin).
-- ---------------------------------------------------------------------------------------------------------------------

-- El hash del código y los intentos no salen del servidor: cada quien solo lee las columnas «públicas» de su perfil.
revoke select on public.profiles from authenticated;
grant select (id, username, email, role, created_at, verified, last_seen) on public.profiles to authenticated;

-- Canjea el código de 6 dígitos que el administrador le dio a quien llama. Caduca a las 72 h y se bloquea tras 5 fallos
-- (el administrador genera otro). Devuelve true si quedó verificada.
-- PENDIENTE CONOCIDO: al lanzar code_invalid se deshace también el aumento de code_attempts, así que hoy el bloqueo
-- nunca actúa (ver MODELO.md, «Problemas conocidos»).
create or replace function public.claim_account(p_code text)
returns boolean
language plpgsql security definer set search_path = public
as $$
declare
  v_p public.profiles;
  v_code text := btrim(coalesce(p_code, ''));
begin
  if auth.uid() is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  select * into v_p from public.profiles where id = auth.uid() for update;
  if v_p.id is null then
    raise exception 'no_profile' using errcode = 'P0002';
  end if;
  if v_p.verified then
    return true;                                  -- ya estaba (el administrador, o un código ya canjeado)
  end if;
  if v_p.code_hash is null or v_p.code_expires_at is null or v_p.code_expires_at < now() then
    raise exception 'code_expired' using errcode = 'P0001';
  end if;
  if v_p.code_attempts >= 5 then
    raise exception 'code_locked' using errcode = 'P0001';
  end if;
  if v_code !~ '^[0-9]{6}$'
     or encode(sha256(convert_to(v_code || v_p.id::text, 'utf8')), 'hex') <> v_p.code_hash then
    update public.profiles set code_attempts = code_attempts + 1 where id = v_p.id;
    raise exception 'code_invalid' using errcode = 'P0001';
  end if;
  update public.profiles
     set verified = true, code_hash = null, code_expires_at = null, code_attempts = 0
   where id = v_p.id;
  return true;
end;
$$;

-- «Sigo aquí»: la app lo llama cada ~30 s mientras está abierta. Solo toca la fila de quien llama.
create or replace function public.touch_presence()
returns void
language sql security definer set search_path = public
as $$
  update public.profiles set last_seen = now() where id = auth.uid();
$$;

-- Quién está en línea (solo el administrador). En línea = visto en los últimos 90 s.
create or replace function public.list_presence()
returns jsonb
language plpgsql stable security definer set search_path = public
as $$
begin
  if auth.uid() is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if not public.is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', p.id, 'username', p.username, 'role', p.role, 'verified', p.verified,
             'last_seen', p.last_seen,
             'online', (p.last_seen is not null and p.last_seen > now() - interval '90 seconds'),
             'code_pending', coalesce(p.code_hash is not null and p.code_expires_at > now() and p.code_attempts < 5, false),
             'me', p.id = auth.uid())
           order by (p.last_seen is not null and p.last_seen > now() - interval '90 seconds') desc, lower(p.username))
      from public.profiles p), '[]'::jsonb);
end;
$$;

revoke all on function public.claim_account(text)  from public, anon;
revoke all on function public.touch_presence()     from public, anon;
revoke all on function public.list_presence()      from public, anon;
grant execute on function public.claim_account(text) to authenticated;
grant execute on function public.touch_presence()    to authenticated;
grant execute on function public.list_presence()     to authenticated;

-- ---------------------------------------------------------------------------------------------------------------------
-- 8. Comandos del chat: atajos que se escriben en el chat con «/» para activar una función. Por ahora, abrir una página web:
--     en Configuración pones el nombre de la web, el comando (sin la «/») y la URL; al escribir «/comando» en el chat se abre
--     esa URL en lugar de mandar un mensaje. Pensada para crecer: más adelante se le puede añadir una columna «action».
--    - command: en minúsculas, de 1 a 24 letras, números, «-» o «_» (se guarda sin la «/»). No se repite por dueño.
--    - url: solo http:// o https://.
--    Cada quien ve y toca solo lo suyo (owner_id); crear comandos exige ser administrador, como el chat.
--    Hoy ninguna app los usa (los administraba la web, que se retiró); la tabla se conserva.
-- ---------------------------------------------------------------------------------------------------------------------

create table if not exists public.chat_commands (
  id          uuid        primary key default gen_random_uuid(),
  owner_id    uuid        not null default auth.uid() references auth.users (id) on delete cascade,
  name        text        not null check (char_length(btrim(name)) between 1 and 60),       -- el nombre de la web («YouTube»)
  command     text        not null check (command ~ '^[a-z0-9_-]{1,24}$'),                  -- lo que se escribe tras la «/»
  url         text        not null check (char_length(url) <= 2048 and url ~* '^https?://[^[:space:]]+$'),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create unique index if not exists chat_commands_owner_command_key on public.chat_commands (owner_id, command);

alter table public.chat_commands enable row level security;
revoke all on public.chat_commands from anon;

drop policy if exists "chat_commands: owner select" on public.chat_commands;
drop policy if exists "chat_commands: owner insert" on public.chat_commands;
drop policy if exists "chat_commands: owner update" on public.chat_commands;
drop policy if exists "chat_commands: owner delete" on public.chat_commands;
create policy "chat_commands: owner select" on public.chat_commands for select to authenticated
  using (owner_id = (select auth.uid()));
create policy "chat_commands: owner insert" on public.chat_commands for insert to authenticated
  with check (owner_id = (select auth.uid()) and (select public.is_admin()));
create policy "chat_commands: owner update" on public.chat_commands for update to authenticated
  using (owner_id = (select auth.uid()) and (select public.is_admin()))
  with check (owner_id = (select auth.uid()) and (select public.is_admin()));
create policy "chat_commands: owner delete" on public.chat_commands for delete to authenticated
  using (owner_id = (select auth.uid()));

-- ---------------------------------------------------------------------------------------------------------------------
-- 9. Contraseñas: una bóveda cifrada EN EL DISPOSITIVO. Supabase solo guarda texto cifrado: nunca ve la contraseña
--     maestra ni ninguna contraseña. La clave sale de la contraseña maestra con PBKDF2-SHA-256 y la sal de vault_meta;
--     cada entrada se cifra con AES-GCM (IV aleatorio) y todo su contenido (servicio, correo, usuario, contraseña, URL,
--     notas) va dentro de `payload`. SIN la contraseña maestra no hay forma de recuperar nada.
--     - vault_meta: una fila por usuario con la sal, las vueltas del KDF y una «prueba» cifrada para validar la maestra.
--     - vault_entries: una fila por entrada (id del dispositivo, borrado suave, sync_guard).
-- ---------------------------------------------------------------------------------------------------------------------

-- Gana el cambio más reciente: una escritura con updated_at igual o más viejo que el guardado se ignora en silencio.
-- Toda escritura que se acepta lleva la hora del servidor en synced_at.
create or replace function public.sync_guard()
returns trigger
language plpgsql set search_path = public
as $$
begin
  if tg_op = 'UPDATE' and new.updated_at <= old.updated_at then
    return null;
  end if;
  new.synced_at := clock_timestamp();
  return new;
end;
$$;

create table if not exists public.vault_meta (
  owner_id    uuid        primary key default auth.uid() references auth.users (id) on delete cascade,
  salt        text        not null,                       -- base64
  kdf_iter    integer     not null check (kdf_iter >= 100000),
  verifier    text        not null,                       -- texto conocido, cifrado con la clave: valida la contraseña maestra
  version     smallint    not null default 1,
  created_at  timestamptz not null default now()
);

alter table public.vault_meta enable row level security;
revoke all on public.vault_meta from anon;
revoke update, delete on public.vault_meta from authenticated;   -- la sal y la prueba no cambian nunca desde la app
grant select, insert on public.vault_meta to authenticated;
drop policy if exists "vault_meta: owner select" on public.vault_meta;
drop policy if exists "vault_meta: owner insert" on public.vault_meta;
create policy "vault_meta: owner select" on public.vault_meta for select to authenticated using (owner_id = (select auth.uid()));
create policy "vault_meta: owner insert" on public.vault_meta for insert to authenticated with check (owner_id = (select auth.uid()));

create table if not exists public.vault_entries (
  id          uuid        primary key,
  owner_id    uuid        not null default auth.uid() references auth.users (id) on delete cascade,
  payload     text        not null check (length(payload) > 0),   -- «v1.» + base64(iv + texto cifrado)
  version     smallint    not null default 1,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  deleted_at  timestamptz,
  synced_at   timestamptz not null default clock_timestamp()
);
create index if not exists vault_entries_owner_synced_idx on public.vault_entries (owner_id, synced_at);

drop trigger if exists vault_entries_sync_guard on public.vault_entries;
create trigger vault_entries_sync_guard before insert or update on public.vault_entries for each row execute function public.sync_guard();

alter table public.vault_entries enable row level security;
revoke all on public.vault_entries from anon;
revoke delete on public.vault_entries from authenticated;
grant select, insert, update on public.vault_entries to authenticated;
drop policy if exists "vault_entries: owner select" on public.vault_entries;
drop policy if exists "vault_entries: owner insert" on public.vault_entries;
drop policy if exists "vault_entries: owner update" on public.vault_entries;
create policy "vault_entries: owner select" on public.vault_entries for select to authenticated using (owner_id = (select auth.uid()));
create policy "vault_entries: owner insert" on public.vault_entries for insert to authenticated with check (owner_id = (select auth.uid()));
create policy "vault_entries: owner update" on public.vault_entries for update to authenticated
  using (owner_id = (select auth.uid())) with check (owner_id = (select auth.uid()));

-- ---------------------------------------------------------------------------------------------------------------------
-- 10. Estadísticas del servidor (la Nube del móvil): cuánto espacio ocupan la base de datos y el almacenamiento de
--     archivos, para avisar al llegar al 80 % del plan gratuito (500 MB de base de datos y 1 GB de archivos). Una sola función
--     de solo lectura: devuelve tamaños y conteos, nunca contenido. SECURITY DEFINER porque storage.objects y los tamaños del
--     sistema no se pueden leer con el rol de la app; solo la pueden llamar usuarios con sesión.
-- ---------------------------------------------------------------------------------------------------------------------

create or replace function public.server_stats()
returns jsonb
language plpgsql
security definer
set search_path = public, storage, pg_catalog
as $$
begin
  if auth.uid() is null then
    raise exception 'Se necesita una sesión abierta.' using errcode = '28000';
  end if;
  return jsonb_build_object(
    'db_bytes',        pg_database_size(current_database()),
    'storage_bytes',   coalesce((select sum((o.metadata ->> 'size')::bigint) from storage.objects o), 0),
    'storage_objects', (select count(*) from storage.objects),
    'buckets', coalesce((
      select jsonb_agg(b order by b.bytes desc)
      from (
        select o.bucket_id as bucket, count(*) as objects, coalesce(sum((o.metadata ->> 'size')::bigint), 0) as bytes
        from storage.objects o
        group by o.bucket_id
      ) b
    ), '[]'::jsonb),
    'tables', coalesce((
      select jsonb_agg(t order by t.bytes desc)
      from (
        select c.relname as name, pg_total_relation_size(c.oid) as bytes, greatest(c.reltuples, 0)::bigint as rows
        from pg_class c
        join pg_namespace n on n.oid = c.relnamespace
        where n.nspname = 'public' and c.relkind = 'r'
        order by pg_total_relation_size(c.oid) desc
        limit 12
      ) t
    ), '[]'::jsonb),
    'at', now()
  );
end;
$$;

revoke all on function public.server_stats() from public, anon;
grant execute on function public.server_stats() to authenticated;

-- Nada se borra solo: si este proyecto tenía la limpieza automática programada, se quita.
do $$ begin
  perform cron.unschedule('kyora-cleanup-expired');
exception when others then null;
end $$;

-- Fin. Ahora crea tu usuario en Authentication > Users (ver Server/supabase/README.md).
