-- =====================================================================================================================
-- HERA, la app de la familia. Tres partes:
--   1. El chat familiar: cada persona tiene UN hilo con el administrador; no ve los de los demás.
--   2. Las contraseñas de las cuentas, guardadas para que el administrador las pueda ver en su panel.
--   3. La ubicación en tiempo real de quien ACEPTA compartirla en HERA.
--
-- Dónde ejecutarlo: Supabase → SQL Editor → pegar todo → Run. Se puede repetir sin perder nada.
-- Necesita schema.sql ya ejecutado (usa profiles e is_admin()). No toca el chat de Kyora.
-- =====================================================================================================================

create table if not exists public.hera_messages (
  id          uuid        primary key,
  -- de quién es el hilo (el familiar), escriba quien escriba
  member_id   uuid        not null references auth.users (id) on delete cascade,
  sender_id   uuid        not null default auth.uid() references auth.users (id) on delete cascade,
  body        text        not null default '' check (char_length(body) <= 4000),
  file_path   text,
  file_name   text,
  mime_type   text,
  size_bytes  bigint,
  created_at  timestamptz not null default now(),
  read_at     timestamptz,
  constraint hera_messages_not_empty check (body <> '' or file_path is not null),
  -- el archivo vive en la carpeta del hilo: nadie puede colgar en su mensaje el archivo de otro
  constraint hera_messages_own_file check (file_path is null or file_path like member_id::text || '/%')
);

create index if not exists hera_messages_thread on public.hera_messages (member_id, created_at);

alter table public.hera_messages enable row level security;
revoke all on public.hera_messages from anon, authenticated;
grant select, insert, delete on public.hera_messages to authenticated;

drop policy if exists "hera: read own thread" on public.hera_messages;
create policy "hera: read own thread" on public.hera_messages for select to authenticated
  using (member_id = (select auth.uid()) or (select public.is_admin()));

drop policy if exists "hera: write in own thread" on public.hera_messages;
create policy "hera: write in own thread" on public.hera_messages for insert to authenticated
  with check (sender_id = (select auth.uid()) and read_at is null
              and (member_id = (select auth.uid()) or (select public.is_admin())));

drop policy if exists "hera: delete what you sent" on public.hera_messages;
create policy "hera: delete what you sent" on public.hera_messages for delete to authenticated
  using (sender_id = (select auth.uid()));

-- Marcar leído lo que escribió la otra persona. Es una función porque nadie tiene permiso de modificar mensajes.
create or replace function public.hera_mark_read(p_member uuid)
returns void
language sql security definer set search_path = public
as $$
  update public.hera_messages
     set read_at = now()
   where member_id = p_member
     and sender_id <> auth.uid()
     and read_at is null
     and (p_member = auth.uid() or public.is_admin());
$$;
revoke all on function public.hera_mark_read(uuid) from public, anon;
grant execute on function public.hera_mark_read(uuid) to authenticated;

-- La lista de conversaciones del administrador: cada familiar (cuenta de visitante), su último mensaje y lo que falta por leer.
-- Con security invoker: a quien no es administrador la seguridad por fila solo le deja ver lo suyo.
create or replace function public.hera_threads()
returns table (member_id uuid, username text, unread bigint, last jsonb)
language sql stable security invoker set search_path = public
as $$
  select p.id,
         p.username::text,
         (select count(*) from public.hera_messages m where m.member_id = p.id and m.sender_id = p.id and m.read_at is null),
         (select to_jsonb(m) from public.hera_messages m where m.member_id = p.id order by m.created_at desc limit 1)
    from public.profiles p
   where p.role = 'intern'
   order by (select max(m.created_at) from public.hera_messages m where m.member_id = p.id) desc nulls last, p.username;
$$;
revoke all on function public.hera_threads() from public, anon;
grant execute on function public.hera_threads() to authenticated;

alter table public.hera_messages replica identity full;
do $$ begin
  alter publication supabase_realtime add table public.hera_messages;
exception when duplicate_object then null; when undefined_object then null; end $$;

-- Los archivos: un cajón privado, con una carpeta por hilo. 25 MB por archivo.
insert into storage.buckets (id, name, public, file_size_limit)
values ('hera-files', 'hera-files', false, 26214400)
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit;

