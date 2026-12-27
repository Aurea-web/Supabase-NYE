begin;
select plan(32);

-- Fixtures
insert into public.rooms (id, slug, title, unlock_at)
values ('11111111-1111-1111-1111-111111111111', 'sala-test', 'Sala de prueba',
        '2099-01-01T00:00:00Z');

insert into public.room_credentials (room_id, admin_token_hash)
values ('11111111-1111-1111-1111-111111111111', repeat('a', 64));

insert into public.wishes (id, room_id, kind, content)
values ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '11111111-1111-1111-1111-111111111111',
        'toast', 'Deseo de prueba');

insert into public.wish_reports (wish_id, reporter_hash)
values ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', repeat('b', 64));

insert into public.wish_rate_events (action, subject_hash)
values ('submit_wish', repeat('c', 64));

-- 1-5: RLS activado en las 5 tablas
select ok((select relrowsecurity from pg_class where oid = 'public.rooms'::regclass),
  'RLS activado en rooms');
select ok((select relrowsecurity from pg_class where oid = 'public.wishes'::regclass),
  'RLS activado en wishes');
select ok((select relrowsecurity from pg_class where oid = 'public.room_credentials'::regclass),
  'RLS activado en room_credentials');
select ok((select relrowsecurity from pg_class where oid = 'public.wish_reports'::regclass),
  'RLS activado en wish_reports');
select ok((select relrowsecurity from pg_class where oid = 'public.wish_rate_events'::regclass),
  'RLS activado en wish_rate_events');

-- 6-10: privilegios de anon
select ok(has_table_privilege('anon', 'public.rooms', 'SELECT'),
  'anon puede leer rooms');
select ok(has_table_privilege('anon', 'public.wishes', 'SELECT'),
  'anon puede leer wishes');
select ok(not has_table_privilege('anon', 'public.room_credentials', 'SELECT'),
  'anon sin privilegios en room_credentials');
select ok(not has_table_privilege('anon', 'public.wish_reports', 'SELECT'),
  'anon sin privilegios en wish_reports');
select ok(not has_table_privilege('anon', 'public.wish_rate_events', 'SELECT'),
  'anon sin privilegios en wish_rate_events');

-- 11-15: authenticated no tiene acceso a ninguna tabla
select ok(not has_table_privilege('authenticated', 'public.rooms', 'SELECT'),
  'authenticated sin privilegios en rooms');
select ok(not has_table_privilege('authenticated', 'public.wishes', 'SELECT'),
  'authenticated sin privilegios en wishes');
select ok(not has_table_privilege('authenticated', 'public.room_credentials', 'SELECT'),
  'authenticated sin privilegios en room_credentials');
select ok(not has_table_privilege('authenticated', 'public.wish_reports', 'SELECT'),
  'authenticated sin privilegios en wish_reports');
select ok(not has_table_privilege('authenticated', 'public.wish_rate_events', 'SELECT'),
  'authenticated sin privilegios en wish_rate_events');

-- 16-19: anon no puede escribir
select ok(not has_table_privilege('anon', 'public.rooms', 'INSERT'),
  'anon no puede insertar rooms');
select ok(not has_table_privilege('anon', 'public.wishes', 'INSERT'),
  'anon no puede insertar wishes');
select ok(not has_table_privilege('anon', 'public.wishes', 'UPDATE'),
  'anon no puede actualizar wishes');
select ok(not has_table_privilege('anon', 'public.wishes', 'DELETE'),
  'anon no puede borrar wishes');

-- 20-24: permisos de funciones
select ok(has_function_privilege('anon', 'public.get_room_overview(text)', 'EXECUTE'),
  'anon puede ejecutar get_room_overview');
select ok(has_function_privilege('anon',
  'public.get_unlocked_wishes(text, integer, timestamptz, uuid)', 'EXECUTE'),
  'anon puede ejecutar get_unlocked_wishes');
select ok(not has_function_privilege('authenticated',
  'public.get_room_overview(text)', 'EXECUTE'),
  'authenticated no puede ejecutar get_room_overview');
select ok(not has_function_privilege('authenticated',
  'public.get_unlocked_wishes(text, integer, timestamptz, uuid)', 'EXECUTE'),
  'authenticated no puede ejecutar get_unlocked_wishes');
select ok(not has_function_privilege('anon', 'public.set_updated_at()', 'EXECUTE'),
  'anon no puede ejecutar la función de trigger');

-- 25-28: service_role tiene acceso completo a las tablas
select ok(has_table_privilege('service_role', 'public.room_credentials', 'SELECT'),
  'service_role puede leer room_credentials');
select ok(has_table_privilege('service_role', 'public.wishes', 'INSERT'),
  'service_role puede insertar wishes');
select ok(has_table_privilege('service_role', 'public.wishes', 'UPDATE'),
  'service_role puede actualizar wishes');
select ok(has_table_privilege('service_role', 'public.wishes', 'DELETE'),
  'service_role puede borrar wishes');

-- 29-30: roles de cliente bloqueados también en ejecución real
set local role anon;
select throws_ok(
  $$select * from public.room_credentials$$,
  '42501', null, 'anon no puede leer credenciales');

set local role authenticated;
select throws_ok(
  $$select * from public.wishes$$,
  '42501', null, 'authenticated no puede leer wishes');

-- 31-32: service_role sí puede operar sobre tablas privadas y deseos
reset role;
set local role service_role;

select lives_ok(
  $$select 1 from public.room_credentials
    union all select 1 from public.wish_reports
    union all select 1 from public.wish_rate_events$$,
  'service_role lee las tablas privadas');

select lives_ok(
  $$update public.wishes set is_hidden = true
    where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'$$,
  'service_role puede ocultar deseos');

select * from finish();
rollback;
