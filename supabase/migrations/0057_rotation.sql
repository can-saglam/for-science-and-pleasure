-- Rotation: a place you've been to can stay "ours", in rotation, or be
-- once was enough, and each time you go is kept.
--
--   items.keep     'rotation' | 'once' | null (not asked yet, or an event)
--   items.visits   [{on: 'YYYY-MM-DD', by: uuid | null}], newest first;
--                  null until a second visit or the rotation question.
--                  went_on stays the last visit, so everything that
--                  reads it (the journal, the pass, the widget) is unchanged.
--
-- Both are ordinary human edits: the touch trigger needs nothing new.
-- Builds before this leave both out of their upserts (sync sends only the
-- columns it changed), so they survive older phones' writes. Builds that
-- know them send them: this goes up before they ship.
-- Rollback: rollback/0057_rotation_down.sql.

alter table public.items add column if not exists keep text;
alter table public.items add column if not exists visits jsonb;

alter table public.items drop constraint if exists items_keep_chk;
alter table public.items
  add constraint items_keep_chk check (keep is null or keep in ('rotation', 'once'));

alter table public.items drop constraint if exists items_visits_chk;
alter table public.items
  add constraint items_visits_chk check (visits is null or jsonb_typeof(visits) = 'array');

-- As 0054, carrying keep and visits on a join or leave.
create or replace function public.transfer_items(src uuid, dst uuid, copy boolean)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  moved int := 0;
  r record;
  twin uuid;
  t public.items%rowtype;
begin
  perform set_config('cwg.membership', 'on', true);

  for r in select * from public.items where group_id = src and deleted_at is null loop
    twin := null;
    if r.url is not null then
      select * into t from public.items dest
      where dest.group_id = dst and dest.deleted_at is null
        and public.normalise_url(dest.url) = public.normalise_url(r.url)
      order by dest.created_at limit 1;
      if found then twin := t.id; end if;
    end if;

    if twin is not null then
      update public.items set
        notes = case
          when r.notes is not null and btrim(r.notes) <> ''
               and position(r.notes in coalesce(notes, '')) = 0
          then nullif(concat_ws(E'\n\n', nullif(notes, ''), r.notes), '')
          else notes
        end,
        starts_on = coalesce(starts_on, r.starts_on),
        ends_on = coalesce(ends_on, r.ends_on),
        -- The reminder moves as one: keep the destination's if it has one.
        reminder_offset_days = case when remind_at is null then r.reminder_offset_days else reminder_offset_days end,
        reminder_anchor = case when remind_at is null then r.reminder_anchor else reminder_anchor end,
        remind_time = case when remind_at is null then r.remind_time else remind_time end,
        remind_at = coalesce(remind_at, r.remind_at),
        -- So does the plan.
        plan_time = case when plan_on is null then r.plan_time else plan_time end,
        planned_by = case when plan_on is null then r.planned_by else planned_by end,
        plan_on = coalesce(plan_on, r.plan_on),
        place_id = coalesce(place_id, r.place_id),
        showings = coalesce(showings, r.showings),
        keep = coalesce(keep, r.keep),
        visits = coalesce(visits, r.visits),
        image_url = coalesce(image_url, r.image_url),
        title = case when title is null or btrim(title) = '' then r.title else title end,
        updated_at = now()
      where id = twin;
      if not copy then
        delete from public.items where id = r.id;
      end if;
    elsif copy then
      insert into public.items (
        kind, status, title, summary, url, booking_url, image_url, color, category,
        venue, address, area, lat, lng, starts_on, ends_on, planned_for, price,
        source, notes, added_by_email, created_by, updated_by, group_id,
        created_at, updated_at,
        reminder_offset_days, reminder_anchor, remind_at, remind_time,
        place_id, plan_on, plan_time, planned_by, showings, keep, visits
      )
      select kind, status, title, summary, url, booking_url, image_url, color, category,
        venue, address, area, lat, lng, starts_on, ends_on, planned_for, price,
        source, notes, added_by_email, created_by, updated_by, dst,
        created_at, updated_at,
        reminder_offset_days, reminder_anchor, remind_at, remind_time,
        place_id, plan_on, plan_time, planned_by, showings, keep, visits
      from public.items where id = r.id;
      moved := moved + 1;
    else
      update public.items set group_id = dst where id = r.id;
      moved := moved + 1;
    end if;
  end loop;

  if not copy then
    update public.items set group_id = dst where group_id = src;
  end if;
  return moved;
end;
$$;
