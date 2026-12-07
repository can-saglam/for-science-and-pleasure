-- Rollback for 0059_drop_visits.sql: the column and its check, empty.

alter table public.items add column if not exists visits jsonb;

alter table public.items drop constraint if exists items_visits_chk;
alter table public.items
  add constraint items_visits_chk check (visits is null or jsonb_typeof(visits) = 'array');

-- So a later push re-applies 0059.
delete from supabase_migrations.schema_migrations where version = '0059';
