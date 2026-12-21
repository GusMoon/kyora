-- =====================================================================================================================
-- Kyora · El puente PC ↔ móvil con Claude Code.
--
-- Para un proyecto que ya existe: pega este archivo entero en Supabase > SQL Editor y pulsa Run (después de schema.sql). Se
-- puede ejecutar varias veces sin error. No borra ni cambia ningún dato.
--
-- Qué hace:
--   1. device_presence + touch_device(): cada dispositivo (la PC con Kyora de escritorio) dice «sigo aquí» cada ~30 s.
--      A diferencia de profiles.last_seen (uno por cuenta, y la PC y el móvil usan la misma), esto es POR dispositivo.
--      device_status() lo cuenta con la hora del servidor (en línea = visto en los últimos 90 s).
--   2. claude_sessions + claude_session_set(): lo que hace cada sesión de Claude Code (trabajando, esperando tu prompt,
--      pidiendo permiso…). Lo escriben los hooks de Claude Code de la PC.
--   3. claude_requests (+ funciones): lo que va y viene entre el móvil y Claude Code:
--        · prompts que escribes en el móvil (los consume la sesión que está esperando),
--        · permisos que Claude pide (los contestas desde el móvil: aceptar, denegar o dejarlo en la PC),
--        · preguntas con opciones.
--   4. bridge_settings: el interruptor «Control desde el móvil». Apagado, los hooks no esperan nada y Claude Code va como siempre.
--   5. CLAUDE en el móvil: los proyectos abiertos (bridge_settings.claude_projects, un chat por proyecto), el catálogo que
--      publica la PC (claude_catalog: cada proyecto con sus chats), chats nuevos o reabiertos desde el móvil (prompts con
--      new_chat, cwd y model) y órdenes para la PC (claude_commands: ver carpetas, abrir o crear un proyecto, volver a leer).
-- Todo es solo para tu cuenta de administrador (RLS) y va por Realtime.
-- =====================================================================================================================

-- 1. Presencia por dispositivo -----------------------------------------------------------------------------------------

create table if not exists public.device_presence (
  owner_id  uuid        not null default auth.uid() references auth.users (id) on delete cascade,
  device    text        not null check (length(btrim(device)) > 0),
  last_seen timestamptz not null default now(),
  info      jsonb       not null default '{}'::jsonb,
  primary key (owner_id, device)
);

alter table public.device_presence enable row level security;
revoke all on public.device_presence from anon;
revoke insert, update, delete on public.device_presence from authenticated;   -- solo por touch_device()
grant select on public.device_presence to authenticated;

drop policy if exists "device_presence: owner select" on public.device_presence;
create policy "device_presence: owner select" on public.device_presence for select to authenticated
  using (owner_id = (select auth.uid()) and public.is_admin());

-- «Sigo aquí»: `p_info` es libre (por ejemplo {"state":"on"} o {"state":"bye"} al cerrar).
create or replace function public.touch_device(p_device text, p_info jsonb default '{}'::jsonb)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  if not public.is_admin() then raise exception 'not_admin' using errcode = '42501'; end if;
  insert into public.device_presence (owner_id, device, last_seen, info)
  values (auth.uid(), btrim(p_device), now(), coalesce(p_info, '{}'::jsonb))
  on conflict (owner_id, device) do update set last_seen = now(), info = excluded.info;
end;
$$;

-- Cómo está cada dispositivo ahora, con la edad contada por el servidor (así no importa la hora del móvil).
create or replace function public.device_status()
returns jsonb
language plpgsql stable security definer set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  if not public.is_admin() then raise exception 'not_admin' using errcode = '42501'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'device', d.device,
             'last_seen', d.last_seen,
             'age_seconds', greatest(0, extract(epoch from (now() - d.last_seen))::int),
             'online', (d.last_seen > now() - interval '90 seconds' and coalesce(d.info ->> 'state', '') <> 'bye'),
             'info', d.info))
    from public.device_presence d
    where d.owner_id = auth.uid()
  ), '[]'::jsonb);
end;
$$;

-- 2. Sesiones de Claude Code -------------------------------------------------------------------------------------------