drop policy if exists "hera-files: thread select" on storage.objects;
create policy "hera-files: thread select" on storage.objects for select to authenticated
  using (bucket_id = 'hera-files' and ((storage.foldername(name))[1] = (select auth.uid())::text or (select public.is_admin())));

drop policy if exists "hera-files: thread insert" on storage.objects;
create policy "hera-files: thread insert" on storage.objects for insert to authenticated
  with check (bucket_id = 'hera-files' and ((storage.foldername(name))[1] = (select auth.uid())::text or (select public.is_admin())));

-- volver a subir el mismo archivo tras un corte de red
drop policy if exists "hera-files: thread update" on storage.objects;
create policy "hera-files: thread update" on storage.objects for update to authenticated
  using (bucket_id = 'hera-files' and ((storage.foldername(name))[1] = (select auth.uid())::text or (select public.is_admin())))
  with check (bucket_id = 'hera-files' and ((storage.foldername(name))[1] = (select auth.uid())::text or (select public.is_admin())));

drop policy if exists "hera-files: thread delete" on storage.objects;
create policy "hera-files: thread delete" on storage.objects for delete to authenticated
  using (bucket_id = 'hera-files' and ((storage.foldername(name))[1] = (select auth.uid())::text or (select public.is_admin())));

-- =====================================================================================================================
-- 2. Contraseñas a la vista del administrador
--
-- Supabase solo guarda el HASH de cada contraseña: no se puede volver a leer. Por eso aquí se guarda una COPIA LEGIBLE de las que
-- pone el administrador desde Kyora. Nadie tiene permiso sobre la tabla: solo se llega por las dos funciones de abajo, que
-- exigen ser administrador verificado. Ojo: quien entre en tu cuenta de administrador (o en el proyecto de Supabase) las ve todas.
-- =====================================================================================================================

create extension if not exists pgcrypto with schema extensions;

create table if not exists public.account_passwords (
  user_id    uuid        primary key references auth.users (id) on delete cascade,
  password   text        not null,
  updated_at timestamptz not null default now()
);
alter table public.account_passwords enable row level security;
revoke all on public.account_passwords from anon, authenticated;

-- Pone (o cambia) la contraseña de una cuenta y la guarda. La propia del administrador no se toca desde aquí.
create or replace function public.admin_set_password(p_user uuid, p_password text)
returns void
language plpgsql security definer set search_path = public, extensions
as $$
begin
  if not public.is_admin() then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  if p_user = auth.uid() then
    raise exception 'cannot_change_self';
  end if;
  if char_length(coalesce(p_password, '')) not between 6 and 72 then
    raise exception 'invalid_password';
  end if;
  update auth.users set encrypted_password = crypt(p_password, gen_salt('bf')), updated_at = now() where id = p_user;
  if not found then
    raise exception 'user_not_found';
  end if;
  insert into public.account_passwords (user_id, password) values (p_user, p_password)
  on conflict (user_id) do update set password = excluded.password, updated_at = now();
end;
$$;
revoke all on function public.admin_set_password(uuid, text) from public, anon;
grant execute on function public.admin_set_password(uuid, text) to authenticated;

-- El correo de cada cuenta y la contraseña guardada (null si se creó antes de esto). A quien no es administrador no le da nada.
create or replace function public.admin_credentials()
returns table (user_id uuid, email text, password text)
language sql stable security definer set search_path = public
as $$
  select u.id, u.email::text, a.password
    from auth.users u
    left join public.account_passwords a on a.user_id = u.id
   where public.is_admin();
$$;
revoke all on function public.admin_credentials() from public, anon;
grant execute on function public.admin_credentials() to authenticated;

-- =====================================================================================================================
-- 3. Ubicación en tiempo real (solo de quien la acepta en HERA)
--
-- `locations` tiene UNA fila por persona: la última posición, sin historial. Al dejar de compartir se borra la posición.
-- El servicio de Android de HERA funciona sin la sesión (con la app cerrada o tras reiniciar), así que escribe con una clave
-- propia del teléfono que solo sirve para eso; aquí se guarda su huella (sha256).
-- =====================================================================================================================

