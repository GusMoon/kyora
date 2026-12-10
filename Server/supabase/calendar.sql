-- =====================================================================================================================
-- Kyora · El calendario de Mobile (la tabla events).
--
-- Para un proyecto que ya existe: pega este archivo entero en Supabase > SQL Editor y pulsa Run (después de schema.sql). Se
-- puede ejecutar varias veces sin error.
--
-- Qué hace:
--   1. Crea public.events: los eventos de tu calendario, con el mismo esquema de sincronización que vault_entries (ids
--      del dispositivo, borrado suave, gana el updated_at más reciente con sync_guard y synced_at del servidor).
--      Cada evento lleva el nombre de su calendario («Personal», «Trabajo»…) y su color.
--   2. Solo ves y cambias tus eventos (RLS por owner_id). No se borran filas: borrar es poner deleted_at.
--   3. La añade a Realtime para que la app se entere al momento de lo que cambie en otro dispositivo.
-- Qué NO hace: no toca ninguna otra tabla ni dato.
-- =====================================================================================================================

create table if not exists public.events (
  id           uuid        primary key,
  owner_id     uuid        not null default auth.uid() references auth.users (id) on delete cascade,
  title        text        not null check (length(btrim(title)) > 0),
  description  text        not null default '',
  starts_at    timestamptz not null,
  ends_at      timestamptz,
  all_day      boolean     not null default false,
  calendar     text        not null default 'Personal' check (length(btrim(calendar)) > 0),
  color        text        not null default '#4fb4ff',
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  deleted_at   timestamptz,
  synced_at    timestamptz not null default clock_timestamp()
);

-- si la tabla venía de antes (Merida), se le añade lo que falte
alter table public.events add column if not exists calendar text not null default 'Personal';

create index if not exists events_owner_synced_idx on public.events (owner_id, synced_at);
create index if not exists events_owner_starts_idx on public.events (owner_id, starts_at);

drop trigger if exists events_sync_guard on public.events;
create trigger events_sync_guard before insert or update on public.events for each row execute function public.sync_guard();

alter table public.events enable row level security;
revoke all on public.events from anon;
revoke delete on public.events from authenticated;   -- solo borrado suave (deleted_at)
grant select, insert, update on public.events to authenticated;

drop policy if exists "events: owner select" on public.events;
drop policy if exists "events: owner insert" on public.events;
drop policy if exists "events: owner update" on public.events;
create policy "events: owner select" on public.events for select to authenticated using (owner_id = (select auth.uid()));
create policy "events: owner insert" on public.events for insert to authenticated with check (owner_id = (select auth.uid()));
create policy "events: owner update" on public.events for update to authenticated
  using (owner_id = (select auth.uid())) with check (owner_id = (select auth.uid()));

alter table public.events replica identity full;
do $$ begin
  alter publication supabase_realtime add table public.events;
exception when duplicate_object then null; when undefined_object then null; end $$;