create table if not exists public.claude_sessions (
  owner_id      uuid        not null default auth.uid() references auth.users (id) on delete cascade,
  session_id    text        not null,
  project       text        not null default '',
  cwd           text        not null default '',
  state         text        not null default 'idle' check (state in ('working', 'waiting', 'asking', 'idle', 'ended')),
  detail        text        not null default '',
  waiting_since timestamptz,
  updated_at    timestamptz not null default now(),
  primary key (owner_id, session_id)
);

-- el modelo con el que la PC abrió o reanudó la sesión ('' = el de siempre de Claude Code)
alter table public.claude_sessions add column if not exists model text not null default '';

create index if not exists claude_sessions_owner_updated_idx on public.claude_sessions (owner_id, updated_at desc);

alter table public.claude_sessions enable row level security;
revoke all on public.claude_sessions from anon;
revoke insert, update, delete on public.claude_sessions from authenticated;   -- solo por claude_session_set()
grant select on public.claude_sessions to authenticated;

drop policy if exists "claude_sessions: owner select" on public.claude_sessions;
create policy "claude_sessions: owner select" on public.claude_sessions for select to authenticated
  using (owner_id = (select auth.uid()) and public.is_admin());

drop function if exists public.claude_session_set(text, text, text, text, text);

create or replace function public.claude_session_set(
  p_session text, p_project text, p_cwd text, p_state text, p_detail text default '', p_model text default ''
)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  if not public.is_admin() then raise exception 'not_admin' using errcode = '42501'; end if;
  if p_state not in ('working', 'waiting', 'asking', 'idle', 'ended') then raise exception 'bad_state'; end if;
  insert into public.claude_sessions (owner_id, session_id, project, cwd, state, detail, waiting_since, updated_at, model)
  values (auth.uid(), p_session, coalesce(p_project, ''), coalesce(p_cwd, ''), p_state, coalesce(left(p_detail, 400), ''),
          case when p_state = 'waiting' then now() end, now(), coalesce(p_model, ''))
  on conflict (owner_id, session_id) do update
    set project = case when excluded.project <> '' then excluded.project else public.claude_sessions.project end,
        cwd = case when excluded.cwd <> '' then excluded.cwd else public.claude_sessions.cwd end,
        model = case when excluded.model <> '' then excluded.model else public.claude_sessions.model end,
        state = excluded.state,
        detail = excluded.detail,
        waiting_since = case when excluded.state = 'waiting' then coalesce(public.claude_sessions.waiting_since, now()) end,
        updated_at = now();
  -- lo que lleva más de un día sin moverse ya no es una sesión viva: se limpia sin ruido
  delete from public.claude_sessions where owner_id = auth.uid() and updated_at < now() - interval '1 day';
end;
$$;

-- 3. Peticiones entre el móvil y Claude Code ---------------------------------------------------------------------------

create table if not exists public.claude_requests (
  id          uuid        primary key default gen_random_uuid(),
  owner_id    uuid        not null default auth.uid() references auth.users (id) on delete cascade,
  kind        text        not null check (kind in ('prompt', 'permission', 'question')),
  session_id  text,
  project     text        not null default '',
  tool_name   text        not null default '',
  summary     text        not null default '',
  options     jsonb       not null default '[]'::jsonb,
  status      text        not null default 'pending' check (status in ('pending', 'answered', 'consumed', 'expired')),
  answer      jsonb,
  created_at  timestamptz not null default now(),
  answered_at timestamptz,
  expires_at  timestamptz not null default now() + interval '6 hours'
);

-- un prompt del móvil puede llevar la carpeta del proyecto, el modelo y si abre (o reabre) un chat desde la PC
alter table public.claude_requests add column if not exists cwd text not null default '';
alter table public.claude_requests add column if not exists model text not null default '';
alter table public.claude_requests add column if not exists new_chat boolean not null default false;

create index if not exists claude_requests_owner_created_idx on public.claude_requests (owner_id, created_at desc);
create index if not exists claude_requests_pending_idx on public.claude_requests (owner_id, kind, status);

alter table public.claude_requests enable row level security;
revoke all on public.claude_requests from anon;
revoke insert, update, delete on public.claude_requests from authenticated;   -- solo por las funciones de abajo
grant select on public.claude_requests to authenticated;

