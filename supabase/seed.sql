-- ============================================================================
-- Seed SOLO para desarrollo local (Supabase-NYE).
-- Se ejecuta con `supabase db reset` y con `scripts/dev.ps1 seed`.
-- NUNCA correrlo contra un proyecto remoto/beta con datos reales.
--
-- Salas demo (todas con slug `dev-*`): el seed borra y recrea solo esas
-- salas, sin tocar salas propias creadas desde la app.
-- Token de admin fijo de desarrollo: dev-admin-2027
-- (SHA-256 hex: 36be304cb7ebbc85ca3ae492478060f52eecde238a1e954dbbbc4b4813cacb40)
-- Las fechas son relativas a now(): al re-sembrar se rearman las cuentas
-- regresivas.
-- Nota: este archivo es ASCII a proposito (titulos/deseos sin acentos) para
-- evitar doble encoding segun el locale del psql que lo ejecute.
-- ============================================================================

delete from public.rooms
where slug like 'dev-%';

insert into public.rooms (slug, title, scene, timezone, unlock_at, is_open)
values
  (
    'dev-sellada',
    'Dev - Sellada en 2 dias',
    'toast',
    'America/Argentina/Buenos_Aires',
    now() + interval '2 days',
    true
  ),
  (
    'dev-cuenta-regresiva',
    'Dev - Cuenta regresiva (3 min)',
    'toast',
    'America/Argentina/Buenos_Aires',
    now() + interval '3 minutes',
    true
  ),
  (
    'dev-revelada',
    'Dev - Revelada',
    'toast',
    'America/Argentina/Buenos_Aires',
    now() - interval '1 hour',
    true
  ),
  (
    'dev-vacia',
    'Dev - Vacia revelada',
    'toast',
    'UTC',
    now() - interval '1 hour',
    true
  ),
  (
    'dev-cerrada',
    'Dev - Cerrada y sellada',
    'toast',
    'America/Argentina/Buenos_Aires',
    now() + interval '1 day',
    false
  ),
  (
    'dev-muchos',
    'Dev - Muchos deseos (paginacion)',
    'toast',
    'America/Argentina/Buenos_Aires',
    now() - interval '2 hours',
    true
  );

-- Credenciales: hash SHA-256 hex del token fijo de desarrollo.
insert into public.room_credentials (room_id, admin_token_hash)
select id, '36be304cb7ebbc85ca3ae492478060f52eecde238a1e954dbbbc4b4813cacb40'
from public.rooms
where slug in (
  'dev-sellada',
  'dev-cuenta-regresiva',
  'dev-revelada',
  'dev-vacia',
  'dev-cerrada',
  'dev-muchos'
);

-- Deseos de dev-sellada (sellados: no visibles hasta el desbloqueo).
insert into public.wishes (room_id, kind, content, author_name, is_hidden, created_at)
values
  ((select id from public.rooms where slug = 'dev-sellada'), 'toast',
   'Que el 2027 nos encuentre brindando juntos', 'Vale', false, now() - interval '5 hours'),
  ((select id from public.rooms where slug = 'dev-sellada'), 'firework',
   'Salud, trabajo y mucho tiempo en familia', null, false, now() - interval '4 hours'),
  ((select id from public.rooms where slug = 'dev-sellada'), 'grape',
   'Que no falten las 12 uvas ni las risas', 'Tomi', false, now() - interval '3 hours'),
  ((select id from public.rooms where slug = 'dev-sellada'), 'sparkler',
   'Un deseo guardado para la medianoche', 'Ana', false, now() - interval '2 hours');

-- Deseos de dev-cuenta-regresiva (se desbloquea 3 minutos despues del seed).
insert into public.wishes (room_id, kind, content, author_name, is_hidden, created_at)
values
  ((select id from public.rooms where slug = 'dev-cuenta-regresiva'), 'toast',
   'Llego el momento: a brindar por el 2027', 'Dev', false, now() - interval '9 minutes'),
  ((select id from public.rooms where slug = 'dev-cuenta-regresiva'), 'firework',
   'Fuegos artificiales para recibir el anio', null, false, now() - interval '7 minutes'),
  ((select id from public.rooms where slug = 'dev-cuenta-regresiva'), 'grape',
   'Doce uvas, doce deseos', 'Lau', false, now() - interval '5 minutes');

-- Deseos de dev-revelada: visibles, uno reportado y uno oculto.
insert into public.wishes (room_id, kind, content, author_name, is_hidden, created_at)
values
  ((select id from public.rooms where slug = 'dev-revelada'), 'toast',
   'Por un 2027 lleno de brindis compartidos', 'Vale', false, now() - interval '2 hours 30 minutes'),
  ((select id from public.rooms where slug = 'dev-revelada'), 'firework',
   'Que cada deseo encuentre su momento', null, false, now() - interval '2 hours'),
  ((select id from public.rooms where slug = 'dev-revelada'), 'grape',
   'Salud y buenos deseos para toda la mesa', 'Tomi', false, now() - interval '90 minutes'),
  ((select id from public.rooms where slug = 'dev-revelada'), 'sparkler',
   'Este deseo ya se revelo: a celebrarlo', 'Ana', false, now() - interval '70 minutes'),
  ((select id from public.rooms where slug = 'dev-revelada'), 'toast',
   'Deseo visible con reportes para probar moderacion', 'Dev', false, now() - interval '65 minutes'),
  ((select id from public.rooms where slug = 'dev-revelada'), 'toast',
   'Deseo oculto de prueba (no visible en publico)', 'Oculto', true, now() - interval '80 minutes');

-- Reportes de prueba: 2 sobre el deseo visible y 1 sobre el oculto.
insert into public.wish_reports (wish_id, reason, reporter_hash, created_at)
select w.id, v.reason, v.reporter_hash, now() - interval '10 minutes'
from public.wishes w
join public.rooms r on r.id = w.room_id
cross join (
  values
    ('Deseo visible con reportes para probar moderacion', 'Motivo de prueba A', 'dev-reporter-000000000001'),
    ('Deseo visible con reportes para probar moderacion', 'Motivo de prueba B', 'dev-reporter-000000000002'),
    ('Deseo oculto de prueba (no visible en publico)', 'Oculto y reportado', 'dev-reporter-000000000003')
) as v(content, reason, reporter_hash)
where r.slug = 'dev-revelada'
  and w.content = v.content;

-- Deseo de dev-cerrada (sala cerrada y sellada: solo visible en el panel).
insert into public.wishes (room_id, kind, content, author_name, is_hidden, created_at)
values
  ((select id from public.rooms where slug = 'dev-cerrada'), 'toast',
   'Deseo en sala cerrada para probar el panel admin', 'Dev', false, now() - interval '1 hour');

-- dev-muchos: 55 deseos generados para probar paginacion ("cargar mas").
insert into public.wishes (room_id, kind, content, author_name, is_hidden, created_at)
select
  r.id,
  (array['firework', 'toast', 'grape', 'sparkler'])[1 + (n % 4)],
  'Deseo demo numero ' || lpad(n::text, 3, '0') || ' para brindar por el 2027',
  case when n % 3 = 0 then null else 'Autor ' || n::text end,
  false,
  now() - interval '3 hours' + (n || ' minutes')::interval
from public.rooms r
cross join generate_series(1, 55) as n
where r.slug = 'dev-muchos';
