begin;
select plan(20);

-- Fixtures (ejecutados como postgres, dueño de las tablas)
insert into public.rooms (id, slug, title, timezone, unlock_at)
values
  ('11111111-1111-1111-1111-111111111111', 'brindis-bloqueado', 'Brindis bloqueado',
   'America/Argentina/Buenos_Aires', '2099-01-01T00:00:00Z'),
  ('22222222-2222-2222-2222-222222222222', 'brindis-abierto', 'Brindis abierto',
   'Europe/Madrid', '2020-01-01T00:00:00Z');

insert into public.wishes
  (id, room_id, kind, content, author_name, created_at, is_hidden)
values
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '11111111-1111-1111-1111-111111111111',
   'firework', 'Deseo bloqueado', null, '2026-12-31T23:00:00Z', false),
  ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', '22222222-2222-2222-2222-222222222222',
   'toast', 'Deseo antiguo', 'Ana', '2026-12-31T23:00:00Z', false),
  ('cccccccc-cccc-cccc-cccc-cccccccccccc', '22222222-2222-2222-2222-222222222222',
   'grape', 'Deseo reciente', 'Luis', '2026-12-31T23:05:00Z', false),
  ('dddddddd-dddd-dddd-dddd-dddddddddddd', '22222222-2222-2222-2222-222222222222',
   'sparkler', 'Deseo oculto', null, '2026-12-31T23:10:00Z', true);

-- Restricciones de deseos
select throws_ok(
  $$insert into public.wishes (room_id, kind, content)
    values ('22222222-2222-2222-2222-222222222222', 'toast', repeat('a', 281))$$,
  '23514', null, 'mensaje de más de 280 caracteres rechazado');

select throws_ok(
  $$insert into public.wishes (room_id, kind, content)
    values ('22222222-2222-2222-2222-222222222222', 'toast', '   ')$$,
  '23514', null, 'mensaje vacío rechazado');

select throws_ok(
  $$insert into public.wishes (room_id, kind, content)
    values ('22222222-2222-2222-2222-222222222222', 'cohete', 'Tipo inválido')$$,
  '23514', null, 'tipo de deseo inválido rechazado');

select throws_ok(
  $$insert into public.wishes (room_id, kind, content, author_name)
    values ('22222222-2222-2222-2222-222222222222', 'toast', 'Nombre largo', repeat('n', 31))$$,
  '23514', null, 'nombre de más de 30 caracteres rechazado');

-- Visitantes anónimos antes del desbloqueo
set local role anon;

-- Acotado a las salas fixture: la DB local puede tener deseos del seed.
select results_eq(
  $$select content from public.wishes
    where room_id in (
      '11111111-1111-1111-1111-111111111111',
      '22222222-2222-2222-2222-222222222222'
    )
    order by content$$,
  array['Deseo antiguo', 'Deseo reciente'],
  'anon solo ve deseos desbloqueados y no ocultos');

select is_empty(
  $$select * from public.get_unlocked_wishes('brindis-bloqueado')$$,
  'feed de una sala bloqueada está vacío');

select results_eq(
  $$select content from public.get_unlocked_wishes('brindis-abierto')$$,
  array['Deseo reciente', 'Deseo antiguo'],
  'feed desbloqueado ordenado del más reciente al más antiguo');

select results_eq(
  $$select content from public.get_unlocked_wishes('brindis-abierto', 1)$$,
  array['Deseo reciente'],
  'feed respeta el límite de resultados');

select results_eq(
  $$select content
    from public.get_unlocked_wishes(
      'brindis-abierto', 10,
      '2026-12-31T23:05:00Z'::timestamptz,
      'cccccccc-cccc-cccc-cccc-cccccccccccc'::uuid
    )$$,
  array['Deseo antiguo'],
  'feed pagina con el cursor (created_at, id)');

select throws_ok(
  $$insert into public.wishes (room_id, kind, content)
    values ('22222222-2222-2222-2222-222222222222', 'toast', 'Deseo anónimo')$$,
  '42501', null, 'anon no puede insertar deseos directamente');

select throws_ok(
  $$update public.wishes set content = 'hackeado'$$,
  '42501', null, 'anon no puede actualizar deseos');

select throws_ok(
  $$delete from public.wishes$$,
  '42501', null, 'anon no puede borrar deseos');

-- Al pasar unlock_at a pasado, el deseo se vuelve visible
reset role;
update public.rooms set unlock_at = '2020-01-01T00:00:00Z'
where id = '11111111-1111-1111-1111-111111111111';
set local role anon;

select results_eq(
  $$select content from public.wishes
    where room_id = '11111111-1111-1111-1111-111111111111'$$,
  array['Deseo bloqueado'],
  'anon ve el deseo cuando la sala se desbloquea');

select results_eq(
  $$select content from public.get_unlocked_wishes('brindis-bloqueado')$$,
  array['Deseo bloqueado'],
  'el feed ve el deseo cuando la sala se desbloquea');

-- Backend (service_role)
reset role;
set local role service_role;

select lives_ok(
  $$insert into public.wishes (room_id, kind, content, author_name)
    values ('22222222-2222-2222-2222-222222222222', 'firework', 'Deseo backend', 'Backend')$$,
  'service_role inserta deseos');

select lives_ok(
  $$update public.wishes set is_hidden = true
    where id = 'cccccccc-cccc-cccc-cccc-cccccccccccc'$$,
  'service_role oculta deseos');

select lives_ok(
  $$delete from public.wishes
    where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'$$,
  'service_role borra deseos');

reset role;
set local role anon;

select is_empty(
  $$select * from public.wishes
    where id = 'cccccccc-cccc-cccc-cccc-cccccccccccc'$$,
  'un deseo oculto deja de ser visible');

select is_empty(
  $$select * from public.get_unlocked_wishes('brindis-abierto')
    where content = 'Deseo oculto'$$,
  'el feed excluye los deseos ocultos');

select results_eq(
  $$select content from public.wishes where content = 'Deseo backend'$$,
  array['Deseo backend'],
  'un deseo creado por el backend aparece tras el desbloqueo');

select * from finish();
rollback;