drop policy if exists "claude_requests: owner select" on public.claude_requests;
create policy "claude_requests: owner select" on public.claude_requests for select to authenticated
  using (owner_id = (select auth.uid()) and public.is_admin());

-- Crea una petición (el móvil: un prompt; el hook: un permiso o una pregunta). `p_ttl_seconds` = cuánto vale.
drop function if exists public.claude_request_create(text, text, text, text, text, jsonb, int);

-- `p_new`: un chat que la PC abre (sin `p_session`) o reabre (con él) con `claude -p` en `p_cwd`, con el modelo `p_model`.
create or replace function public.claude_request_create(
  p_kind text, p_session text, p_project text, p_tool text, p_summary text,
  p_options jsonb default '[]'::jsonb, p_ttl_seconds int default 21600,
  p_cwd text default '', p_model text default '', p_new boolean default false
)
returns uuid
language plpgsql security definer set search_path = public
as $$
declare v_id uuid;
begin
  if auth.uid() is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  if not public.is_admin() then raise exception 'not_admin' using errcode = '42501'; end if;
  if p_kind not in ('prompt', 'permission', 'question') then raise exception 'bad_kind'; end if;
  if p_kind = 'prompt' and length(btrim(coalesce(p_summary, ''))) = 0 then raise exception 'empty_prompt'; end if;
  if coalesce(p_new, false) and (p_kind <> 'prompt' or btrim(coalesce(p_cwd, '')) = '') then raise exception 'new_chat_needs_cwd'; end if;
  insert into public.claude_requests (owner_id, kind, session_id, project, tool_name, summary, options, expires_at, cwd, model, new_chat)
  values (auth.uid(), p_kind, nullif(p_session, ''), coalesce(p_project, ''), coalesce(p_tool, ''),
          left(coalesce(p_summary, ''), 8000), coalesce(p_options, '[]'::jsonb),
          now() + make_interval(secs => greatest(10, least(coalesce(p_ttl_seconds, 21600), 86400))),
          left(coalesce(p_cwd, ''), 1000), left(coalesce(p_model, ''), 80), coalesce(p_new, false))
  returning id into v_id;
  return v_id;
end;
$$;

-- El móvil contesta un permiso o una pregunta: {"decision":"allow"|"deny"|"delegate"} o {"option":"…"}.
create or replace function public.claude_request_answer(p_id uuid, p_answer jsonb)
returns boolean
language plpgsql security definer set search_path = public
as $$
declare v_n int;
begin
  if auth.uid() is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  if not public.is_admin() then raise exception 'not_admin' using errcode = '42501'; end if;
  update public.claude_requests
     set status = 'answered', answer = p_answer, answered_at = now()
   where id = p_id and owner_id = auth.uid() and kind in ('permission', 'question')
     and status = 'pending' and expires_at > now();
  get diagnostics v_n = row_count;
  return v_n = 1;
end;
$$;

-- El hook mira cómo va su petición: {status, answer}. Si ya caducó, la marca.
create or replace function public.claude_request_poll(p_id uuid)
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare v_row public.claude_requests;
begin
  if auth.uid() is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  if not public.is_admin() then raise exception 'not_admin' using errcode = '42501'; end if;
  update public.claude_requests set status = 'expired'
   where id = p_id and owner_id = auth.uid() and status = 'pending' and expires_at <= now();
  select * into v_row from public.claude_requests where id = p_id and owner_id = auth.uid();
  if not found then return jsonb_build_object('status', 'expired'); end if;
  return jsonb_build_object('status', v_row.status, 'answer', v_row.answer);
end;
$$;

-- El hook se rinde (o se contestó en la PC): la petición ya no vale.
create or replace function public.claude_request_expire(p_id uuid)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  if not public.is_admin() then raise exception 'not_admin' using errcode = '42501'; end if;
  update public.claude_requests set status = 'expired'
   where id = p_id and owner_id = auth.uid() and status = 'pending';
end;
$$;