create table if not exists public.locations (
  user_id     uuid             primary key references auth.users (id) on delete cascade,
  sharing     boolean          not null default false,
  lat         double precision,
  lng         double precision,
  accuracy    real,
  battery     smallint,
  recorded_at timestamptz,
  updated_at  timestamptz      not null default now()
);
alter table public.locations enable row level security;
revoke all on public.locations from anon, authenticated;
grant select on public.locations to authenticated;
drop policy if exists "locations: own or admin select" on public.locations;
create policy "locations: own or admin select" on public.locations for select to authenticated
  using (user_id = (select auth.uid()) or (select public.is_admin()));

create table if not exists public.location_tokens (
  user_id    uuid primary key references auth.users (id) on delete cascade,
  token_hash text not null unique
);
alter table public.location_tokens enable row level security;
revoke all on public.location_tokens from anon, authenticated;

-- La persona acepta compartir: se le da la clave para su teléfono.
create or replace function public.location_start()
returns text
language plpgsql security definer set search_path = public
as $$
declare
  v_token text := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
begin
  if auth.uid() is null then
    raise exception 'unauthorized' using errcode = '42501';
  end if;
  insert into public.location_tokens (user_id, token_hash)
  values (auth.uid(), encode(sha256(convert_to(v_token, 'UTF8')), 'hex'))
  on conflict (user_id) do update set token_hash = excluded.token_hash;
  insert into public.locations (user_id, sharing) values (auth.uid(), true)
  on conflict (user_id) do update set sharing = true, updated_at = now();
  return v_token;
end;
$$;
revoke all on function public.location_start() from public, anon;
grant execute on function public.location_start() to authenticated;

create or replace function public.location_forget(p_user uuid)
returns void
language sql security definer set search_path = public
as $$
  delete from public.location_tokens where user_id = p_user;
  update public.locations
     set sharing = false, lat = null, lng = null, accuracy = null, battery = null, recorded_at = null, updated_at = now()
   where user_id = p_user;
$$;
revoke all on function public.location_forget(uuid) from public, anon, authenticated;

-- Deja de compartir, desde la app (con sesión)...
create or replace function public.location_stop()
returns void
language sql security definer set search_path = public
as $$
  select public.location_forget(auth.uid());
$$;
revoke all on function public.location_stop() from public, anon;
grant execute on function public.location_stop() to authenticated;

-- ...o desde el servicio del teléfono (quitaron el permiso en los ajustes de Android).
create or replace function public.location_off(p_token text)
returns void
language sql security definer set search_path = public
as $$
  select public.location_forget(t.user_id)
    from public.location_tokens t
   where t.token_hash = encode(sha256(convert_to(p_token, 'UTF8')), 'hex');
$$;
revoke all on function public.location_off(text) from public;
grant execute on function public.location_off(text) to anon, authenticated;

-- Una posición nueva. Devuelve false si la clave ya no vale (dejó de compartir o se quitó la cuenta): el teléfono para.
create or replace function public.location_report(
  p_token    text,
  p_lat      double precision,
  p_lng      double precision,
  p_accuracy real default null,
  p_battery  integer default null,
  p_age      integer default 0   -- segundos desde que el teléfono midió la posición
)
returns boolean
language plpgsql security definer set search_path = public
as $$
declare
  v_user uuid;
begin
  select user_id into v_user from public.location_tokens
   where token_hash = encode(sha256(convert_to(coalesce(p_token, ''), 'UTF8')), 'hex');
  if v_user is null then
    return false;
  end if;
  if p_lat is null or p_lng is null or not (p_lat between -90 and 90) or not (p_lng between -180 and 180) then
    return true;
  end if;
  update public.locations
     set sharing = true, lat = p_lat, lng = p_lng, accuracy = p_accuracy,
         battery = case when p_battery between 0 and 100 then p_battery end,
         recorded_at = now() - make_interval(secs => least(greatest(coalesce(p_age, 0), 0), 86400)),
         updated_at = now()
   where user_id = v_user;
  return true;
end;
$$;
revoke all on function public.location_report(text, double precision, double precision, real, integer, integer) from public;
grant execute on function public.location_report(text, double precision, double precision, real, integer, integer) to anon, authenticated;

alter table public.locations replica identity full;
do $$ begin
  alter publication supabase_realtime add table public.locations;
exception when duplicate_object then null; when undefined_object then null; end $$;
