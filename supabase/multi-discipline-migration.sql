-- Curiosity by Georgie — Brisbane 250: multi-discipline foundation (v1.1)
--
-- George's plan, 2026-11-27: Air 50 is live; Land 50 is being built toward
-- a mid-April 2027 launch; Macro 50, Botanical 50 and Marine 50 are
-- planned to follow as further Brisbane 250 disciplines after that.
-- species_reference and sightings were both built assuming a single
-- global species pool (Air 50's birds), with no concept of "which
-- challenge" at all. This migration adds that missing dimension,
-- generically, so every future discipline drop is just a data seed (one
-- row in `disciplines`, fifty rows in `species_reference`) rather than
-- another schema migration.
--
-- v1.1 rewrite, same day: v1.0 of this file was written only against
-- this repo's migration files, which turned out to be an incomplete and
-- in places stale picture of the live database. Running v1.0 failed
-- outright ("cannot drop view leaderboard because other objects depend
-- on it") and, had that error not stopped it, would have silently:
--   - dropped avatar_key, avatar_photo_path, founding_flock_rank and
--     registration_number from `leaderboard` — these are joined in from
--     participants by a rewrite of the view that was done directly in
--     Supabase and never saved as a migration file in this repo, so
--     v1.0 didn't know they existed.
--   - left two further views that depend on `leaderboard` — also never
--     saved as migration files — dangling or dropped:
--     air50_pending_induction (read live by
--     fetchAir50PendingInduction() in supabase-client.js, for Hall of
--     Fame's "pending final review" list) and founding_flock_pin_pending
--     (George's own dashboard-only view, no anon/authenticated access).
-- Separately, hall_of_fame_inductions and a third untracked table,
-- air50_completions, turned out to already have a discipline column and
-- composite (participant_key, discipline) primary key — someone had
-- already half-built this generalisation for those two. This version
-- leaves both alone where they're already correct. Everything below was
-- checked directly against the live database (pg_views,
-- information_schema, pg_get_functiondef) rather than reconstructed from
-- migration file history, which proved unreliable more than once.
--
-- Design choice: a `disciplines` lookup table rather than a hardcoded
-- check constraint on a `discipline text` column. A check constraint
-- would need altering every time a new discipline launches — five times
-- over, on current plans. A lookup table just gets a new row. All five
-- planned disciplines are seeded below now, with `launched_at` left null
-- for the four not live yet.
--
-- IMPORTANT #1 — points-migration.sql's reseed will need a tiny update
-- of its own before it's next re-run (e.g. if Air 50's own tiers/points
-- ever change): its species_reference insert currently ends
-- `on conflict (species_key) do update set ...`. Once this migration
-- widens species_reference's primary key to (discipline, species_key),
-- species_key alone is no longer a unique target, so that exact insert
-- will error with "there is no unique or exclusion constraint matching
-- the ON CONFLICT specification." Change that one line to
-- `on conflict (discipline, species_key) do update set ...` first, and
-- make sure every row in that insert also sets discipline (e.g.
-- discipline = 'air50'), before ever re-running that file.
--
-- IMPORTANT #2 — sync_air50_completion() (a live function, not saved in
-- any migration file) checks a participant's sightings against
-- species_reference with NO discipline filter at all, and is fired by a
-- trigger on every single sightings insert/update regardless of
-- discipline. That's harmless today — species_reference only has Air 50
-- species until Land 50's are seeded — but it will need a real update
-- (discipline filters added to both its sightings subquery and its
-- species_reference join, plus the trigger passing through which
-- discipline fired it) before Land 50 can safely go live. Not addressed
-- here — flagging it so it isn't forgotten.
--
-- Safe to re-run — every statement below is idempotent (create if not
-- exists / add column if not exists / on conflict do update, and a
-- drop-then-create for the views/tables whose column membership or
-- primary key is changing, which Postgres won't let a plain
-- create-or-replace or alter do).
--
-- Run this in the Supabase SQL Editor.

-- ---------------------------------------------------------------------
-- Table: disciplines
-- One row per Brisbane 250 challenge. `slug` is the stable key everything
-- else below references — matches the lowercase names already used in
-- file/URL naming across the repo (air50, land50, etc.).
-- ---------------------------------------------------------------------
create table if not exists public.disciplines (
  slug text primary key,
  name text not null,
  short_name text not null,
  sort_order integer not null,
  launched_at date
);

alter table public.disciplines enable row level security;

drop policy if exists "public can read disciplines" on public.disciplines;
create policy "public can read disciplines"
  on public.disciplines for select
  to anon
  using (true);

grant select on public.disciplines to anon;

insert into public.disciplines (slug, name, short_name, sort_order, launched_at) values
  ('air50', 'Brisbane Air 50', 'Air 50', 1, '2026-11-16'),
  ('land50', 'Brisbane Land 50', 'Land 50', 2, null),
  ('macro50', 'Brisbane Macro 50', 'Macro 50', 3, null),
  ('botanical50', 'Brisbane Botanical 50', 'Botanical 50', 4, null),
  ('marine50', 'Brisbane Marine 50', 'Marine 50', 5, null)
on conflict (slug) do update set
  name = excluded.name,
  short_name = excluded.short_name,
  sort_order = excluded.sort_order;
  -- launched_at deliberately NOT in this update list — once a real launch
  -- date is set by hand for a discipline, re-running this file must
  -- never blank it back to null.

-- ---------------------------------------------------------------------
-- sightings: which discipline each sighting belongs to. Backfilled to
-- 'air50' for every row that already exists — the only discipline
-- that's ever been playable until now. The column default means
-- submit_sighting() and the trg_sync_air50_completion trigger keep
-- working unchanged: nothing that writes to sightings names `discipline`
-- explicitly today, so new Air 50 sightings keep landing as 'air50'
-- automatically.
-- ---------------------------------------------------------------------
alter table public.sightings
  add column if not exists discipline text references public.disciplines(slug);

update public.sightings set discipline = 'air50' where discipline is null;

alter table public.sightings alter column discipline set not null;
alter table public.sightings alter column discipline set default 'air50';

create index if not exists sightings_discipline_idx on public.sightings(discipline);

-- ---------------------------------------------------------------------
-- species_reference: same column, plus widening the primary key from
-- species_key alone to (discipline, species_key).
-- ---------------------------------------------------------------------
alter table public.species_reference
  add column if not exists discipline text references public.disciplines(slug);

update public.species_reference set discipline = 'air50' where discipline is null;

alter table public.species_reference alter column discipline set not null;

alter table public.species_reference drop constraint if exists species_reference_pkey;
alter table public.species_reference add primary key (discipline, species_key);

-- ---------------------------------------------------------------------
-- hall_of_fame_inductions already has discipline (default 'air50') and a
-- composite (participant_key, discipline) primary key live — someone got
-- here first. These statements are harmless no-ops against that reality
-- (add column if not exists skips; the constraint drop+add recreates the
-- identical constraint) but are kept so this file is correct if ever run
-- against an environment where they're missing.
-- ---------------------------------------------------------------------
alter table public.hall_of_fame_inductions
  add column if not exists discipline text references public.disciplines(slug);

update public.hall_of_fame_inductions set discipline = 'air50' where discipline is null;

alter table public.hall_of_fame_inductions alter column discipline set not null;

alter table public.hall_of_fame_inductions drop constraint if exists hall_of_fame_inductions_pkey;
alter table public.hall_of_fame_inductions add primary key (participant_key, discipline);

-- ---------------------------------------------------------------------
-- Three views form a dependency chain on leaderboard
-- (air50_pending_induction and founding_flock_pin_pending both read it)
-- that Postgres won't let create-or-replace work through when the
-- underlying column set changes — drop all three, then recreate all
-- three, in dependency order.
-- ---------------------------------------------------------------------
drop view if exists public.air50_pending_induction;
drop view if exists public.founding_flock_pin_pending;
drop view if exists public.leaderboard;

-- View: leaderboard. Rebuilt from its actual live definition (confirmed
-- via `select definition from pg_views where viewname = 'leaderboard'`)
-- rather than any version in this repo's migration history, which was
-- missing avatar_key/avatar_photo_path/founding_flock_rank/
-- registration_number entirely. Now one row per participant PER
-- DISCIPLINE instead of one combined row per participant, so Air 50 and
-- Land 50 (and whatever follows) each get their own ranking.
-- official_species_count is the new, correctly generic name for "how
-- many of that discipline's official species this participant has
-- confirmed"; air50_species_count is kept alongside it, same value,
-- purely because the live site still reads that exact column name in
-- five places (supabase-client.js's two Hall of Fame queries,
-- leaderboard.html's "Species /50" column, and the preview-artifact.html
-- mirror of both) — dropping it here would have broken all five.
create view public.leaderboard as
with species_first_seen as (
  select
    sightings.participant_key,
    sightings.discipline,
    sightings.species_key,
    min(sightings.created_at) as first_logged_at
  from public.sightings
  where sightings.status = 'confirmed'
  group by sightings.participant_key, sightings.discipline, sightings.species_key
),
participant_activity as (
  select
    sightings.participant_key,
    sightings.discipline,
    (array_agg(sightings.participant_name order by sightings.created_at desc))[1] as participant_name,
    max(sightings.sighting_date) as last_sighting
  from public.sightings
  where sightings.status = 'confirmed'
  group by sightings.participant_key, sightings.discipline
)
select
  sfs.participant_key,
  pa.participant_name,
  sfs.discipline,
  count(distinct sfs.species_key) as species_count,
  pa.last_sighting,
  coalesce(sum(coalesce(sr.points, 0)), 0) as total_points,
  count(distinct sfs.species_key) filter (where sr.species_key is not null) as official_species_count,
  count(distinct sfs.species_key) filter (where sr.species_key is not null) as air50_species_count,
  p.avatar_key,
  p.avatar_photo_path,
  p.founding_flock_rank,
  p.registration_number
from species_first_seen sfs
join participant_activity pa
  on pa.participant_key = sfs.participant_key and pa.discipline = sfs.discipline
left join public.species_reference sr
  on sr.species_key = sfs.species_key and sr.discipline = sfs.discipline
left join public.participants p
  on p.participant_key = sfs.participant_key
group by sfs.participant_key, pa.participant_name, sfs.discipline, pa.last_sighting,
  p.avatar_key, p.avatar_photo_path, p.founding_flock_rank, p.registration_number
having count(distinct sfs.species_key) > 0
order by sfs.discipline, total_points desc, official_species_count desc, species_count desc, pa.last_sighting desc;

grant select on public.leaderboard to anon;

-- View: air50_pending_induction. Rebuilt exactly as it was live, with
-- one addition: `and lb.discipline = 'air50'` on the leaderboard join.
-- Harmless today (only Air 50 rows exist), but without it, the moment
-- Land 50 exists and a participant has two leaderboard rows, this view
-- would match either one at random — duplicate entries, or an Air 50
-- pending-induction card showing someone's Land 50 numbers.
create view public.air50_pending_induction as
select
  lb.participant_key,
  lb.participant_name,
  lb.avatar_key,
  lb.avatar_photo_path,
  lb.founding_flock_rank,
  lb.species_count,
  lb.total_points,
  ac.completed_at
from public.leaderboard lb
join public.air50_completions ac
  on ac.participant_key = lb.participant_key and ac.discipline = 'air50'
where lb.discipline = 'air50'
  and lb.air50_species_count >= 50
  and not exists (
    select 1 from public.hall_of_fame_inductions hfi
    where hfi.participant_key = lb.participant_key and hfi.discipline = 'air50'
  );

-- Matches the live grants exactly (confirmed via
-- information_schema.role_table_grants) — broader than a read-only view
-- strictly needs, but that's a pre-existing fact about this view, not
-- something to silently change as a side effect of this migration.
grant all on public.air50_pending_induction to anon, authenticated;

-- View: founding_flock_pin_pending. George's own dashboard-only view —
-- no anon/authenticated grant existed before this and none is added
-- here. Same defensive addition as above: `and lb.discipline = 'air50'`.
create view public.founding_flock_pin_pending as
select
  p.participant_key,
  p.display_name,
  p.founding_flock_rank,
  p.registration_number,
  lb.air50_species_count,
  lb.last_sighting
from public.participants p
join public.leaderboard lb
  on lb.participant_key = p.participant_key and lb.discipline = 'air50'
where p.founding_flock_rank is not null
  and coalesce(lb.air50_species_count, 0) >= 50
  and p.founding_flock_pin_sent_at is null
order by p.founding_flock_rank;

-- ---------------------------------------------------------------------
-- Sanity checks after running — every number below should be identical
-- to what it was before this migration, just with discipline = 'air50'
-- now visible wherever it applies:
--
--   select * from public.disciplines order by sort_order;
--   select discipline, count(*) from public.sightings group by discipline;
--   select discipline, count(*) from public.species_reference group by discipline;
--   select * from public.leaderboard where discipline = 'air50' limit 5;
--   select * from public.air50_pending_induction limit 5;
--   select * from public.founding_flock_pin_pending limit 5;
-- ---------------------------------------------------------------------