-- La sesión que está esperando se lleva, de una vez y sin que otra se lo quite, el prompt pendiente más antiguo (el dirigido a
-- ella o uno sin destino). Devuelve {id, text, project, remote}; sin prompt, {text: null, remote} (remote = interruptor encendido).
-- Los chats que abre la PC (new_chat) no son para ninguna sesión que espera. Si el prompt dirigido a ella pide **otro modelo**,
-- no se lo lleva: devuelve {text: null, handover: true} y el hook la suelta, así la PC la reanuda con ese modelo.
-- p_resume: lo pide Kyora de escritorio al reanudar la sesión (con el modelo nuevo): ahí no hay traspaso que hacer.
drop function if exists public.claude_prompt_claim(text);
create or replace function public.claude_prompt_claim(p_session text, p_resume boolean default false)
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare v_row public.claude_requests;
begin
  if auth.uid() is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  if not public.is_admin() then raise exception 'not_admin' using errcode = '42501'; end if;
  update public.claude_requests set status = 'expired'
   where owner_id = auth.uid() and kind = 'prompt' and status = 'pending' and expires_at <= now();
  if not coalesce(p_resume, false) and exists (
    select 1 from public.claude_requests r
     where r.owner_id = auth.uid() and r.kind = 'prompt' and r.status = 'pending' and r.expires_at > now()
       and r.session_id = p_session and not r.new_chat and r.model <> ''
       and r.model <> coalesce((select s.model from public.claude_sessions s where s.owner_id = auth.uid() and s.session_id = p_session), '')
  ) then
    return jsonb_build_object('text', null, 'handover', true,
      'remote', coalesce((select remote_control from public.bridge_settings where owner_id = auth.uid()), false));
  end if;
  select * into v_row from public.claude_requests
   where owner_id = auth.uid() and kind = 'prompt' and status = 'pending' and expires_at > now() and not new_chat
     and (session_id is null or session_id = p_session)
   order by created_at
   limit 1
   for update skip locked;
  if not found then
    -- sin prompt: dice si el interruptor sigue encendido, para que la sesión que espera se suelte en cuanto se apague
    return jsonb_build_object('text', null,
      'remote', coalesce((select remote_control from public.bridge_settings where owner_id = auth.uid()), false));
  end if;
  update public.claude_requests set status = 'consumed', answered_at = now() where id = v_row.id;
  return jsonb_build_object('id', v_row.id, 'text', v_row.summary, 'project', v_row.project, 'model', v_row.model, 'remote', true);
end;
$$;

-- Los prompts del móvil que ninguna sesión recogería sola: van dirigidos a una sesión que está inactiva (nadie espera: el interruptor
-- estaba apagado cuando terminó su turno, o el hook se rindió) o que dice «esperando» pero lleva 90 s sin repetirlo (el hook repite
-- «sigo esperando» cada 20 s: si no lo hace, murió). Solo con el interruptor encendido y pasados unos segundos (si la sesión empezaba
-- a esperar justo ahora, que se lo lleve ella). Kyora de escritorio los recoge y **reanuda la sesión** con `claude --resume`,
-- así se vuelve a conectar sin escribir nada en la PC. Devuelve [{session_id, project, cwd, created_at}].
create or replace function public.claude_prompt_orphans()
returns jsonb
language plpgsql security definer set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  if not public.is_admin() then raise exception 'not_admin' using errcode = '42501'; end if;
  if not coalesce((select remote_control from public.bridge_settings where owner_id = auth.uid()), false) then
    return '[]'::jsonb;
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('session_id', s.session_id, 'project', s.project, 'cwd', s.cwd, 'created_at', r.created_at,
                                        'model', r.model)
                     order by r.created_at)
      from public.claude_requests r
      join public.claude_sessions s on s.owner_id = r.owner_id and s.session_id = r.session_id
     where r.owner_id = auth.uid() and r.kind = 'prompt' and r.status = 'pending' and r.expires_at > now() and not r.new_chat
       and r.created_at < now() - interval '3 seconds'
       and (s.state = 'idle' or (s.state = 'waiting' and s.updated_at < now() - interval '90 seconds'))
       and s.state <> 'ended'
  ), '[]'::jsonb);
end;
$$;

-- 4. El interruptor «Control desde el móvil» ---------------------------------------------------------------------------

