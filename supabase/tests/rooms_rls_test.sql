begin;
select plan(14);

-- Fixtures (ejecutados como postgres, dueño de las tablas)
insert into public.rooms
  (id, slug, title, timezone, unlock_at, created_at, updated_at)
values
  ('11111111-1111-1111-1111-111111111111', 'brindis-bloqueado', 'Brindis bloqueado',
   'America/Argentina/Buenos_Aires', '2099-01-01T00:00:00Z',
   '2026-12-01T00:00:00Z', '2026-12-01T00:00:00Z'),
  ('22222222-2222-2222-2222-222222222222', 'brindis-abierto', 'Brindis abierto',
   'Europe/Madrid', '2020-01-01T00:00:00Z',
   '2026-12-01T00:00:00Z', '2026-12-01T00:00:00Z');

insert into public.room_credentials (room_id, admin_token_hash)
values ('11111111-1111-1111-1111-111111111111', repeat('a', 64));

insert into public.wishes (room_id, kind, content)
values ('11111111-1111-1111-1111-111111111111', 'toast', 'Deseo bloqueado');

-- Restricciones de salas
select throws_ok(
  $$insert into public.rooms (slug, title, unlock_at)
    values ('Mal Slug', 'Sala inválida', now())$$,
  '23514', null, 'slug inválido rechazado');

select throws_ok(
  $$insert into public.rooms (slug, title, unlock_at)
    values ('brindis-abierto', 'Sala duplicada', now())$$,
  '23505', null, 'slug duplicado rechazado');

select throws_ok(
  $$insert into public.rooms (slug, title, unlock_at)
    values ('titulo-vacio', '   ', now())$$,
  '23514', null, 'título vacío rechazado');

-- Trigger updated_at
update public.rooms set title = 'Brindis bloqueado editado'
where id = '11111111-1111-1111-1111-111111111111';

select ok(
  (select updated_at > '2026-12-01T00:00:00Z'::timestamptz
   from public.rooms where id = '11111111-1111-1111-1111-111111111111'),
  'trigger actualiza updated_at');

-- Visitantes anónimos
set local role anon;

-- Acotado a las fixtures: la DB local puede tener salas del seed (dev-*).
select results_eq(
  $$select slug from public.rooms
    where slug in ('brindis-abierto', 'brindis-bloqueado')
    order by slug$$,
  array['brindis-abierto', 'brindis-bloqueado'],
  'anon puede leer las salas públicas');

select is(
  (select wish_count from public.get_room_overview('brindis-bloqueado')),
  1::bigint,
  'conteo incluye deseos bloqueados sin exponer su contenido');

select is(
  (select is_unlocked from public.get_room_overview('brindis-bloqueado')),
  false,
  'sala futura figura como bloqueada');

select is(
  (select is_unlocked from public.get_room_overview('brindis-abierto')),
  true,
  'sala pasada figura como desbloqueada');

select is(
  (select wish_count from public.get_room_overview('brindis-abierto')),
  0::bigint,
  'sala sin deseos devuelve conteo cero');

select throws_ok(
  $$insert into public.rooms (slug, title, unlock_at)
    values ('sala-anon', 'Sala anónima', now())$$,
  '42501', null, 'anon no puede crear salas');

select throws_ok(
  $$select * from public.room_credentials$$,
  '42501', null, 'anon no puede leer credenciales de salas');

select throws_ok(
  $$select * from public.wish_reports$$,
  '42501', null, 'anon no puede leer reportes');

select throws_ok(
  $$select * from public.wish_rate_events$$,
  '42501', null, 'anon no puede leer el registro de rate limit');

select throws_ok(
  $$update public.rooms set title = 'hackeada'$$,
  '42501', null, 'anon no puede actualizar salas');

select * from finish();
rollback;
