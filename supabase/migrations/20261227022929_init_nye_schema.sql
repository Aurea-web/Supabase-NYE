-- ============================================================================
-- Año Nuevo 2027: salas (multi-sala), deseos con desbloqueo temporal y
-- moderación posterior (ocultar/reportar).
-- Modelo de acceso:
--   anon            -> solo lectura pública: salas, deseos desbloqueados y no
--                      ocultos, y RPCs de solo lectura (conteo y feed)
--   authenticated   -> sin acceso (la app no usa cuentas)
--   service_role    -> acceso completo (Route Handlers del backend)
-- ============================================================================

-- ============================================================================
-- 1. TABLAS
-- ============================================================================

create table public.rooms (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique,
  title text not null,
  scene text not null default 'toast'
    check (scene in ('toast', 'city', 'beach')),
  timezone text not null default 'UTC',
  unlock_at timestamptz not null,
  is_open boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint rooms_slug_format
    check (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$' and char_length(slug) between 3 and 40),
  constraint rooms_title_length
    check (char_length(btrim(title)) between 1 and 80),
  constraint rooms_timezone_length
    check (char_length(btrim(timezone)) between 1 and 64)
);

-- El token de administración se guarda solo como hash y en tabla privada.
create table public.room_credentials (
  room_id uuid primary key references public.rooms(id) on delete cascade,
  admin_token_hash text not null check (char_length(admin_token_hash) >= 32),
  created_at timestamptz not null default now()
);

create table public.wishes (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.rooms(id) on delete cascade,
  kind text not null
    check (kind in ('firework', 'toast', 'grape', 'sparkler')),
  content text not null
    check (char_length(btrim(content)) between 1 and 280),
  author_name text
    check (author_name is null or char_length(btrim(author_name)) between 1 and 30),
  is_hidden boolean not null default false,
  created_at timestamptz not null default now()
);

-- Reportes de visitantes (moderación posterior). Solo backend.
create table public.wish_reports (
  id uuid primary key default gen_random_uuid(),
  wish_id uuid not null references public.wishes(id) on delete cascade,
  reason text check (reason is null or char_length(btrim(reason)) <= 200),
  reporter_hash text not null check (char_length(reporter_hash) >= 16),
  created_at timestamptz not null default now(),
  unique (wish_id, reporter_hash)
);

-- Registro de rate limit por acción y hash de IP. Solo backend.
create table public.wish_rate_events (
  id uuid primary key default gen_random_uuid(),
  action text not null
    check (action in ('create_room', 'submit_wish', 'report_wish')),
  subject_hash text not null check (char_length(subject_hash) >= 16),
  room_id uuid references public.rooms(id) on delete cascade,
  created_at timestamptz not null default now()
);

-- ============================================================================
-- 2. ÍNDICES
-- ============================================================================
create index idx_wishes_room_created_visible
  on public.wishes (room_id, created_at desc, id desc)
  where not is_hidden;

create index idx_wishes_room
  on public.wishes (room_id);

create index idx_wish_reports_wish_created
  on public.wish_reports (wish_id, created_at desc);

create index idx_wish_rate_events_lookup
  on public.wish_rate_events (action, subject_hash, created_at desc);

-- ============================================================================
-- 3. TRIGGER updated_at
-- ============================================================================
create or replace function public.set_updated_at()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

revoke execute on function public.set_updated_at() from public, anon, authenticated;
grant execute on function public.set_updated_at() to service_role;

create trigger trg_rooms_updated_at
  before update on public.rooms
  for each row execute function public.set_updated_at();

-- ============================================================================
-- 4. RLS + GRANTS (van juntos en la misma migración)
-- ============================================================================
alter table public.rooms enable row level security;
alter table public.wishes enable row level security;
alter table public.room_credentials enable row level security;
alter table public.wish_reports enable row level security;
alter table public.wish_rate_events enable row level security;

-- Sin privilegios implícitos de cliente; todo se otorga explícitamente.
revoke all on table
  public.rooms,
  public.wishes,
  public.room_credentials,
  public.wish_reports,
  public.wish_rate_events
from public, anon, authenticated;

grant usage on schema public to anon, service_role;

-- Backend del agente: acceso completo (service_role hace bypass de RLS).
grant select, insert, update, delete on table
  public.rooms,
  public.wishes,
  public.room_credentials,
  public.wish_reports,
  public.wish_rate_events
to service_role;

-- Visitantes anónimos: solo lectura de datos públicos (RLS filtra filas).
grant select on table public.rooms, public.wishes to anon;

create policy "rooms_select_public"
on public.rooms
for select
to anon
using ( true );

create policy "wishes_select_unlocked"
on public.wishes
for select
to anon
using (
  not is_hidden
  and exists (
    select 1
    from public.rooms r
    where r.id = wishes.room_id
      and r.unlock_at <= now()
  )
);

-- room_credentials, wish_reports y wish_rate_events:
-- RLS activo SIN políticas = denegado a anon/authenticated. Solo backend.

-- ============================================================================
-- 5. FUNCIONES RPC DE LECTURA PÚBLICA
-- ============================================================================

-- Vista pública de una sala + conteo de deseos (incluye bloqueados sin
-- exponer su contenido). security definer porque necesita contar filas que
-- anon no puede leer; solo devuelve agregados y metadatos públicos.
create or replace function public.get_room_overview(p_slug text)
returns table (
  room_id uuid,
  slug text,
  title text,
  scene text,
  timezone text,
  unlock_at timestamptz,
  is_open boolean,
  is_unlocked boolean,
  server_now timestamptz,
  wish_count bigint
)
language sql
stable
security definer
set search_path = ''
as $$
  select
    r.id,
    r.slug,
    r.title,
    r.scene,
    r.timezone,
    r.unlock_at,
    r.is_open,
    (r.unlock_at <= now()) as is_unlocked,
    now() as server_now,
    (
      select count(*)
      from public.wishes w
      where w.room_id = r.id
        and not w.is_hidden
    ) as wish_count
  from public.rooms r
  where r.slug = p_slug;
$$;

-- Feed paginado de deseos ya desbloqueados y no ocultos. security invoker:
-- respeta RLS; ademas filtra explicitamente para que tambien funcione con
-- service_role (que hace bypass de RLS).
create or replace function public.get_unlocked_wishes(
  p_slug text,
  p_limit integer default 50,
  p_before_created_at timestamptz default null,
  p_before_id uuid default null
)
returns table (
  id uuid,
  room_id uuid,
  kind text,
  content text,
  author_name text,
  created_at timestamptz
)
language sql
stable
security invoker
set search_path = ''
as $$
  select
    w.id,
    w.room_id,
    w.kind,
    w.content,
    w.author_name,
    w.created_at
  from public.wishes w
  join public.rooms r on r.id = w.room_id
  where r.slug = p_slug
    and w.is_hidden = false
    and r.unlock_at <= now()
    and (
      p_before_created_at is null
      or w.created_at < p_before_created_at
      or (
        w.created_at = p_before_created_at
        and w.id < coalesce(p_before_id, 'ffffffff-ffff-ffff-ffff-ffffffffffff'::uuid)
      )
    )
  order by w.created_at desc, w.id desc
  limit least(greatest(coalesce(p_limit, 50), 1), 100);
$$;

revoke execute on function public.get_room_overview(text)
  from public, anon, authenticated;
revoke execute on function public.get_unlocked_wishes(text, integer, timestamptz, uuid)
  from public, anon, authenticated;

grant execute on function public.get_room_overview(text)
  to anon, service_role;
grant execute on function public.get_unlocked_wishes(text, integer, timestamptz, uuid)
  to anon, service_role;