create table if not exists public.bridge_settings (
  owner_id       uuid        primary key default auth.uid() references auth.users (id) on delete cascade,
  remote_control boolean     not null default false,
  updated_at     timestamptz not null default now()
);

alter table public.bridge_settings enable row level security;
revoke all on public.bridge_settings from anon;
revoke insert, update, delete on public.bridge_settings from authenticated;
grant select on public.bridge_settings to authenticated;

drop policy if exists "bridge_settings: owner select" on public.bridge_settings;
create policy "bridge_settings: owner select" on public.bridge_settings for select to authenticated
  using (owner_id = (select auth.uid()) and public.is_admin());

create or replace function public.remote_control_get()
returns boolean
language plpgsql stable security definer set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  if not public.is_admin() then raise exception 'not_admin' using errcode = '42501'; end if;
  return coalesce((select remote_control from public.bridge_settings where owner_id = auth.uid()), false);
end;
$$;

create or replace function public.remote_control_set(p_on boolean)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  if not public.is_admin() then raise exception 'not_admin' using errcode = '42501'; end if;
  insert into public.bridge_settings (owner_id, remote_control, updated_at) values (auth.uid(), coalesce(p_on, false), now())
  on conflict (owner_id) do update set remote_control = excluded.remote_control, updated_at = now();
  -- al apagarlo, los hooks que esperan se sueltan solos en ~2 s; mientras tanto (o si alguno murió) ninguna sesión sigue «esperando»
  if not coalesce(p_on, false) then
    update public.claude_sessions set state = 'idle', waiting_since = null, updated_at = now()
     where owner_id = auth.uid() and state = 'waiting';
  end if;
end;
$$;

-- 5. CLAUDE en el móvil: proyectos, chats nuevos y órdenes para la PC --------------------------------------------------

-- Los proyectos abiertos desde el móvil: la carpeta principal de cada uno en la PC (un chat por proyecto). Los abre el móvil viendo
-- las carpetas de la PC; la PC dice cuál es la carpeta principal (la del repositorio) de lo que se eligió.
alter table public.bridge_settings add column if not exists claude_projects jsonb not null default '[]'::jsonb;
drop function if exists public.projects_root_get();
drop function if exists public.projects_root_set(text);

create or replace function public.claude_projects_get()
returns jsonb
language plpgsql stable security definer set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  if not public.is_admin() then raise exception 'not_admin' using errcode = '42501'; end if;
  return coalesce((select claude_projects from public.bridge_settings where owner_id = auth.uid()), '[]'::jsonb);
end;
$$;

create or replace function public.claude_projects_set(p_projects jsonb)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  if not public.is_admin() then raise exception 'not_admin' using errcode = '42501'; end if;
  if jsonb_typeof(coalesce(p_projects, '[]'::jsonb)) <> 'array' then raise exception 'bad_projects'; end if;
  insert into public.bridge_settings (owner_id, claude_projects, updated_at) values (auth.uid(), coalesce(p_projects, '[]'::jsonb), now())
  on conflict (owner_id) do update set claude_projects = excluded.claude_projects, updated_at = now();
end;
$$;

-- Lo que la PC cuenta de los proyectos abiertos: [{name, path, updated_at, missing, chats: [{id, title, cwd, updated_at}]}], el más
-- reciente primero.
create table if not exists public.claude_catalog (
  owner_id   uuid        primary key default auth.uid() references auth.users (id) on delete cascade,
  root       text        not null default '',
  projects   jsonb       not null default '[]'::jsonb,
  error      text        not null default '',
  updated_at timestamptz not null default now()
);

alter table public.claude_catalog enable row level security;
revoke all on public.claude_catalog from anon;
revoke insert, update, delete on public.claude_catalog from authenticated;
grant select on public.claude_catalog to authenticated;

drop policy if exists "claude_catalog: owner select" on public.claude_catalog;
create policy "claude_catalog: owner select" on public.claude_catalog for select to authenticated
  using (owner_id = (select auth.uid()) and public.is_admin());

