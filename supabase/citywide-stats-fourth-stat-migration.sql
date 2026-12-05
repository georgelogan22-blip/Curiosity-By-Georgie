-- Curiosity by Georgie — add a 4th city-wide stat: total sightings logged
-- (2026-12-05)
--
-- George's ask, 2026-12-01: the homepage's "Species logged city-wide"
-- number is a distinct-species count (how many of the 50 have been
-- confirmed by anyone, at least once — duplicates don't add). Good for
-- "how much of the challenge has the community uncovered", but it
-- plateaus once most species are found, even while people keep logging.
-- Adding a second, uncapped number alongside it: total confirmed
-- sightings, duplicates included — "how much is the community actually
-- doing". Discussed running both rather than swapping one for the
-- other; George agreed.
--
-- citywide_stats() was never saved into this repo (pasted straight into
-- the dashboard, like a few other functions) — reconstructed here from
-- its live definition (pg_get_functiondef, 2026-12-05), with one new
-- column added. Postgres won't let a plain `create or replace function`
-- add an OUT column to an existing `returns table(...)` signature (same
-- rule that's bitten participant_dashboard() twice before) — drop and
-- recreate instead.
--
-- Safe to re-run — drop-then-create, explicit grant.

drop function if exists public.citywide_stats();

create function public.citywide_stats()
returns table(
  participant_count bigint,
  species_count bigint,
  hall_of_famer_count bigint,
  sighting_count bigint
)
language sql
stable security definer
set search_path = public
as $function$
  select
    (select count(*) from public.participants where status = 'active'),
    (select count(distinct species_key) from public.sightings where status = 'confirmed'),
    (select count(distinct participant_key) from public.hall_of_fame_inductions),
    (select count(*) from public.sightings where status = 'confirmed');
$function$;

-- Supabase auto-grants EXECUTE on every new public-schema function to
-- anon/authenticated by default, but being explicit here rather than
-- relying on that — this is called straight from the public homepage,
-- no login needed.
grant execute on function public.citywide_stats() to anon;

-- ---------------------------------------------------------------------
-- Sanity check after running:
--   select * from public.citywide_stats();
-- -- should return the same participant/species/hall-of-famer numbers
-- -- as before, plus a new sighting_count >= species_count.
-- ---------------------------------------------------------------------
