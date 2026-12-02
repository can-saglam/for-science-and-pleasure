-- items.visits (0057) went unused when In rotation became a bookmark
-- with no visit log: no build has ever written it. 0058 took it out of
-- transfer_items, so nothing names it now.
-- A drop: rehearsed on a copy of production first (tests/README.md).
-- Rollback: rollback/0059_drop_visits_down.sql (the column comes back
-- empty, as it is today).

alter table public.items drop constraint if exists items_visits_chk;
alter table public.items drop column if exists visits;