create or replace function public.claude_catalog_set(p_root text, p_projects jsonb, p_error text default '')
returns void
language plpgsql security definer set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  if not public.is_admin() then raise exception 'not_admin' using errcode = '42501'; end if;
  insert into public.claude_catalog (owner_id, root, projects, error, updated_at)
  values (auth.uid(), coalesce(p_root, ''), coalesce(p_projects, '[]'::jsonb), left(coalesce(p_error, ''), 400), now())
  on conflict (owner_id) do update
    set root = excluded.root, projects = excluded.projects, error = excluded.error, updated_at = now();
end;
$$;

-- Los chats que la PC debe abrir o reabrir (prompts con new_chat): [{id, session_id, project, cwd, model, text}].
create or replace function public.claude_prompt_fresh()
returns jsonb
language plpgsql security definer set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  if not public.is_admin() then raise exception 'not_admin' using errcode = '42501'; end if;
  update public.claude_requests set status = 'expired'
   where owner_id = auth.uid() and kind = 'prompt' and status = 'pending' and expires_at <= now();
  if not coalesce((select remote_control from public.bridge_settings where owner_id = auth.uid()), false) then
    return '[]'::jsonb;
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', r.id, 'session_id', r.session_id, 'project', r.project, 'cwd', r.cwd,
                                        'model', r.model, 'text', r.summary) order by r.created_at)
      from public.claude_requests r
     where r.owner_id = auth.uid() and r.kind = 'prompt' and r.status = 'pending' and r.expires_at > now() and r.new_chat
  ), '[]'::jsonb);
end;
$$;

-- La PC se lleva uno de esos prompts (una sola vez) y apunta la sesión que abrió. Devuelve el texto, o null si ya no estaba.
create or replace function public.claude_prompt_take(p_id uuid, p_session text)
returns text
language plpgsql security definer set search_path = public
as $$
declare v_text text;
begin
  if auth.uid() is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  if not public.is_admin() then raise exception 'not_admin' using errcode = '42501'; end if;
  update public.claude_requests
     set status = 'consumed', answered_at = now(), session_id = coalesce(nullif(p_session, ''), session_id)
   where id = p_id and owner_id = auth.uid() and kind = 'prompt' and status = 'pending' and new_chat and expires_at > now()
  returning summary into v_text;
  return v_text;
end;
$$;

-- Órdenes del móvil para la PC: ver las carpetas (y archivos) de una ruta (browse), abrir un proyecto (open_project: su carpeta
-- principal), crear una carpeta de proyecto (new_project) o volver a leer los proyectos (refresh). La PC las recoge, las hace y
-- deja el resultado.
create table if not exists public.claude_commands (
  id         uuid        primary key default gen_random_uuid(),
  owner_id   uuid        not null default auth.uid() references auth.users (id) on delete cascade,
  kind       text        not null,
  payload    jsonb       not null default '{}'::jsonb,
  status     text        not null default 'pending' check (status in ('pending', 'done', 'failed')),
  result     jsonb,
  created_at timestamptz not null default now(),
  done_at    timestamptz
);

alter table public.claude_commands drop constraint if exists claude_commands_kind_check;
alter table public.claude_commands add constraint claude_commands_kind_check
  check (kind in ('browse', 'open_project', 'new_project', 'refresh'));

create index if not exists claude_commands_pending_idx on public.claude_commands (owner_id, status, created_at);

alter table public.claude_commands enable row level security;
revoke all on public.claude_commands from anon;
revoke insert, update, delete on public.claude_commands from authenticated;
grant select on public.claude_commands to authenticated;

drop policy if exists "claude_commands: owner select" on public.claude_commands;
create policy "claude_commands: owner select" on public.claude_commands for select to authenticated
  using (owner_id = (select auth.uid()) and public.is_admin());

create or replace function public.claude_command_create(p_kind text, p_payload jsonb default '{}'::jsonb)
returns uuid
language plpgsql security definer set search_path = public
as $$
declare v_id uuid;
begin
  if auth.uid() is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  if not public.is_admin() then raise exception 'not_admin' using errcode = '42501'; end if;
  if p_kind not in ('browse', 'open_project', 'new_project', 'refresh') then raise exception 'bad_kind'; end if;
  -- lo viejo se limpia solo
  delete from public.claude_commands where owner_id = auth.uid() and created_at < now() - interval '1 day';
  insert into public.claude_commands (owner_id, kind, payload) values (auth.uid(), p_kind, coalesce(p_payload, '{}'::jsonb))
  returning id into v_id;
  return v_id;
