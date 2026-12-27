# Supabase-NYE

Proyecto Supabase dedicado (exclusivamente) a la web de Año Nuevo 2027: salas multi-enlace con deseos bloqueados hasta una hora de desbloqueo y moderación posterior.

No comparte proyecto, migraciones ni base de datos con `Supabase-PaperBell` (agente de IA).

## Comandos locales

Requiere Supabase CLI y Docker. Ejecutar desde `Supabase-NYE/`:

```bash
supabase start       # levanta el stack local (puertos 55320-55329)
supabase test db     # corre los tests pgTAP de supabase/tests/
supabase db reset    # reaplica migraciones (seed deshabilitado)
```

Puertos locales (distintos de `Supabase-PaperBell` para poder correr ambos):

- API: `http://127.0.0.1:55321`
- Postgres: `127.0.0.1:55322`
- Studio: `http://127.0.0.1:55323`
- Mailpit: `http://127.0.0.1:55324`

## Esquema y modelo de acceso

Migración inicial: `supabase/migrations/20261227022929_init_nye_schema.sql`

- `rooms`: sala pública (`slug`, `title`, `scene`, `timezone`, `unlock_at`, `is_open`).
- `room_credentials`: hash del token de administración (solo backend).
- `wishes`: deseos (`kind`, `content` 1-280, `author_name` opcional 1-30, `is_hidden`).
- `wish_reports`: reportes (solo backend, únicos por deseo + hash de reportero).
- `wish_rate_events`: registro para rate limit (solo backend).

Reglas:

- `anon`: `SELECT` en `rooms` y en `wishes` solo cuando la sala está desbloqueada (`unlock_at <= now()`) y el deseo no está oculto. Sin escrituras.
- `authenticated`: sin acceso.
- `service_role`: acceso completo; las escrituras se hacen desde Route Handlers de Next.js del backend.
- RPCs públicas: `get_room_overview(slug)` (metadatos + conteo de deseos sin exponer contenido) y `get_unlocked_wishes(slug, limit, before_created_at, before_id)` (feed paginado post-desbloqueo).
- El desbloqueo siempre se evalúa con la hora del servidor/DB, nunca con el reloj del cliente.

Tests pgTAP en `supabase/tests/` (mensajes y comentarios en español). Al cambiar RLS, grants o RPCs, actualizar los tests y correr `supabase test db`.