end;
$$;

-- La PC: las órdenes que esperan (las de hace más de 2 min ya no se hacen: nadie las mira).
create or replace function public.claude_command_pending()
returns jsonb
language plpgsql security definer set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  if not public.is_admin() then raise exception 'not_admin' using errcode = '42501'; end if;
  update public.claude_commands set status = 'failed', result = '{"error": "caducó"}'::jsonb, done_at = now()
   where owner_id = auth.uid() and status = 'pending' and created_at < now() - interval '2 minutes';
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', c.id, 'kind', c.kind, 'payload', c.payload) order by c.created_at)
      from public.claude_commands c where c.owner_id = auth.uid() and c.status = 'pending'
  ), '[]'::jsonb);
end;
$$;

create or replace function public.claude_command_finish(p_id uuid, p_ok boolean, p_result jsonb)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  if not public.is_admin() then raise exception 'not_admin' using errcode = '42501'; end if;
  update public.claude_commands set status = case when p_ok then 'done' else 'failed' end, result = p_result, done_at = now()
   where id = p_id and owner_id = auth.uid() and status = 'pending';
end;
$$;

-- «Borrar todos los mensajes» en CLAUDE del móvil: tus prompts, los permisos y las preguntas (el hook que esperara uno lo da por caducado
-- y sale el diálogo en la PC) y las sesiones que ya no hacen nada (las que trabajan o esperan siguen). Devuelve cuántas peticiones borró.
create or replace function public.claude_requests_clear()
returns int
language plpgsql security definer set search_path = public
as $$
declare v_count int;
begin
  if auth.uid() is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  if not public.is_admin() then raise exception 'not_admin' using errcode = '42501'; end if;
  delete from public.claude_requests where owner_id = auth.uid();
  get diagnostics v_count = row_count;
  delete from public.claude_sessions where owner_id = auth.uid() and state in ('idle', 'ended');
  return v_count;
end;
$$;

-- Permisos de las funciones: solo cuentas con sesión (dentro, además, se exige ser administrador).
do $$
declare f text;
begin
  foreach f in array array[
    'touch_device(text, jsonb)', 'device_status()',
    'claude_session_set(text, text, text, text, text, text)',
    'claude_request_create(text, text, text, text, text, jsonb, int, text, text, boolean)',
    'claude_request_answer(uuid, jsonb)', 'claude_request_poll(uuid)', 'claude_request_expire(uuid)',
    'claude_prompt_claim(text, boolean)', 'claude_prompt_orphans()', 'remote_control_get()', 'remote_control_set(boolean)',
    'claude_projects_get()', 'claude_projects_set(jsonb)', 'claude_catalog_set(text, jsonb, text)',
    'claude_prompt_fresh()', 'claude_prompt_take(uuid, text)',
    'claude_command_create(text, jsonb)', 'claude_command_pending()', 'claude_command_finish(uuid, boolean, jsonb)',
    'claude_requests_clear()'
  ] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

-- Realtime: el móvil se entera al momento de lo que cambie.
alter table public.device_presence replica identity full;
alter table public.claude_sessions replica identity full;
alter table public.claude_requests replica identity full;
alter table public.bridge_settings replica identity full;
alter table public.claude_catalog replica identity full;
alter table public.claude_commands replica identity full;
do $$ begin
  alter publication supabase_realtime add table public.device_presence;
exception when duplicate_object then null; when undefined_object then null; end $$;
do $$ begin
  alter publication supabase_realtime add table public.claude_sessions;
exception when duplicate_object then null; when undefined_object then null; end $$;
do $$ begin
  alter publication supabase_realtime add table public.claude_requests;
exception when duplicate_object then null; when undefined_object then null; end $$;
do $$ begin
  alter publication supabase_realtime add table public.bridge_settings;
exception when duplicate_object then null; when undefined_object then null; end $$;
do $$ begin
  alter publication supabase_realtime add table public.claude_catalog;
exception when duplicate_object then null; when undefined_object then null; end $$;
do $$ begin
  alter publication supabase_realtime add table public.claude_commands;
exception when duplicate_object then null; when undefined_object then null; end $$;
